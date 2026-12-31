import Foundation
@testable import SocialCore
import Testing

private func status(_ id: Int, _ host: String = "m.example", hour: Int = 0) -> String {
    #"{"id":"\#(id)","uri":"https://\#(host)/\#(id)","url":"https://\#(host)/@a/\#(id)","created_at":"2026-01-01T\#(String(format: "%02d", hour)):00:00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"public"}"#
}
private func view(_ key: String, hour: Int) -> String {
    #"{"uri":"at://did:plc:x/app.bsky.feed.post/\#(key)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T\#(String(format: "%02d", hour)):00:00Z"}"#
}

@MainActor struct SearchTests {
    @MainActor struct Setup {
        let detail: Detail, stream: HomeStream, transport: FakeTransport, store: AccountStore
        var model: SearchModel { detail.search }
        func search(_ text: String) async {
            model.text = text
            model.start()
            await model.finishLoading()
        }
        func queries(_ host: String, _ path: String) -> [[String: String]] {
            transport.requests.withLock { $0 }.filter { $0.url!.host() == host && $0.url!.path() == path }.map(Self.query)
        }
        nonisolated static func query(_ request: URLRequest) -> [String: String] {
            Dictionary((URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        }
    }

    /// Two Mastodon accounts and one at Bluesky.
    private func setUp(_ handler: @escaping @Sendable (_ host: String, _ path: String, _ query: [String: String]) async throws -> HTTPAnswer) throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let list = [("m", Service.mastodon, "m.example"), ("n", .mastodon, "n.example"), (atID, .bluesky, "b.example")]
        try JSONEncoder().encode(list.map { Account(id: $0.0, service: $0.1, server: URL(string: "https://\($0.2)")!, handle: "me", name: "Me") }).write(to: file)
        let secrets = MemoryCredentials()
        for (id, _, _) in list { try secrets.save(Credentials(accessToken: "t"), for: id) }
        let transport = FakeTransport { try await handler($0.url!.host()!, $0.url!.path(), Setup.query($0)) }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil)
        return Setup(detail: Detail(accounts: store, stream: stream), stream: stream, transport: transport, store: store)
    }

    private nonisolated static func empty(_ path: String) -> HTTPAnswer {
        path.hasPrefix("/xrpc") ? ok(#"{"posts":[],"actors":[]}"#) : ok(#"{"accounts":[],"statuses":[],"hashtags":[]}"#)
    }

    @Test func mixesPostsOfAllAccounts() async throws {
        let setup = try setUp { host, path, query in
            if query["type"] == "statuses" { return ok(#"{"accounts":[],"hashtags":[],"statuses":[\#(host == "m.example" ? status(1, hour: 1) + "," + status(3, hour: 3) : status(3, hour: 3)),{"broken":1}]}"#) }
            if path.hasSuffix("searchPosts") { return ok(#"{"posts":[\#(view("k", hour: 2))]}"#) }
            return Self.empty(path)
        }
        await setup.search("  sea wind ")
        let posts = try #require(setup.model.posts)
        #expect(posts.items.map(\.id) == ["https://m.example/3", "at://did:plc:x/app.bsky.feed.post/k", "https://m.example/1"], "newest first, each once")
        #expect(posts.items[0].copies.map(\.accountID) == ["m", "n"])
        #expect(setup.queries("m.example", "/api/v2/search").contains(["q": "sea wind", "type": "statuses", "limit": "20"]))
        #expect(setup.queries("b.example", "/xrpc/app.bsky.feed.searchPosts") == [["q": "sea wind", "sort": "latest", "limit": "20"]])
        #expect(setup.model.tags.isEmpty, "two words are no hashtag")
        #expect(setup.stream.items(in: .home).isEmpty)
        setup.detail.update("https://m.example/3", for: "n") { $0.viewer.isLiked = true }
        #expect(posts.items[0].copies.map(\.post.viewer.isLiked) == [false, true])
        setup.detail.postDeleted("https://m.example/3")
        #expect(posts.items.count == 2)
    }

    @Test func hiddenPersonStaysForOtherAccounts() async throws {
        let setup = try setUp { host, path, query in
            guard query["type"] == "statuses" else { return Self.empty(path) }
            return ok(#"{"statuses":[\#(host == "m.example" ? status(1, hour: 1) + "," + status(3, hour: 3) : status(3, hour: 3))]}"#)
        }
        await setup.search("sea")
        let posts = try #require(setup.model.posts), person = posts.items[0].copies[0].post.author.id
        setup.detail.hide("somebody else", from: "m")
        #expect(posts.items.count == 2)
        setup.detail.hide(person, from: "m")
        #expect(posts.items.map(\.id) == ["https://m.example/3"])
        #expect(posts.items.first?.copies.map(\.accountID) == ["n"])
    }

    @Test func nothingLeavesBeforeTheReturnKey() async throws {
        let setup = try setUp { _, path, _ in Self.empty(path) }
        setup.model.text = "secret"
        setup.model.choose("m")
        await setup.search("   ")
        #expect(setup.transport.paths.isEmpty)
        await setup.search("sea")
        #expect(setup.transport.requests.withLock { $0.allSatisfy { $0.url!.host() == "m.example" } }, "only the chosen account")
        setup.model.choose(nil)
        await setup.model.finishLoading()
        #expect(!setup.queries("b.example", "/xrpc/app.bsky.feed.searchPosts").isEmpty, "another choice searches again")
    }

    @Test func aFailingAccountIsNamedAndAskedAgain() async throws {
        let setup = try setUp { host, path, query in
            if host == "n.example" { return HTTPAnswer(status: 503) }
            return query["type"] == "statuses" ? ok(#"{"statuses":[\#(status(1))]}"#) : Self.empty(path)
        }
        await setup.search("sea")
        let posts = try #require(setup.model.posts)
        #expect(posts.items.count == 1)
        #expect(posts.problems == ["n": .serverProblem(status: 503)])
        #expect(setup.model.problems == ["n": .serverProblem(status: 503)])
        #expect(posts.emptyHanded == [atID])
        let count = setup.transport.paths.count
        posts.retry()
        await posts.finishLoading()
        #expect(setup.transport.paths.count == count + 1, "only the one that failed")
        #expect(posts.items.count == 1)
    }

    @Test func loadsMoreBelowWhatIsThere() async throws {
        let setup = try setUp { host, path, query in
            guard host == "m.example", query["type"] == "statuses" else {
                if path.hasSuffix("searchPosts") { return query["cursor"] == nil ? ok(#"{"posts":[\#(view("a", hour: 5))],"cursor":"c"}"#) : ok(#"{"posts":[\#(view("b", hour: 23))]}"#) }
                return Self.empty(path)
            }
            let start = Int(query["offset"] ?? "0")!
            return ok(#"{"statuses":[\#((start..<min(start + 20, 25)).map { status($0) }.joined(separator: ","))]}"#)
        }
        await setup.search("sea")
        let posts = try #require(setup.model.posts), before = posts.items.map(\.id)
        #expect(before.count == 21)
        #expect(posts.hasMore)
        posts.loadMore()
        await posts.finishLoading()
        #expect(Array(posts.items.map(\.id).prefix(21)) == before, "nothing slips in above")
        #expect(posts.items[21].id.hasSuffix("/b"))
        #expect(posts.items.count == 27)
        #expect(!posts.hasMore)
    }

    @Test func theSamePageAgainEnds() async throws {
        let page = (0..<20).map { status($0) }.joined(separator: ",")
        let setup = try setUp { _, path, query in query["type"] == "statuses" ? ok(#"{"statuses":[\#(page)]}"#) : Self.empty(path) }
        await setup.search("sea")
        #expect(setup.model.posts?.hasMore == true)
        setup.model.posts?.loadMore()
        await setup.model.posts?.finishLoading()
        #expect(setup.model.posts?.hasMore == false)
    }

    @Test func mixesPeopleAndHashtags() async throws {
        let setup = try setUp { host, path, query in
            switch query["type"] {
            case "accounts": ok(host == "m.example" ? #"{"accounts":[{"id":"1","acct":"ann"},{"id":"2","acct":"ben@n.example"}]}"# : #"{"accounts":[{"id":"9","acct":"ben"}]}"#)
            case "hashtags": ok(host == "m.example" ? #"{"hashtags":[{"name":"seaside"},{"name":"Sea"}]}"# : #"{"hashtags":[{"name":"SEASIDE"},{"name":"seal"}]}"#)
            default: path.hasSuffix("searchActors") ? ok(#"{"actors":[{"did":"did:plc:z","handle":"zoe.example"}]}"#) : Self.empty(path)
            }
        }
        await setup.search("sea")
        #expect(setup.model.people.map(\.id) == ["ann@m.example", "ben@n.example", "did:plc:z"])
        #expect(setup.model.people[1].accountIDs == ["m", "n"])
        #expect(setup.model.tags == ["sea", "seaside", "seal"], "the word itself first")
        #expect(setup.model.kind == .posts)
    }

    @Test(arguments: [("#sea", SearchModel.Kind.tags), ("@ann@m.example", .people), ("sea", .posts)]) func signsChooseTheKind(text: String, kind: SearchModel.Kind) async throws {
        let setup = try setUp { _, path, _ in Self.empty(path) }
        await setup.search(text)
        #expect(setup.model.kind == kind)
        if kind == .people { #expect(setup.queries("b.example", "/xrpc/app.bsky.actor.searchActors").first?["q"] == "ann@m.example") }
    }

    @Test(arguments: [("sea", "sea"), ("#Häfen_1", "Häfen_1"), ("2026", nil), ("a b", nil), ("../x", nil), ("#", nil)] as [(String, String?)])
    func wordsAsHashtags(text: String, expected: String?) { #expect(SearchModel.tag(text) == expected) }

    @Test(arguments: [("https://m.example/@a/1", true), ("http://m.example/@a/1", false), ("https://m.example", false), ("see https://m.example/1", false), ("m.example/1", false), ("javascript:x", false)])
    func tellsLinks(text: String, isLink: Bool) { #expect((SearchModel.link(text) != nil) == isLink) }

    @Test func aLinkFindsThePost() async throws {
        let setup = try setUp { host, path, query in
            query["type"] == "statuses" && host == "m.example" ? ok(#"{"statuses":[\#(status(7, "o.example"))]}"#) : Self.empty(path)
        }
        await setup.search("https://o.example/@a/7")
        let item = try #require(setup.model.linked)
        #expect(item.id == "https://o.example/7")
        #expect(setup.model.posts?.problems.isEmpty == true, "not found elsewhere is no failure")
        #expect(setup.model.tags.isEmpty)
        setup.detail.open(item)
        #expect(setup.detail.rootPostID == item.id)
    }

    @Test func aProfileLinkLeadsToThePerson() async throws {
        let setup = try setUp { _, path, _ in path.hasSuffix("searchActors") ? ok(#"{"actors":[{"did":"did:plc:z","handle":"zoe.example"}]}"#) : Self.empty(path) }
        await setup.search("https://bsky.app/profile/zoe.example")
        #expect(setup.queries("b.example", "/xrpc/app.bsky.actor.searchActors").first?["q"] == "zoe.example")
        #expect(setup.model.kind == .people)
        #expect(setup.model.linked == nil)
    }

    @Test func aFoundHashtagAsksEveryAccount() async throws {
        let setup = try setUp { host, path, _ in
            if path == "/api/v1/timelines/tag/sea" { return ok("[\(status(1, hour: host == "m.example" ? 1 : 1))]") }
            return path.hasSuffix("searchPosts") ? ok(#"{"posts":[\#(view("k", hour: 2))]}"#) : Self.empty(path)
        }
        setup.detail.openFoundTag("sea")
        guard case .foundTag(let model)? = setup.detail.page else { throw AccountError.invalidInput }
        await model.finishLoading()
        #expect(model.items.map(\.copies.count) == [1, 2])
        setup.detail.open(model.items[1], startsOver: false)
        #expect(setup.detail.pages.count == 2)
    }

    @Test func removedAccountsDisappear() async throws {
        let setup = try setUp { host, path, query in query["type"] == "statuses" ? ok(#"{"statuses":[\#(status(1)),\#(host == "m.example" ? status(2) : status(3))]}"#) : Self.empty(path) }
        await setup.search("sea")
        _ = try await setup.store.remove(setup.store.accounts[0])
        setup.detail.accountsChanged()
        #expect(setup.model.posts?.items.map(\.id).sorted() == ["https://m.example/1", "https://m.example/3"])
        #expect(setup.model.posts?.items.allSatisfy { $0.copies.map(\.accountID) == ["n"] } == true)
        setup.model.choose("n")
        _ = try await setup.store.remove(setup.store.accounts[0])
        setup.detail.accountsChanged()
        #expect(setup.model.accountID == nil)
        #expect(setup.model.searched == nil)
    }
}
