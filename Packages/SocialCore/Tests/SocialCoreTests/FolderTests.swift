import Foundation
@testable import SocialCore
import Synchronization
import Testing

private final class Flag: Sendable {
    private let state = Mutex(false)
    var value: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

private func status(_ id: Int, _ host: String = "m.example", minute: Int) -> String {
    #"{"id":"\#(id)","uri":"https://\#(host)/\#(id)","url":"https://\#(host)/@a/\#(id)","created_at":"2026-01-01T\#(String(format: "%02d:%02d", minute / 60, minute % 60)):00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"public"}"#
}
private func page(_ list: [String], next: String? = nil) -> HTTPAnswer {
    HTTPAnswer(status: 200, headers: next.map { ["link": "<https://x.example/?max_id=\($0)>; rel=\"next\""] } ?? [:], body: Data("[\(list.joined(separator: ","))]".utf8))
}

@MainActor struct FolderTests {
    @MainActor struct Setup {
        let detail: Detail, stream: HomeStream, transport: FakeTransport, store: AccountStore
        var folders: Folders { detail.folders }
        var paths: [String] { transport.requests.withLock { $0 }.map { $0.url!.host()! + $0.url!.path() } }
        func shown(_ folder: Folder) async -> MixedPosts {
            let posts = folders.posts(in: folder)
            await posts.finishLoading()
            return posts
        }
    }

    private func setUp(_ list: [(id: String, service: Service, host: String)] = [("m", .mastodon, "m.example"), ("p", .pixelfed, "p.example")], file: URL? = nil, shared: (any SharedStorage)? = nil,
                       _ handler: @escaping @Sendable (_ host: String, _ path: String, _ cursor: String?) async throws -> HTTPAnswer = { _, _, _ in page([]) }) throws -> Setup {
        let accounts = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: accounts.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(list.map { Account(id: $0.id, service: $0.service, server: URL(string: "https://\($0.host)")!, handle: "me", name: "Me") }).write(to: accounts)
        let secrets = MemoryCredentials()
        for account in list { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems
            return try await handler(request.url!.host()!, request.url!.path(), query?.first { $0.name == "max_id" }?.value)
        }
        let store = AccountStore(file: accounts, credentials: secrets, transport: transport), stream = HomeStream(store: store, cache: nil)
        return Setup(detail: Detail(accounts: store, stream: stream, foldersFile: file, shared: shared), stream: stream, transport: transport, store: store)
    }

    private func folder(_ name: String = "Sea", tags: String = "", servers: [String] = []) -> Folder {
        var folder = Folder()
        folder.name = name
        let isAdded = folder.add(tags: tags)
        #expect(isAdded)
        for server in servers { folder.set(server, isIncluded: true) }
        return folder
    }

    // MARK: Making folders

    @Test func takesHashtagsHoweverTheyAreTyped() {
        var folder = Folder()
        var isAdded = folder.add(tags: "#Sea, wind  #sea")
        #expect(isAdded && folder.tags == ["Sea", "wind"])
        isAdded = folder.add(tags: "boat a-b") || folder.add(tags: "123")
        #expect(!isAdded)
        #expect(folder.tags == ["Sea", "wind"], "all or nothing")
        folder.remove(tag: "Sea")
        #expect(folder.tags == ["wind"])
    }

    @Test func needsANameAndASource() throws {
        var folder = folder(" ", tags: "sea")
        #expect(!folder.isComplete)
        folder.name = "Sea"
        #expect(folder.isComplete)
        folder.remove(tag: "sea")
        #expect(!folder.isComplete)
        let setup = try setUp()
        try setup.folders.save(folder)
        #expect(setup.folders.all.isEmpty)
        folder.set("m.example", isIncluded: true)
        #expect(folder.isComplete)
        folder.set("m.example", isIncluded: false)
        #expect(!folder.isComplete)
    }

    // MARK: Servers without an own account

    @Test func asksAServerBeforeItIsAdded() async throws {
        let setup = try setUp { host, _, _ in
            switch host {
            case "open.example": page([status(1, "open.example", minute: 1)])
            case "short.example":
                HTTPAnswer(status: 200, body: Data("[]".utf8), url: URL(string: "https://social.short.example/api/v1/timelines/public"))
            case "closed.example": HTTPAnswer(status: 422)
            case "photos.example": HTTPAnswer(status: 401)
            case "blog.example": HTTPAnswer(status: 404)
            case "page.example": HTTPAnswer(status: 200, body: Data("<html>".utf8))
            default: HTTPAnswer(status: 503)
            }
        }
        #expect(try await setup.folders.check(server: " https://Open.example/about ") == "open.example")
        #expect(try await setup.folders.check(server: "short.example") == "social.short.example")
        for (host, error) in [("closed.example", AccountError.postsNotPublic), ("photos.example", .postsNotPublic), ("blog.example", .unsupportedServer), ("page.example", .unsupportedServer),
                              ("down.example", .serverProblem(status: 503)), ("no server", .invalidInput)] {
            await #expect(throws: error) { try await setup.folders.check(server: host) }
        }
        let count = setup.paths.count
        #expect(try await setup.folders.check(server: "p.example") == "p.example")
        #expect(setup.paths.count == count, "the own account there is enough")
        for request in setup.transport.requests.withLock({ $0 }) {
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(request.url!.query()!.contains("local=true"))
        }
    }

    @Test func readsAForeignServerWithoutSigningIn() async throws {
        let setup = try setUp([("b", .bluesky, "b.example"), ("p", .pixelfed, "p.example"), ("m", .mastodon, "m.example")]) { host, _, cursor in
            guard host == "open.example" else { return HTTPAnswer(status: 404) }
            return cursor == nil ? page([status(9, host, minute: 9), status(8, host, minute: 8)], next: "8") : page([status(7, host, minute: 7)])
        }
        let posts = await setup.shown(folder(servers: ["open.example"]))
        posts.loadMore()
        await posts.finishLoading()
        #expect(posts.items.map(\.id) == ["https://open.example/9", "https://open.example/8", "https://open.example/7"])
        #expect(posts.items.allSatisfy { $0.copies.map(\.accountID) == ["m"] && $0.copies[0].post.reference == .remote }, "its numbers must not reach another server")
        #expect(setup.paths.allSatisfy { $0 == "open.example/api/v1/timelines/public" })
        #expect(setup.transport.requests.withLock { $0 }.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil }, "no secret leaves for a foreign server")
    }

    @Test func aReactionFindsTheForeignPostFirst() async throws {
        let setup = try setUp([("m", .mastodon, "m.example")]) { host, path, _ in
            switch host + path {
            case "open.example/api/v1/timelines/public": page([status(9, host, minute: 9)])
            case "m.example/api/v2/search": HTTPAnswer(status: 200, body: Data(#"{"statuses":[\#(status(9, "open.example", minute: 9).replacing(#""id":"9""#, with: #""id":"555""#))]}"#.utf8))
            case "m.example/api/v1/statuses/555/favourite": HTTPAnswer(status: 200, body: Data("{}".utf8))
            default: HTTPAnswer(status: 404)
            }
        }
        let posts = await setup.shown(folder(servers: ["open.example"]))
        let reactions = Reactions(accounts: setup.store, stream: setup.stream, detail: setup.detail, watchesNetwork: false)
        await reactions.toggle(.like, on: posts.items[0].copies[0])
        #expect(reactions.failure == nil)
        #expect(setup.paths.last == "m.example/api/v1/statuses/555/favourite")
        #expect(posts.items[0].entry.post.viewer.isLiked)
    }

    @Test(arguments: [false, true]) func theOwnVersionOfAPostWins(foreignIsLate: Bool) async throws {
        let setup = try setUp([("m", .mastodon, "m.example"), ("m2", .mastodon, "n.example")]) { host, _, _ in
            if (host == "open.example") == foreignIsLate { try await Task.sleep(for: .milliseconds(60)) }
            return page([status(9, "open.example", minute: 9)])
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["open.example"]))
        #expect(posts.items.count == 1)
        #expect(posts.items[0].copies.map(\.accountID) == ["m", "m2"])
        #expect((posts.items[0].copies.map(\.post) + [posts.items[0].entry.post]).allSatisfy { $0.reference == .mastodon(id: "9") })
    }

    /// The account that would look up foreign posts has not received this one, another one has.
    @Test func aForeignVersionDoesNotJoinAnOwnOne() async throws {
        let setup = try setUp([("m", .mastodon, "m.example"), ("m2", .mastodon, "n.example")]) { host, _, _ in
            if host == "open.example" { try await Task.sleep(for: .milliseconds(60)) }
            return host == "m.example" ? page([]) : page([status(9, "open.example", minute: 9)])
        }
        #expect(await setup.shown(folder(tags: "sea", servers: ["open.example"])).items.map { $0.copies.map(\.accountID) } == [["m2"]])
    }

    @Test func quotedPostsOfAForeignServerLoseTheirNumber() async throws {
        let quote = #","quote":{"state":"accepted","quoted_status":\#(status(77, "open.example", minute: 1))}}"#
        let setup = try setUp([("m", .mastodon, "m.example")]) { _, _, _ in page([String(status(9, "open.example", minute: 9).dropLast()) + quote]) }
        guard case .post(let quoted)? = await setup.shown(folder(servers: ["open.example"])).items.first?.entry.post.quote else { Issue.record("no quote"); return }
        #expect(quoted.id == "https://open.example/77")
        #expect(quoted.partial.reference == .remote, "77 is another post at the own server")
    }

    @Test func serversNeedAnAccountThatCanFindTheirPosts() async throws {
        let setup = try setUp([("b", .bluesky, "b.example")])
        #expect(!setup.folders.canHaveServers)
        #expect(await setup.shown(folder(servers: ["open.example"])).sources.isEmpty)
        #expect(try setUp([("p", .pixelfed, "p.example")]).folders.canHaveServers)
    }

    @Test func survivesARestartAndSortsByName() throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/folders.json")
        let first = try setUp(file: file)
        var ten = folder("Folder 10", tags: "a")
        for new in [ten, folder("folder 9 ", tags: "b"), folder("Alone", servers: ["m.example"])] { try first.folders.save(new) }
        ten.name = "Zebra"
        try first.folders.save(ten)
        try first.folders.delete(first.folders.all[0].id)
        let again = try setUp(file: file)
        #expect(again.folders.all.map(\.name) == ["folder 9", "Zebra"])
        #expect(again.folders[ten.id]?.tags == ["a"])
    }

    @Test func keepsAnUnreadableFile() throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/folders.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("later version".utf8).write(to: file)
        try setUp(file: file).folders.save(folder(tags: "a"))
        #expect(try String(contentsOf: file.appendingPathExtension("broken"), encoding: .utf8) == "later version")
    }

    // MARK: Posts

    @Test func mixesHashtagsAndServers() async throws {
        let setup = try setUp([("m", .mastodon, "m.example"), ("p", .mastodon, "p.example")]) { host, path, _ in
            switch host + path {
            case "m.example/api/v1/timelines/tag/sea": page([status(5, minute: 50), status(1, minute: 10)])
            case "p.example/api/v1/timelines/tag/sea": page([status(5, minute: 50), status(3, "p.example", minute: 30)])
            case "p.example/api/v1/timelines/public": page([status(4, "p.example", minute: 40), status(3, "p.example", minute: 30)])
            default: HTTPAnswer(status: 404)
            }
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["p.example"]))
        #expect(posts.items.map(\.id) == ["https://m.example/5", "https://p.example/4", "https://p.example/3", "https://m.example/1"])
        #expect(posts.items[0].copies.map(\.accountID) == ["m", "p"])
        #expect(posts.items[2].copies.map(\.accountID) == ["p"])
        #expect(setup.transport.requests.withLock { $0 }.contains { $0.url!.path().hasSuffix("public") && $0.url!.query()!.contains("local=true") })
        #expect(posts.failures.isEmpty && !posts.hasMore)
        #expect(setup.stream.items(in: .home).isEmpty)

        setup.detail.update("https://m.example/5", for: "p") { $0.viewer.isLiked = true }
        #expect(posts.items[0].copies.map(\.post.viewer.isLiked) == [false, true])
        setup.detail.postDeleted("https://p.example/4")
        setup.detail.hide(posts.items[0].copies[0].post.author.id, from: "m")
        #expect(posts.items.map(\.id) == ["https://m.example/5", "https://p.example/3"], "the other account still shows it")
    }

    /// One hashtag is rare, the server is busy: old posts must not appear between new ones.
    @Test func olderPostsWaitForTheOtherSources() async throws {
        let setup = try setUp([("m", .mastodon, "m.example")]) { _, path, cursor in
            if path.hasSuffix("/tag/sea") { return cursor == nil ? page([status(90, minute: 90), status(20, minute: 20)], next: "20") : page([status(1, minute: 1)]) }
            return switch cursor {
            case nil: page([status(95, minute: 95), status(80, minute: 80)], next: "80")
            case "80": page([status(60, minute: 60), status(20, minute: 20), status(15, minute: 15)], next: "15")
            default: page([status(5, minute: 5)])
            }
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["m.example"]))
        func numbers() -> [String] { posts.items.map { String($0.id.split(separator: "/").last!) } }
        #expect(numbers() == ["95", "90", "80"], "20 has to wait")
        posts.loadMore()
        await posts.finishLoading()
        #expect(numbers() == ["95", "90", "80", "60", "20"])
        #expect(setup.paths.count == 3, "the hashtag had already loaded further")
        while posts.hasMore {
            posts.loadMore()
            await posts.finishLoading()
        }
        #expect(numbers() == ["95", "90", "80", "60", "20", "15", "5", "1"])
        #expect(setup.paths.count == 5)
    }

    @Test func aDeletedPostLetsNoWaitingOneThrough() async throws {
        let setup = try setUp([("m", .mastodon, "m.example")]) { _, path, _ in
            path.hasSuffix("public") ? page([status(95, minute: 95), status(80, minute: 80)], next: "80") : page([status(20, minute: 20)])
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["m.example"]))
        setup.detail.postDeleted("https://m.example/95")
        #expect(posts.items.map(\.id) == ["https://m.example/80"])
        setup.detail.postDeleted("https://m.example/20")
        #expect(posts.items.map(\.id) == ["https://m.example/80"])
    }

    @Test func asksAServerThroughAnAccountThatIsSignedIn() async throws {
        let setup = try setUp([("m", .mastodon, "m.example"), ("m2", .mastodon, "m.example")]) { _, path, _ in path.hasSuffix("tag/sea") ? HTTPAnswer(status: 401) : page([status(1, minute: 1)]) }
        #expect(await setup.shown(folder(servers: ["m.example"])).sources.map(\.accountID) == ["m"])
        _ = try? await setup.store.session(for: setup.store.accounts[0]).send(.get(setup.store.accounts[0].server, "/api/v1/timelines/tag/sea"))
        #expect(setup.store.accounts.map(\.needsLogin) == [true, false])
        #expect(await setup.shown(folder(servers: ["m.example"])).sources.map(\.accountID) == ["m2"])
    }

    /// The server shows the same posts as the hashtag, which is no reason to stop there.
    @Test func goesOnBehindPostsOfAnotherSource() async throws {
        let setup = try setUp([("m", .mastodon, "m.example")]) { _, path, cursor in
            cursor == nil ? page([status(90, minute: 90)], next: "90") : path.hasSuffix("public") ? page([status(50, minute: 50)]) : page([status(40, minute: 40)])
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["m.example"]))
        #expect(posts.hasMore)
        posts.loadMore()
        await posts.finishLoading()
        #expect(posts.items.count == 3)
    }

    @Test func oneFailingSourceHoldsNobodyBack() async throws {
        let isDown = Flag()
        let setup = try setUp { host, path, cursor in
            if host == "p.example", isDown.value { return HTTPAnswer(status: 503) }
            if path.hasSuffix("public") { return HTTPAnswer(status: 401 + 21) }
            return host == "m.example" ? cursor == nil ? page([status(70, minute: 70), status(20, minute: 20)]) : page([]) : cursor == nil ? page([status(60, "p.example", minute: 60)], next: "60") : page([status(10, "p.example", minute: 10)])
        }
        let posts = await setup.shown(folder(tags: "sea", servers: ["m.example"]))
        #expect(posts.failures.keys.map(\.question) == [.server], "names the source, not only the account")
        #expect(posts.items.count == 2)
        isDown.value = true
        posts.loadMore()
        await posts.finishLoading()
        #expect(posts.items.count == 3, "the rest no longer waits")
        #expect(!posts.hasMore, "only on request, or it would ask forever")
        isDown.value = false
        posts.retry()
        await posts.finishLoading()
        #expect(posts.items.map(\.id).last == "https://p.example/10")
    }

    @Test func reloadingWithoutAnAnswerKeepsTheList() async throws {
        let isDown = Flag()
        let setup = try setUp([("m", .mastodon, "m.example")]) { _, _, _ in isDown.value ? HTTPAnswer(status: 503) : page([status(1, minute: 1)]) }
        let posts = await setup.shown(folder(tags: "sea"))
        isDown.value = true
        posts.reload()
        await posts.finishLoading()
        #expect(posts.items.count == 1 && posts.failures.count == 1 && posts.reloads == 1)
        isDown.value = false
        posts.retry()
        await posts.finishLoading()
        #expect(posts.items.count == 1 && posts.failures.isEmpty && posts.reloads == 2)
    }

    @Test func loadsAgainOnlyAfterAChange() async throws {
        let setup = try setUp([("m", .mastodon, "m.example"), ("m2", .mastodon, "m.example")]) { _, _, _ in page([status(1, minute: 1)]) }
        var folder = folder(servers: ["m.example"])
        try setup.folders.save(folder)
        let posts = await setup.shown(folder)
        #expect(setup.paths.count == 1, "one account per server is enough")
        #expect(setup.folders.posts(in: folder) === posts)
        folder.name = "Lake"
        try setup.folders.save(folder)
        #expect(setup.folders.posts(in: folder) === posts)
        _ = folder.add(tags: "sea")
        try setup.folders.save(folder)
        #expect(await setup.shown(folder) !== posts)
        _ = try await setup.store.remove(setup.store.accounts[0])
        #expect(await setup.shown(folder).sources.map(\.accountID) == ["m2", "m2"])
    }

    // MARK: Devices

    @Test func devicesShareFoldersAndTheLaterChangeWins() throws {
        let cloud = SharedValues()
        let mac = try setUp(shared: cloud.device()), phone = try setUp(shared: cloud.device())
        var sea = folder(tags: "sea")
        try mac.folders.save(sea)
        #expect(phone.folders.all == [sea])
        sea.name = "Lake"
        try phone.folders.save(sea)
        #expect(mac.folders.all.map(\.name) == ["Lake"])
        sea.name = "River"
        try mac.folders.save(sea)
        #expect(phone.folders.all.map(\.name) == ["River"])
        try phone.folders.delete(sea.id)
        #expect(mac.folders.all.isEmpty)
        #expect(try setUp(shared: cloud.device()).folders.all.isEmpty, "a new device does not bring it back")
    }

    @Test func anEmptyCloudDeletesNothing() throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/folders.json")
        try setUp(file: file).folders.save(folder(tags: "sea"))
        let cloud = SharedValues()
        #expect(try setUp(file: file, shared: cloud.device()).folders.all.count == 1)
        #expect(try setUp(shared: cloud.device()).folders.all.count == 1, "made before the sync was on")
    }
}

/// What iCloud keeps, for several devices.
@MainActor private final class SharedValues {
    private var values: [String: Data] = [:]
    private var devices: [Device] = []
    func device() -> any SharedStorage {
        devices.append(Device(cloud: self))
        return devices.last!
    }

    @MainActor final class Device: SharedStorage {
        let cloud: SharedValues
        private var actions: [@MainActor () -> Void] = []
        init(cloud: SharedValues) { self.cloud = cloud }
        var values: [String: Data] { cloud.values }
        func set(_ data: Data?, for key: String) {
            cloud.values[key] = data
            for device in cloud.devices where device !== self { device.actions.forEach { $0() } }
        }
        func onChange(_ action: @escaping @MainActor () -> Void) { actions.append(action) }
        func synchronize() {}
    }
}
