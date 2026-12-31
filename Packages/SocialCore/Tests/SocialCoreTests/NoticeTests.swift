import Foundation
@testable import SocialCore
import Synchronization
import Testing

private func at(_ minute: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60) }
private func person(_ name: String, _ number: Int = 5) -> String { #"{"id":"\#(number)","acct":"\#(name)","display_name":"\#(name)"}"# }
private func status(_ id: Int, answering: Int? = nil) -> String {
    #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:00Z","account":\#(person("ann")),"content":"x","visibility":"public""#
        + (answering.map { #","in_reply_to_id":"1","in_reply_to_account_id":"\#($0)""# } ?? "") + "}"
}
private func notice(_ id: Int, _ type: String = "follow", minute: Int? = nil, status: String? = nil) -> String {
    #"{"id":"\#(id)","type":"\#(type)","created_at":"\#(at(minute ?? id).ISO8601Format())","account":\#(person("ann"))"# + (status.map { #","status":\#($0)"# } ?? "") + "}"
}
private func query(_ request: URLRequest) -> [URLQueryItem] { URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [] }

/// Notifications with the numbers `oldest...newest`, 40 per page; number = minute.
private final class Server: Sendable {
    struct State { var newest: Int, oldest = 1, status = 200, missing: Set<Int> = [] }
    let state: Mutex<State>
    init(_ newest: Int, oldest: Int = 1) { state = Mutex(State(newest: newest, oldest: oldest)) }
    func set(_ change: @Sendable (inout State) -> Void) { state.withLock { change(&$0) } }
    func answer(_ request: URLRequest) -> HTTPAnswer {
        let state = state.withLock { $0 }
        guard state.status == 200 else { return HTTPAnswer(status: state.status) }
        let limit = query(request).first { $0.name == "max_id" }?.value.flatMap(Int.init) ?? Int.max
        let numbers = Array((state.oldest..<max(state.oldest, min(state.newest + 1, limit))).reversed().filter { !state.missing.contains($0) }.prefix(40))
        let link = numbers.last.map { ["link": #"<https://x.example/n?max_id=\#($0)>; rel="next""#] } ?? [:]
        return HTTPAnswer(status: 200, headers: link, body: Data("[\(numbers.map { notice($0) }.joined(separator: ","))]".utf8))
    }
}

@MainActor struct NoticeTests {
    @MainActor private struct Setup {
        let store: AccountStore, detail: Detail, transport: FakeTransport, file: URL
        var notices: Notices { detail.notices }
        /// As after quitting and starting again.
        func restarted() -> Notices { Notices(accounts: store, file: file, now: { at(1000) }) }
    }

    private func setUp(_ accounts: [Account], _ handler: @escaping FakeTransport.Handler) throws -> Setup {
        let folder = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = folder.appending(path: "accounts.json"), file = folder.appending(path: "notices.json")
        try JSONEncoder().encode(accounts).write(to: list)
        let secrets = MemoryCredentials()
        for account in accounts { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport(handler)
        let store = AccountStore(file: list, credentials: secrets, transport: transport)
        return Setup(store: store, detail: Detail(accounts: store, stream: HomeStream(store: store, cache: nil), noticesFile: file), transport: transport, file: file)
    }
    private func account(_ host: String, _ service: Service = .mastodon) -> Account {
        Account(id: "activitypub:\(host)/7", service: service, server: URL(string: "https://\(host)")!, handle: "me@\(host)", name: "Me")
    }
    private func setUp(_ servers: [String: Server]) throws -> Setup {
        try setUp(servers.keys.sorted().map { account($0) }) { servers[$0.url!.host()!]!.answer($0) }
    }
    private func numbers(_ notices: Notices) -> [Int] { notices.items.map { Int($0.date.timeIntervalSince(at(0)) / 60) } }

    // MARK: Reading answers

    @Test func namesEveryKind() async throws {
        let types = ["favourite", "reblog", "share", "mention", "comment", "quote", "follow", "follow_request", "poll", "status", "update", "story:react"]
        let setup = try setUp([account("m.example", .pixelfed)]) { _ in
            ok("[\(types.enumerated().map { notice(90 - $0.offset, $0.element) }.joined(separator: ",")),{\"id\":3},\(notice(2, "mention", status: status(8, answering: 7))),\(notice(1, "mention", status: status(9, answering: 6)))]")
        }
        await setup.notices.refresh()
        #expect(setup.notices.items.map(\.kind) == [.like, .repost, .repost, .mention, .reply, .quote, .follow, .followRequest, .pollEnded, .newPost, .edited, .other, .reply, .mention],
                "a broken one costs nothing, an unknown one appears as other, and only an answer to me is a reply")
        #expect(setup.notices.items[12].showsWholePost)
        #expect(setup.notices.items[0].person?.handle == "ann@m.example")
    }

    @Test func fetchesPostsAtBluesky() async throws {
        let mine = "at://did:plc:me/app.bsky.feed.post/a", theirs = "at://did:plc:x/app.bsky.feed.post/b"
        @Sendable func item(_ reason: String, _ uri: String, _ minute: Int, subject: String) -> String {
            #"{"uri":"\#(uri)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"reason":"\#(reason)","indexedAt":"\#(at(minute).ISO8601Format())","record":{"subject":\#(subject)}}"#
        }
        let account = Account(id: "atproto:did:plc:me", service: .bluesky, server: URL(string: "https://b.example")!, handle: "me", name: "Me")
        let setup = try setUp([account]) { request in
            if request.url!.path().hasSuffix("listNotifications") {
                return ok("{\"notifications\":[" + [
                    item("like", "at://did:plc:x/app.bsky.feed.like/1", 9, subject: "{\"uri\":\"\(mine)\",\"cid\":\"c\"}"),
                    item("reply", theirs, 8, subject: "null"),
                    item("follow", "at://did:plc:x/app.bsky.graph.follow/1", 7, subject: "\"did:plc:me\""),
                    item("repost", "at://did:plc:x/app.bsky.feed.repost/1", 6, subject: "{\"uri\":\"at://did:plc:me/app.bsky.feed.post/gone\"}"),
                    item("like-via-repost", "at://did:plc:x/app.bsky.feed.like/1", 5, subject: "{\"uri\":\"\(mine)\"}"),
                    item("starterpack-joined", "at://did:plc:x/app.bsky.graph.starterpack/1", 4, subject: "null"),
                ].joined(separator: ",") + "]}")
            }
            let posts = query(request).compactMap(\.value).filter { !$0.hasSuffix("gone") }.map {
                #"{"uri":"\#($0)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T00:00:00Z"}"#
            }
            return ok("{\"posts\":[\(posts.joined(separator: ","))]}")
        }
        await setup.notices.refresh()
        #expect(setup.notices.problems.isEmpty)
        #expect(setup.notices.items.map(\.kind) == [.like, .reply, .follow, .repost, .likeOfShared, .other])
        #expect(setup.notices.items.map { $0.post?.id } == [mine, theirs, nil, nil, mine, nil])
        #expect(Set(setup.notices.items.map(\.id)).count == 6)
        #expect(setup.transport.requests.withLock { $0.filter { $0.httpMethod != "GET" } }.isEmpty, "the service is not told what was seen")
    }

    @Test func asksForAtMost25PostsAtOnce() async throws {
        let account = Account(id: "atproto:did:plc:me", service: .eurosky, server: URL(string: "https://b.example")!, handle: "me", name: "Me")
        let setup = try setUp([account]) { request in
            guard request.url!.path().hasSuffix("listNotifications") else { return ok(#"{"posts":[]}"#) }
            return ok("{\"notifications\":[" + (1...30).reversed().map {
                #"{"uri":"at://did:plc:x/app.bsky.feed.post/\#($0)","author":{"did":"did:plc:x","handle":"x.example"},"reason":"mention","indexedAt":"\#(at($0).ISO8601Format())"}"#
            }.joined(separator: ",") + "]}")
        }
        await setup.notices.refresh()
        let sizes = setup.transport.requests.withLock { $0.filter { $0.url!.path().hasSuffix("getPosts") }.map { query($0).count } }
        #expect(sizes == [25, 5])
        #expect(setup.notices.items.count == 30, "deleted posts still leave the notification")
        #expect(!setup.notices.items[0].showsWholePost)
    }

    @Test func newPostOfAChosenPersonAtBluesky() async throws {
        let uri = "at://did:plc:x/app.bsky.feed.post/n"
        let account = Account(id: "atproto:did:plc:me", service: .bluesky, server: URL(string: "https://b.example")!, handle: "me", name: "Me")
        let setup = try setUp([account]) { request in
            guard request.url!.path().hasSuffix("listNotifications") else {
                return ok(#"{"posts":[{"uri":"\#(uri)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"\#(at(1).ISO8601Format())"}]}"#)
            }
            return ok(#"{"notifications":[{"uri":"\#(uri)","author":{"did":"did:plc:x","handle":"x.example"},"reason":"subscribed-post","indexedAt":"\#(at(1).ISO8601Format())"}]}"#)
        }
        await setup.notices.refresh()
        #expect(setup.notices.items.map(\.kind) == [.newPost])
        #expect(setup.notices.items.first?.post?.id == uri)
    }

    // MARK: List and counter

    @Test func comingBackLeavesTheOpenListAlone() async throws {
        let server = Server(100), setup = try setUp(["a.example": server]), clock = Mutex(at(1000))
        let notices = Notices(accounts: setup.store, file: nil, now: { clock.withLock { $0 } })
        await notices.refreshAfterReturn()
        #expect(setup.transport.paths.isEmpty, "the start does the first fetching")
        await notices.start()
        notices.open()
        let reloads = notices.reloads, before = setup.transport.paths.count
        await notices.refreshAfterReturn()
        #expect(setup.transport.paths.count == before, "too soon")
        clock.withLock { $0 += 60 }
        await notices.refreshAfterReturn()
        #expect(setup.transport.paths.count > before)
        #expect(notices.reloads == reloads, "the view stays where it is")
    }

    @Test func mixesAccountsAndStopsAtTheHorizon() async throws {
        let setup = try setUp(["a.example": Server(100), "b.example": Server(90, oldest: 1), "c.example": Server(70, oldest: 65)])
        await setup.notices.refresh()
        #expect(numbers(setup.notices) == numbers(setup.notices).sorted(by: >))
        // c has only six, but the app learns that only from the next page.
        #expect(numbers(setup.notices).last == 65)
        var before = setup.notices.items
        while setup.notices.hasOlder {
            await setup.notices.loadOlder()
            #expect(Array(setup.notices.items.prefix(before.count)) == before, "nothing slips in above")
            before = setup.notices.items
        }
        #expect(setup.notices.items.count == 100 + 90 + 6)
    }

    @Test func firstLoadingCountsNothingLaterOnesDo() async throws {
        let server = Server(50)
        let setup = try setUp(["a.example": server])
        await setup.notices.refresh()
        #expect(setup.notices.newCount == 0)
        server.set { $0.newest = 53 }
        await setup.notices.refresh()
        #expect(setup.notices.newCount == 3)

        setup.notices.open()
        #expect(setup.notices.newCount == 0)
        #expect(setup.notices.highlighted.count == 3, "still marked while open")
        server.set { $0.newest = 54 }
        await setup.notices.refresh()
        #expect(setup.notices.newCount == 0)
        #expect(setup.notices.highlighted == [setup.notices.items[0].id])
        setup.notices.close()
        #expect(setup.notices.highlighted.isEmpty)
        await setup.notices.refresh()
        #expect(setup.notices.newCount == 0)
    }

    @Test func lateHistoryOfAnEmptyListIsNotNew() async throws {
        let server = Server(0)
        let setup = try setUp(["a.example": server])
        let late = Notices(accounts: setup.store, file: nil, now: { at(1000) })
        await late.refresh()
        server.set { $0.newest = 50 }
        await late.refresh()
        #expect(late.items.count == 40)
        #expect(late.newCount == 0)
    }

    @Test func refreshClosesTheGapAndDropsWhatWasTakenBack() async throws {
        let server = Server(50)
        let setup = try setUp(["a.example": server])
        await setup.notices.refresh()
        server.set { $0.newest = 130; $0.missing = [50, 120] }
        await setup.notices.refresh()
        #expect(numbers(setup.notices) == (11...130).reversed().filter { $0 != 120 && $0 != 50 })
        #expect(setup.notices.newCount == 79)
        server.set { $0.newest = 5000 }
        await setup.notices.refresh()
        #expect(setup.notices.items.count == 40 * Notices.maximumCatchUpPages, "too far apart: starts over, no hidden hole")
        #expect(setup.notices.hasOlder)
    }

    @Test func scrollingBackContinuesAfterARefresh() async throws {
        let server = Server(200)
        let setup = try setUp(["a.example": server])
        await setup.notices.refresh()
        await setup.notices.loadOlder()
        server.set { $0.newest = 201 }
        await setup.notices.refresh()
        while setup.notices.hasOlder { await setup.notices.loadOlder() }
        #expect(numbers(setup.notices) == Array((1...201).reversed()))
    }

    @Test func failingAccountIsNamedAndHoldsNobodyBack() async throws {
        let bad = Server(20)
        bad.set { $0.status = 429 }
        let setup = try setUp(["a.example": Server(50), "b.example": bad])
        await setup.notices.refresh()
        #expect(setup.notices.problems == ["activitypub:b.example/7": .rateLimited])
        #expect(setup.notices.items.count == 40)
        await setup.notices.refresh()
        #expect(setup.transport.requests.withLock { $0.count { $0.url!.host() == "b.example" } } == 1, "waits after too many requests")
    }

    // MARK: Storing

    @Test func remembersOverARestart() async throws {
        let server = Server(50)
        let setup = try setUp(["a.example": server])
        await setup.notices.start()
        server.set { $0.newest = 150 }
        await setup.notices.refresh()
        #expect(setup.notices.newCount == 100)
        await setup.notices.flush()

        server.set { $0.status = 503 }
        let offline = setup.restarted()
        await offline.start()
        #expect(offline.items.count == setup.notices.items.count)
        #expect(offline.newCount == 100)
        #expect(!offline.hasOlder)

        server.set { $0.status = 200; $0.newest = 151 }
        await offline.refresh()
        #expect(offline.newCount == 101, "unseen ones below the first page still count")
        offline.open()
        await offline.flush()
        let again = setup.restarted()
        await again.start()
        #expect(again.newCount == 0)
    }

    @Test func storedOnesExpireAfterSevenDays() async throws {
        let setup = try setUp(["a.example": Server(50)])
        await setup.notices.start()
        await setup.notices.flush()
        let later = Notices(accounts: setup.store, file: setup.file, now: { at(30 + 7 * 24 * 60) })
        await later.start()
        #expect(later.items.count == 40, "the service still has them")
        let silent = Server(50)
        silent.set { $0.status = 503 }
        let offline = Notices(accounts: try setUp(["a.example": silent]).store, file: setup.file, now: { at(30 + 7 * 24 * 60) })
        await offline.start()
        #expect(numbers(offline) == Array((30...50).reversed()))
    }

    @Test func removedAccountLeavesNothing() async throws {
        let setup = try setUp(["a.example": Server(50), "b.example": Server(45)])
        await setup.notices.start()
        _ = try await setup.store.remove(setup.store.accounts[0])
        setup.detail.accountsChanged()
        await setup.notices.flush()
        #expect(Set(setup.notices.items.map(\.accountID)) == ["activitypub:b.example/7"])
        #expect(!String(decoding: try Data(contentsOf: setup.file), as: UTF8.self).contains("a.example"))
    }

    // MARK: Reacting

    @Test func showsReactionsAndDeletions() async throws {
        let setup = try setUp([account("m.example")]) { request in
            request.httpMethod == "POST" ? ok(status(8)) : ok("[\(notice(3, "mention", status: status(8))),\(notice(2, "favourite", status: status(9))),\(notice(1))]")
        }
        await setup.notices.refresh()
        let reactions = Reactions(accounts: setup.store, stream: HomeStream(store: setup.store, cache: nil), detail: setup.detail, watchesNetwork: false)
        let post = try #require(setup.notices.items[0].post)
        await reactions.toggle(.like, on: .init(accountID: setup.notices.items[0].accountID, post: post))
        #expect(reactions.failure == nil)
        #expect(setup.notices.items[0].post?.viewer.isLiked == true)
        setup.detail.postDeleted(post.id)
        #expect(setup.notices.items.map(\.kind) == [.like, .follow])
    }
}
