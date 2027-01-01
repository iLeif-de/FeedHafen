import Foundation
@testable import SocialCore
import Synchronization
import Testing

private func status(_ id: Int) -> String {
    #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"public","favourites_count":1}"#
}
private func feedPost(_ key: String) -> String {
    #"{"post":{"uri":"at://did:plc:x/app.bsky.feed.post/\#(key)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T00:00:00Z"}}"#
}
private func query(_ request: URLRequest) -> [String: String] {
    let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(items.map { ($0.name, $0.value ?? "") }) { a, _ in a }
}

@MainActor struct BrowserTests {
    @MainActor struct Setup {
        let detail: Detail, stream: HomeStream, transport: FakeTransport, store: AccountStore
        var account: Account { store.accounts[0] }
        func open(_ timeline: BrowseTimeline) async -> BrowseModel {
            let model = detail.browser.model(timeline, of: account.id)
            await model.finishLoading()
            return model
        }
        func last(_ path: String) -> [String: String]? { transport.requests.withLock { $0.last { $0.url!.path() == path } }.map(query) }
    }

    private func setUp(_ service: Service, _ handler: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = service.network == .atProto ? atID : "m"
        try JSONEncoder().encode([Account(id: id, service: service, server: URL(string: "https://m.example")!, handle: "me", name: "Me")]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: id)
        let transport = FakeTransport(handler)
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil)
        return Setup(detail: Detail(accounts: store, stream: stream), stream: stream, transport: transport, store: store)
    }

    @Test(arguments: [
        (Service.mastodon, BrowseTimeline.server, ["local": "true"]), (.mastodon, .world, [:]),
        (.pixelfed, .server, ["local": "true"]), (.pixelfed, .world, ["remote": "true"]),
    ])
    func asksForTheRightTimeline(service: Service, timeline: BrowseTimeline, expected: [String: String]) async throws {
        let setup = try setUp(service) { _ in ok("[\(status(2)),\(status(1))]") }
        #expect(setup.detail.browser.timelines(of: setup.account) == [.explore, .server, .world])
        let model = await setup.open(timeline)
        #expect(setup.last("/api/v1/timelines/public") == expected.merging(["limit": "40"]) { a, _ in a })
        #expect(model.entries.count == 2)
        #expect(setup.stream.items(in: .home).isEmpty, "never part of the common stream")
    }

    @Test func pagesReloadAndKeepWhileRunning() async throws {
        let setup = try setUp(.mastodon) { request in
            query(request)["max_id"] == nil
                ? HTTPAnswer(status: 200, headers: ["link": #"<https://m.example/x?max_id=2>; rel="next""#], body: Data("[\(status(3)),\(status(2))]".utf8))
                : ok("[\(status(2)),\(status(1))]")
        }
        let model = await setup.open(.world)
        #expect(model.hasMore)
        model.loadMore()
        await model.finishLoading()
        #expect(model.entries.map(\.id) == [3, 2, 1].map { "https://m.example/\($0)" })
        #expect(!model.hasMore)
        let requests = setup.transport.paths.count
        #expect(await setup.open(.world) === model)
        #expect(setup.transport.paths.count == requests, "changing back does not load again")
        model.reload()
        await model.finishLoading()
        #expect(model.entries.count == 2)
        #expect(model.reloads == 2)
    }

    @Test func exploreCountsPagesByOffset() async throws {
        let setup = try setUp(.mastodon) { request in
            query(request)["offset"] == nil
                ? HTTPAnswer(status: 200, headers: ["link": #"<https://m.example/api/v1/trends/statuses?limit=20&offset=20>; rel="next""#], body: Data("[\(status(1)),\(status(7))]".utf8))
                : ok("[\(status(3))]")
        }
        let model = await setup.open(.explore)
        model.loadMore()
        await model.finishLoading()
        #expect(setup.last("/api/v1/trends/statuses") == ["limit": "20", "offset": "20"])
        #expect(model.entries.map(\.id) == [1, 7, 3].map { "https://m.example/\($0)" }, "in the order of the server")
        #expect(!model.hasMore)
    }

    @Test func exploreAtPixelfedIsOneSelection() async throws {
        let setup = try setUp(.pixelfed) { _ in ok(#"{"posts":[\#(status(2)),\#(status(1))]}"#) }
        let model = await setup.open(.explore)
        #expect(setup.last("/api/v1/discover/posts") == ["limit": "40"])
        #expect(model.entries.count == 2)
        #expect(!model.hasMore)
    }

    @Test func repeatedPagesDoNotLoadForever() async throws {
        let setup = try setUp(.mastodon) { request in
            let next = query(request)["max_id"] == "5" ? 6 : 5
            return HTTPAnswer(status: 200, headers: ["link": "<https://m.example/x?max_id=\(next)>; rel=\"next\""], body: Data("[\(status(9))]".utf8))
        }
        let model = await setup.open(.world)
        #expect(model.hasMore)
        model.loadMore()
        await model.finishLoading()
        #expect(!model.hasMore)
    }

    @Test(arguments: [("disabled", AccountError?.some(.timelineUnavailable)), ("public", nil)])
    func tellsWhenSwitchedOff(access: String, problem: AccountError?) async throws {
        let setup = try setUp(.mastodon) { request in
            request.url!.path() == "/api/v2/instance"
                ? ok(#"{"configuration":{"timelines_access":{"live_feeds":{"local":"\#(access)","remote":"public"}}}}"#) : ok("[]")
        }
        #expect(await setup.open(.server).problem == problem)
        #expect(await setup.open(.world).problem == nil)
    }

    @Test func failedReloadKeepsWhatIsShown() async throws {
        let gate = Gate()
        let setup = try setUp(.mastodon) { _ in
            if await gate.isOpened { throw AccountError.noConnection }
            return ok("[\(status(1))]")
        }
        let model = await setup.open(.world)
        await gate.open()
        model.reload()
        await model.finishLoading()
        #expect(model.problem == .noConnection)
        #expect(model.entries.count == 1)
    }

    @Test func reactionsAndDeletionsShowThereToo() async throws {
        let setup = try setUp(.mastodon) { $0.url!.path().contains("/2/") ? HTTPAnswer(status: 404) : $0.httpMethod == "POST" ? ok("{}") : ok("[\(status(2)),\(status(1))]") }
        let model = await setup.open(.world)
        let reactions = Reactions(accounts: setup.store, stream: setup.stream, detail: setup.detail, watchesNetwork: false)
        await reactions.toggle(.like, on: .init(accountID: "m", post: model.entries[1].post))
        #expect(model.entries[1].post.viewer.isLiked)
        await reactions.toggle(.like, on: .init(accountID: "m", post: model.entries[0].post))
        #expect(model.entries.map(\.id) == ["https://m.example/1"])
    }

    // MARK: Lists (A12)

    @Test func ownListsAtMastodon() async throws {
        let setup = try setUp(.mastodon) { request in
            switch request.url!.path() {
            case "/api/v1/lists": ok(#"[{"id":"12","title":"Boats"},{"broken":1},{"id":"channel:3","title":"Local"}]"#)
            case "/api/v1/timelines/list/12": HTTPAnswer(status: 200, headers: ["link": #"<https://m.example/x?max_id=1>; rel="next""#], body: Data("[\(status(2)),\(status(1))]".utf8))
            default: HTTPAnswer(status: 404)
            }
        }
        await setup.detail.browser.loadPinned(of: setup.account)
        let boats = BrowseTimeline.ownList(id: "12", name: "Boats")
        #expect(setup.detail.browser.timelines(of: setup.account) == [.explore, .server, .world, boats, .ownList(id: "channel:3", name: "Local")])
        let model = await setup.open(boats)
        #expect(model.entries.count == 2)
        model.loadMore()
        await model.finishLoading()
        #expect(setup.last("/api/v1/timelines/list/12")?["max_id"] == "1")
        #expect(setup.stream.items(in: .home).isEmpty, "never part of the common timeline")
        #expect(await setup.open(.ownList(id: "gone", name: "Gone")).problem == .timelineUnavailable)
        let count = setup.transport.paths.count
        #expect(await setup.open(.ownList(id: "../home", name: "x")).problem == .timelineUnavailable)
        #expect(setup.transport.paths.count == count, "an id cannot change the address")
    }

    @Test func friendicaShowsOnlyWhatOneMade() async throws {
        let setup = try setUp(.mastodon) { request in
            switch request.url!.path() {
            case "/api/v1/lists": ok(#"[{"id":1,"title":"Friends"},{"id":"2","title":"Sailors"},{"id":"3","title":"Unsure"},{"id":"channel:foryou","title":"For you"},{"id":"channel:7","title":"Boats"},{"id":"group:9","title":"Harbor group"}]"#)
            case "/api/v1/lists/1/accounts": ok("[]")
            case "/api/v1/lists/2/accounts": ok(#"[{"id":"5"}]"#)
            default: HTTPAnswer(status: 503)
            }
        }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.lists.map(\.timeline) == [.ownList(id: "2", name: "Sailors"), .ownList(id: "3", name: "Unsure"), .ownList(id: "channel:7", name: "Boats")])
    }

    @Test func aNewEmptyListShowsAtMastodon() async throws {
        let setup = try setUp(.mastodon) { $0.url!.path() == "/api/v1/lists" ? ok(#"[{"id":"1","title":"New"}]"#) : ok("[]") }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.lists.map(\.timeline) == [.ownList(id: "1", name: "New")])
        #expect(!setup.transport.paths.contains { $0.contains("accounts") })
    }

    @Test(arguments: [(Service.pixelfed, 200), (.mastodon, 404), (.mastodon, 503)]) func withoutListsTheUsualTimelinesStay(service: Service, status: Int) async throws {
        let setup = try setUp(service) { _ in HTTPAnswer(status: status, body: Data(#"[{"id":"1","title":"A"}]"#.utf8)) }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.timelines(of: setup.account) == [.explore, .server, .world])
    }

    // MARK: Bluesky and Eurosky

    private nonisolated static let preferences = #"""
    {"preferences":[{"$type":"app.bsky.actor.defs#adultContentPref","enabled":false},
      {"$type":"app.bsky.actor.defs#savedFeedsPrefV2","items":[
        {"id":"0","type":"timeline","value":"following","pinned":true},{"id":"1","type":"feed","value":"at://f/b","pinned":true},
        {"id":"2","type":"list","value":"at://l/1","pinned":true},{"id":"3","type":"feed","value":"at://f/a","pinned":true},
        {"id":"4","type":"feed","value":"at://f/saved","pinned":false},{"id":"5","type":"feed","value":"at://f/gone","pinned":true}]}]}
    """#

    @Test func pinnedFeedsInTheirOrder() async throws {
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences": ok(Self.preferences)
            case "/xrpc/app.bsky.feed.getFeedGenerators": ok(#"{"feeds":[{"uri":"at://f/a","displayName":"A"},{"uri":"at://f/b","displayName":"B"}]}"#)
            case "/xrpc/app.bsky.graph.getList": ok(#"{"list":{"name":"L"},"items":[]}"#)
            case "/xrpc/app.bsky.graph.getLists": ok(#"{"lists":[]}"#)
            case "/xrpc/app.bsky.feed.getFeed": ok(#"{"feed":[\#(feedPost("p"))],"cursor":"next"}"#)
            case "/xrpc/app.bsky.feed.getListFeed": ok(#"{"feed":[]}"#)
            default: HTTPAnswer(status: 404)
            }
        }
        await setup.detail.browser.loadPinned(of: setup.account)
        let b = BrowseTimeline.feed(uri: "at://f/b", name: "B"), list = BrowseTimeline.list(uri: "at://l/1", name: "L")
        #expect(setup.detail.browser.timelines(of: setup.account) == [b, list, .feed(uri: "at://f/a", name: "A")])
        let asked = setup.transport.requests.withLock { $0.first { $0.url!.path().hasSuffix("getFeedGenerators") }?.url?.query(percentEncoded: false) }
        #expect(asked == "feeds=at://f/b&feeds=at://f/a&feeds=at://f/gone")
        let model = await setup.open(b)
        #expect(setup.last("/xrpc/app.bsky.feed.getFeed")?["feed"] == "at://f/b")
        #expect(model.entries.count == 1)
        #expect(model.hasMore)
        _ = await setup.open(list)
        #expect(setup.last("/xrpc/app.bsky.feed.getListFeed")?["list"] == "at://l/1")
        let before = setup.transport.paths.count
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.transport.paths.count == before)
        #expect(setup.detail.browser.lists.map(\.timeline) == [list], "feeds stay with the account")
    }

    private nonisolated static func lists(_ items: String, cursor: String? = nil) -> HTTPAnswer {
        ok(#"{"lists":[\#(items)]\#(cursor.map { #","cursor":"\#($0)""# } ?? "")}"#)
    }
    private nonisolated static func list(_ uri: String, _ name: String, _ purpose: String = "curatelist") -> String {
        #"{"uri":"\#(uri)","name":"\#(name)","purpose":"app.bsky.graph.defs#\#(purpose)"}"#
    }

    @Test func ownListsNeedNoPinning() async throws {
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences": ok(#"{"preferences":[{"$type":"app.bsky.actor.defs#savedFeedsPrefV2","items":[{"id":"2","type":"list","value":"at://l/1","pinned":true}]}]}"#)
            case "/xrpc/app.bsky.graph.getList": ok(#"{"list":{"name":"Pinned"},"items":[]}"#)
            case "/xrpc/app.bsky.graph.getLists":
                query(request)["cursor"] == nil ? Self.lists(Self.list("at://l/2", "Boats") + "," + Self.list("at://l/m", "Muted", "modlist") + #",{"broken":1}"#, cursor: "c")
                    : Self.lists(Self.list("at://l/1", "Pinned") + "," + Self.list("at://l/3", "Friends"))
            default: HTTPAnswer(status: 404)
            }
        }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.timelines(of: setup.account) == [.list(uri: "at://l/1", name: "Pinned"), .list(uri: "at://l/2", name: "Boats"), .list(uri: "at://l/3", name: "Friends")])
        #expect("atproto:" + (setup.last("/xrpc/app.bsky.graph.getLists")?["actor"] ?? "") == setup.account.id)
    }

    @Test(arguments: [Service.bluesky, .mastodon]) func changesShowWithoutRestart(service: Service) async throws {
        let state = Mutex((name: "Boats" as String?, isDown: false))
        let setup = try setUp(service) { request in
            let (name, isDown) = state.withLock { $0 }
            return switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences": ok(#"{"preferences":[]}"#)
            case "/xrpc/app.bsky.graph.getLists": isDown ? HTTPAnswer(status: 503) : Self.lists(name.map { Self.list("at://l/1", $0) } ?? "")
            case "/api/v1/lists": isDown ? HTTPAnswer(status: 503) : ok(name.map { #"[{"id":"1","title":"\#($0)"}]"# } ?? "[]")
            default: HTTPAnswer(status: 404)
            }
        }
        func named(_ name: String) -> BrowseTimeline { service == .mastodon ? .ownList(id: "1", name: name) : .list(uri: "at://l/1", name: name) }
        let browser = setup.detail.browser
        var time = Date(timeIntervalSince1970: 0)
        browser.now = { time }
        #expect(browser.lists.isEmpty)
        await browser.refreshPinned()
        let boats = OwnList(timeline: named("Boats"), accountID: setup.account.id)
        #expect(browser.lists == [boats], "without opening the account")

        state.withLock { $0.name = "Ships" }
        await browser.refreshPinned()
        #expect(browser.timelines(of: setup.account).last == named("Boats"), "not more often than once a minute")
        time += 61
        await browser.refreshPinned()
        #expect(browser.timelines(of: setup.account).last == named("Ships"))
        #expect(browser.present(boats)?.timeline == named("Ships"))
        #expect(browser.present(OwnList(timeline: named("Boats"), accountID: "gone")) == nil)

        time += 61
        state.withLock { $0.isDown = true }
        await browser.refreshPinned()
        #expect(browser.timelines(of: setup.account).last == named("Ships"), "what is known stays")
        #expect(!browser.couldNotLoad(setup.account))

        state.withLock { $0 = (nil, false) }
        await browser.refreshPinned()
        #expect(browser.present(boats) == nil)
        #expect(browser.lists.isEmpty)
    }

    @Test func newlyPinnedFeedShowsWithoutRestart() async throws {
        let isPinned = Mutex(false)
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences":
                ok(#"{"preferences":[{"$type":"app.bsky.actor.defs#savedFeedsPrefV2","items":[{"id":"1","type":"feed","value":"at://f/a","pinned":\#(isPinned.withLock(\.self))}]}]}"#)
            case "/xrpc/app.bsky.feed.getFeedGenerators": ok(#"{"feeds":[{"uri":"at://f/a","displayName":"A"}]}"#)
            case "/xrpc/app.bsky.graph.getLists": Self.lists("")
            default: HTTPAnswer(status: 404)
            }
        }
        let browser = setup.detail.browser
        await browser.loadPinned(of: setup.account)
        #expect(browser.timelines(of: setup.account).isEmpty)
        isPinned.withLock { $0 = true }
        // The account's settings were read a minute ago and would otherwise count as fresh.
        browser.now = { Date.now + 61 }
        await browser.refreshPinned()
        #expect(browser.timelines(of: setup.account) == [.feed(uri: "at://f/a", name: "A")])
    }

    @Test func pinnedFeedsShowWithoutTheLists() async throws {
        let isDown = Mutex(true)
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences": ok(#"{"preferences":[{"$type":"app.bsky.actor.defs#savedFeedsPrefV2","items":[{"id":"1","type":"feed","value":"at://f/a","pinned":true}]}]}"#)
            case "/xrpc/app.bsky.feed.getFeedGenerators": ok(#"{"feeds":[{"uri":"at://f/a","displayName":"A"}]}"#)
            case "/xrpc/app.bsky.graph.getLists": isDown.withLock(\.self) ? HTTPAnswer(status: 503) : Self.lists(Self.list("at://l/1", "Boats"))
            default: HTTPAnswer(status: 404)
            }
        }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.timelines(of: setup.account) == [.feed(uri: "at://f/a", name: "A")])
        isDown.withLock { $0 = false }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.timelines(of: setup.account).count == 2, "asked again at once")
    }

    @Test func failureOfPinnedFeedsIsShown() async throws {
        let setup = try setUp(.bluesky) { _ in throw AccountError.noConnection }
        await setup.detail.browser.loadPinned(of: setup.account)
        #expect(setup.detail.browser.couldNotLoad(setup.account))
        #expect(setup.detail.browser.timelines(of: setup.account).isEmpty)
    }

    @Test func goneFeed() async throws {
        let setup = try setUp(.eurosky) { _ in HTTPAnswer(status: 400) }
        #expect(await setup.open(.feed(uri: "at://f/x", name: "X")).problem == .timelineUnavailable)
    }

    // MARK: Hashtags (A23)

    @Test(arguments: [
        ("<p>See <a href=\"https://m.example/tags/Hafen\" class=\"mention hashtag\">#<span>Hafen</span></a>!</p>", "https://m.example/tags/Hafen", "Hafen"),
        ("<a href=\"https://p.example/discover/tags/see?src=hash\">#see</a>", "https://p.example/discover/tags/see?src=hash", "see"),
        ("<a href=\"https://blog.example/tags/boats\">my boats</a>", "https://blog.example/tags/boats", nil),
        ("<a href=\"https://m.example/@ann\">@ann</a>", "https://m.example/@ann", nil),
        ("<a href=\"https://x.example/1\">#1</a> <a href=\"https://x.example/2\">#a/../b</a>", "https://x.example/1", nil),
        ("<a href=\"https://x.example/1\">#1</a> <a href=\"https://x.example/2\">#a/../b</a>", "https://x.example/2", nil),
        ("<a href=\"https://m.example/tags/a\">#a</a>", "https://m.example/tags/b", nil),
    ] as [(String, String, String?)])
    func tellsHashtagsFromOtherLinks(html: String, link: String, expected: String?) {
        #expect(HTMLText.parse(html).hashtag(linkedTo: URL(string: link)!) == expected)
    }

    private func openTag(_ setup: Setup, _ name: String) async throws -> BrowseModel {
        setup.detail.openTag(name, through: [setup.account.id], startsOver: true)
        guard case .tag(let model)? = setup.detail.page else { throw AccountError.invalidInput }
        await model.finishLoading()
        return model
    }

    @Test(arguments: [Service.mastodon, .pixelfed]) func tagAtActivityPub(service: Service) async throws {
        let setup = try setUp(service) { _ in
            HTTPAnswer(status: 200, headers: ["link": #"<https://m.example/x?max_id=1>; rel="next""#], body: Data("[\(status(2)),\(status(1))]".utf8))
        }
        let model = try await openTag(setup, "Häfen")
        #expect(setup.transport.requests.withLock { $0.last?.url?.absoluteString } == "https://m.example/api/v1/timelines/tag/H%C3%A4fen?limit=40")
        #expect(model.entries.count == 2)
        model.loadMore()
        await model.finishLoading()
        #expect(setup.transport.requests.withLock { $0.last }.map(query)?["max_id"] == "1")
        #expect(setup.stream.items(in: .home).isEmpty)
        let count = setup.transport.paths.count
        setup.detail.openTag("häfen", through: [setup.account.id], startsOver: false)
        #expect(setup.detail.pages.count == 1, "the same tag does not open twice")
        #expect(setup.transport.paths.count == count)
    }

    @Test func tagAtBluesky() async throws {
        let view = #"{"uri":"at://did:plc:x/app.bsky.feed.post/1","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T00:00:00Z"}"#
        let setup = try setUp(.bluesky) { _ in ok(#"{"posts":[\#(view),{"broken":1}],"cursor":"50"}"#) }
        let model = try await openTag(setup, "Hafen")
        #expect(setup.last("/xrpc/app.bsky.feed.searchPosts") == ["q": "#Hafen", "sort": "latest", "limit": "50"])
        #expect(model.entries.map(\.id) == ["at://did:plc:x/app.bsky.feed.post/1"])
        #expect(model.hasMore)
        setup.detail.update("at://did:plc:x/app.bsky.feed.post/1", for: setup.account.id) { $0.viewer.isLiked = true }
        #expect(model.entries[0].post.viewer.isLiked, "reactions show here, too")
        setup.detail.postDeleted("at://did:plc:x/app.bsky.feed.post/1")
        #expect(model.entries.isEmpty)
    }

    @Test func refusedTag() async throws {
        let setup = try setUp(.mastodon) { _ in HTTPAnswer(status: 422) }
        #expect(try await openTag(setup, "a").problem == .timelineUnavailable)
    }

    @Test func tagCannotChangeTheAddress() async throws {
        let setup = try setUp(.mastodon) { _ in ok("[]") }
        #expect(try await openTag(setup, "../../v1/accounts").problem == .timelineUnavailable)
        #expect(setup.transport.paths.isEmpty)
    }

    @Test func shortAccountNames() {
        func account(_ id: String, _ service: Service, _ handle: String) -> Account { Account(id: id, service: service, server: URL(string: "https://m.example")!, handle: handle, name: "Me") }
        let one = account("1", .mastodon, "me@m.example"), two = account("2", .mastodon, "work@o.example"), blue = account("3", .bluesky, "me.example.social")
        #expect(one.shortLabel(among: [one, blue]) == "Mastodon")
        #expect(one.shortLabel(among: [one, two, blue]) == "Mastodon · me")
        #expect(blue.shortLabel(among: [blue, account("4", .bluesky, "x.example")]) == "Bluesky · me")
    }
}
