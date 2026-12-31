import Foundation
@testable import SocialCore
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
