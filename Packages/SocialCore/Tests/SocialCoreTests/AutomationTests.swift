import Foundation
@testable import SocialCore
import Testing

private func status(_ id: Int, host: String = "a.example", on day: Int, _ extra: String = "") -> String {
    #"{"id":"\#(id)","uri":"https://\#(host)/\#(id)","url":"https://\#(host)/@ann/\#(id)","created_at":"2026-01-\#(day < 10 ? "0" : "")\#(day)T00:00:00Z","account":{"id":"1","acct":"ann"},"content":"x","visibility":"public","favourites_count":1\#(extra)}"#
}
private let atURI = "at://did:plc:x/app.bsky.feed.post/k"
private func view(liked: Bool = false) -> String {
    #"{"uri":"\#(atURI)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-05T00:00:00Z","likeCount":1\#(liked ? #","viewer":{"like":"at://me/like/1"}"# : "")}"#
}

@MainActor struct AutomationTests {
    @MainActor struct Setup {
        let automation: Automation, stream: HomeStream, composer: Composer, detail: Detail, transport: FakeTransport, store: AccountStore
        func sent(_ path: String) -> [URLRequest] { transport.requests.withLock { $0.filter { $0.httpMethod == "POST" && $0.url!.path() == path } } }
    }

    private func setUp(_ list: [(String, Service, String)] = [("a", .mastodon, "a.example"), ("b", .mastodon, "b.example")], _ handler: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let secrets = MemoryCredentials()
        let accounts = list.map { id, service, host in
            var account = Account(id: id, service: service, server: URL(string: "https://\(host)")!, handle: "me@\(host)", name: "Me")
            account.scopes = MastodonLogin.scopes(service)
            return account
        }
        try JSONEncoder().encode(accounts).write(to: file)
        for account in accounts { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport(handler)
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        let composer = Composer(accounts: store, detail: detail, reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false))
        composer.pollDelay = .milliseconds(1)
        return Setup(automation: Automation(accounts: store, stream: stream, detail: detail, composer: composer), stream: stream, composer: composer, detail: detail, transport: transport, store: store)
    }

    // MARK: Reading

    @Test func mixesAccountsNewestFirstAndLeavesTheAppAlone() async throws {
        let setup = try setUp { request in
            request.url!.host() == "a.example" ? ok("[\(status(9, on: 9)),\(status(5, on: 5))]") : ok("[\(status(7, host: "b.example", on: 7)),\(status(5, on: 5))]")
        }
        let all = try await setup.automation.posts(count: 10)
        #expect(all.map(\.post.id) == ["https://a.example/9", "https://b.example/7", "https://a.example/5"], "the shared one only once")
        #expect(try await setup.automation.posts(count: 2).count == 2)
        #expect(try await setup.automation.posts(of: "b", count: 10).map(\.account.id) == ["b", "b"])
        #expect(setup.stream.items(in: .home).isEmpty)
        #expect(setup.stream.newCount(in: .home) == 0)
    }

    @Test func loadsAsManyPagesAsNeeded() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { request in
            let start = request.url!.query()!.contains("max_id=") ? 20 : 28
            return HTTPAnswer(status: 200, headers: ["link": "<https://a.example/x?max_id=\(start - 7)>; rel=\"next\""], body: Data("[\((0..<8).map { status(start - $0, on: start - $0) }.joined(separator: ","))]".utf8))
        }
        #expect(try await setup.automation.posts(count: 12).count == 12)
        #expect(setup.transport.paths.count == 2)
    }

    @Test func oneSilentAccountDoesNotSpoilTheRest() async throws {
        let setup = try setUp { request in
            if request.url!.host() == "a.example" { throw AccountError.noConnection }
            return ok("[\(status(7, host: "b.example", on: 7))]")
        }
        #expect(try await setup.automation.posts(count: 5).count == 1)
        await #expect(throws: AccountError.noConnection) { try await setup.automation.posts(of: "a", count: 5) }
        let silent = try setUp { _ in throw AccountError.rateLimited }
        await #expect(throws: AccountError.rateLimited) { try await silent.automation.posts(count: 5) }
        let empty = try setUp([]) { _ in ok("[]") }
        await #expect(throws: AutomationError.noAccount) { try await empty.automation.posts(count: 5) }
    }

    @Test func noticesDoNotCountAsSeen() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in
            ok(#"[{"id":"1","type":"favourite","created_at":"2026-01-02T00:00:00Z","account":{"id":"1","acct":"ann"},"status":\#(status(5, on: 1))}]"#)
        }
        let list = try await setup.automation.notices(count: 5)
        #expect(list.map(\.notice.kind) == [.like])
        #expect(setup.detail.notices.items.isEmpty)
        #expect(try await setup.automation.post("a|https://a.example/5").post.id == "https://a.example/5", "its post can be used right away")
        #expect(setup.transport.paths.count == 1)
    }

    // MARK: Finding

    @Test func findsPostsByLink() async throws {
        let setup = try setUp { request in
            request.url!.host() == "a.example" ? ok(#"{"statuses":[]}"#) : ok("{\"statuses\":[\(status(5, on: 5))]}")
        }
        let found = try await setup.automation.post(at: URL(string: "https://a.example/@ann/5")!)
        #expect(found.id == "b|https://a.example/5", "the first account that knows it")
        await #expect(throws: AccountError.postNotFoundThere) { try await setup.automation.post(at: URL(string: "https://bsky.app/profile/x.example/post/k")!) }
    }

    @Test func aTextSearchIsNoFind() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in ok("{\"statuses\":[\(status(5, on: 5)),\(status(6, on: 6))]}") }
        await #expect(throws: AccountError.postNotFoundThere) { try await setup.automation.post(at: URL(string: "https://other.example/1")!) }
    }

    @Test func findsBlueskyPostsByLink() async throws {
        let setup = try setUp([(atID, .bluesky, "s.example")]) { request in
            request.url!.path().hasSuffix("resolveHandle") ? ok(#"{"did":"did:plc:x"}"#) : ok("{\"posts\":[\(view())]}")
        }
        #expect(try await setup.automation.post(at: URL(string: "https://bsky.app/profile/x.example/post/k")!).post.id == atURI)
        await #expect(throws: AccountError.postNotFoundThere) { try await setup.automation.post(at: URL(string: "https://bsky.app/profile/x.example")!) }
    }

    // MARK: Reacting

    @Test func likesAreShownInTheApp() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { request in
            request.httpMethod == "POST" ? ok("{}") : ok("[\(status(5, on: 5))]")
        }
        await setup.stream.start()
        let post = try await setup.automation.posts(count: 1)[0]
        let liked = try await setup.automation.set(.like, true, on: post.id)
        #expect(setup.transport.paths.last == "/api/v1/statuses/5/favourite")
        #expect(liked.post.viewer.isLiked && liked.post.counts.likes == 2)
        #expect(setup.stream.items(in: .home)[0].entry.post.viewer.isLiked)
    }

    @Test func aSecondLikeAtBlueskyWritesNothing() async throws {
        let setup = try setUp([(atID, .bluesky, "s.example")]) { request in
            request.httpMethod == "POST" ? ok(#"{"uri":"at://me/like/1","cid":"c"}"#) : ok("{\"posts\":[\(view(liked: true))]}")
        }
        _ = try await setup.automation.set(.like, true, on: "\(atID)|\(atURI)")
        #expect(setup.sent("/xrpc/com.atproto.repo.createRecord").isEmpty)
    }

    @Test func privatePostsAreNotShared() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in ok("[\(status(5, on: 5).replacing(#""public""#, with: #""private""#))]") }
        let post = try await setup.automation.posts(count: 1)[0]
        await #expect(throws: AccountError.notAllowed) { try await setup.automation.set(.repost, true, on: post.id) }
        #expect(setup.sent("/api/v1/statuses/5/reblog").isEmpty)
    }

    // MARK: Writing

    private func writer(_ service: Service = .mastodon, _ answer: HTTPAnswer? = nil) throws -> Setup {
        try setUp([(service.network == .atProto ? atID : "a", service, "a.example")]) { request in
            switch request.url!.path() {
            case "/api/v1/instance": ok(#"{"configuration":{"statuses":{"max_characters":20}}}"#)
            case "/api/v1/preferences" where service == .mastodon: ok(#"{"posting:default:visibility":"public","posting:default:quote_policy":"public"}"#)
            case "/xrpc/app.bsky.actor.getPreferences": ok(#"{"preferences":[]}"#)
            case "/api/v1/statuses": answer ?? ok(status(10, on: 10))
            case "/api/v1/media", "/api/v2/media": ok(#"{"id":"900"}"#)
            default: HTTPAnswer(status: 404)
            }
        }
    }

    @Test func publishesWithoutTouchingTheWindow() async throws {
        let setup = try writer()
        let model = try await setup.automation.prepare("Hello", warning: "Food", pictures: [.init(data: picture(20, 10), description: "Boat")], as: "a")
        #expect(setup.sent("/api/v1/statuses").isEmpty, "preparing sends nothing")
        let sent = try await setup.automation.send(model)
        #expect(sent?.post.id == "https://a.example/10")
        let body = try #require(try JSONSerialization.jsonObject(with: setup.sent("/api/v1/statuses")[0].httpBody!) as? [String: Any])
        #expect(body["status"] as? String == "Hello")
        #expect(body["spoiler_text"] as? String == "Food")
        #expect(setup.composer.current == nil)
        #expect(setup.detail.page == nil)
    }

    @Test func rulesAreCheckedBeforeSending() async throws {
        let setup = try writer()
        await #expect(throws: AutomationError.blocked(.tooLong(by: 5))) { try await setup.automation.prepare(String(repeating: "x", count: 25), as: "a") }
        await #expect(throws: AutomationError.blocked(.empty)) { try await setup.automation.prepare(" ", as: "a") }
        await #expect(throws: AutomationError.unreadablePicture(nil)) { try await setup.automation.prepare("x", pictures: [.init(data: Data("no".utf8), description: "")], as: "a") }
        await #expect(throws: AutomationError.warningNotOffered) { try await writer(.bluesky).automation.prepare("x", warning: "Food", as: atID) }
        #expect(setup.sent("/api/v1/statuses").isEmpty)
    }

    // MARK: Choices that differ from the account (A24, A33)

    @Test func choicesGoAlong() async throws {
        let setup = try writer()
        let model = try await setup.automation.prepare("Hello", pictures: [.init(data: picture(20, 10), description: "Boat")],
                                                       choices: .init(language: "fr", hidesPictures: true, visibility: .unlisted, quotes: .followers), as: "a")
        _ = try await setup.automation.send(model)
        let body = try #require(try JSONSerialization.jsonObject(with: setup.sent("/api/v1/statuses")[0].httpBody!) as? [String: Any])
        #expect(body["language"] as? String == "fr")
        #expect(body["sensitive"] as? Bool == true)
        #expect(body["visibility"] as? String == "unlisted")
        #expect(body["quote_approval_policy"] as? String == "followers")
        #expect(try await setup.automation.prepare("x", choices: .init(visibility: .followers, quotes: .nobody), as: "a").quoteRules.isEmpty, "true without saying so")
    }

    @Test(arguments: [
        (Service.pixelfed, Automation.Choices(language: "fr"), Automation.Choice.language), (.bluesky, .init(hidesPictures: false), .hiding),
        (.bluesky, .init(visibility: .everyone), .visibility), (.pixelfed, .init(visibility: .mentioned), .visibility),
        (.mastodon, .init(replies: .nobody), .replies), (.bluesky, .init(quotes: .followers), .quotes), (.pixelfed, .init(quotes: .everyone), .quotes),
    ]) func whatTheServiceDoesNotKnowStopsThePost(service: Service, choices: Automation.Choices, missing: Automation.Choice) async throws {
        let setup = try writer(service), account = setup.store.accounts[0], image = Automation.Picture(data: picture(20, 10), description: "")
        await #expect(throws: AutomationError.notOffered(missing, account)) { try await setup.automation.prepare("x", pictures: [image], choices: choices, as: account.id) }
        await #expect(throws: AutomationError.notOffered(missing, account)) { try await setup.automation.openDraft("x", choices: choices) }
        #expect(setup.composer.current == nil, "no draft that only looks complete")
    }

    @Test func namesTheFileItCannotRead() async throws {
        let setup = try writer(), file = Automation.Picture(data: Data("<svg/>".utf8), description: "", name: "map.svg")
        await #expect(throws: AutomationError.unreadablePicture("map.svg")) { try await setup.automation.prepare("x", pictures: [file], as: "a") }
    }

    @Test func draftsTakeChoices() async throws {
        let setup = try writer(.bluesky)
        try await setup.automation.openDraft("x", choices: .init(language: "fr", replies: .only([.followers])))
        #expect(setup.composer.current?.language == "fr")
        #expect(setup.composer.current?.replies == .only([.followers]))
    }

    @Test func unclearSendingIsReportedAndNotRepeated() async throws {
        let setup = try writer(.mastodon, HTTPAnswer(status: 500))
        let model = try await setup.automation.prepare("Hello", as: "a")
        await #expect(throws: AutomationError.failed(.unclear)) { try await setup.automation.send(model) }
        #expect(setup.sent("/api/v1/statuses").count == 1)
    }

    @Test func draftsOpenInTheAppAndNeverReplaceAnother() async throws {
        let setup = try writer()
        try await setup.automation.openDraft("Hello", pictures: [.init(data: picture(20, 10), description: "Boat")])
        #expect(setup.composer.current?.text == "Hello")
        #expect(setup.composer.current?.pictures.first?.altText == "Boat")
        await #expect(throws: AutomationError.alreadyWriting) { try await setup.automation.openDraft("Other") }
        #expect(setup.composer.current?.text == "Hello")
    }

    // MARK: Searching (D-043)

    private func search(_ request: URLRequest) -> [String: String] {
        Dictionary(uniqueKeysWithValues: URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
    }

    @Test func searchesPostsThroughAllAccounts() async throws {
        let setup = try setUp { request in
            request.url!.host() == "a.example" ? ok("{\"statuses\":[\(status(5, on: 5)),\(status(9, on: 9))]}") : ok("{\"statuses\":[\(status(7, host: "b.example", on: 7)),\(status(5, on: 5))]}")
        }
        #expect(try await setup.automation.posts(matching: " sea ", count: 10).map(\.post.id) == ["https://a.example/9", "https://b.example/7", "https://a.example/5"])
        #expect(setup.transport.requests.withLock { $0 }.allSatisfy { search($0)["q"] == "sea" && search($0)["type"] == "statuses" })
        await #expect(throws: AutomationError.nothingToSearch) { try await setup.automation.posts(matching: " ", count: 10) }
        #expect(setup.transport.paths.count == 2)
    }

    @Test func getsPostsWithAHashtag() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in ok("[\(status(5, on: 5))]") }
        #expect(try await setup.automation.posts(tagged: "#sea", count: 5).count == 1)
        #expect(setup.transport.paths == ["/api/v1/timelines/tag/sea"])
        await #expect(throws: AutomationError.nothingToSearch) { try await setup.automation.posts(tagged: "two words", count: 5) }
        await #expect(throws: AutomationError.nothingToSearch) { try await setup.automation.posts(tagged: "#", count: 5) }
    }

    @Test func findsHashtagsAndTheWordItself() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in ok(#"{"hashtags":[{"name":"seaside"},{"name":"Sea"}]}"#) }
        #expect(try await setup.automation.hashtags(matching: "sea", count: 5) == ["sea", "seaside"])
        #expect(try await setup.automation.hashtags(matching: "sea", count: 1) == ["sea"])
    }

    @Test func theExactHandleComesFirst() async throws {
        let setup = try setUp([("a", .mastodon, "a.example")]) { _ in ok(#"{"accounts":[{"id":"1","acct":"annabel"},{"id":"2","acct":"ann"}]}"#) }
        #expect(try await setup.automation.people(matching: "@Ann@a.example", count: 5).map(\.person.handle) == ["ann@a.example", "annabel@a.example"])
        #expect(try await setup.automation.candidates(for: "@Ann@a.example").map(\.person.handle) == ["ann@a.example"], "no question who is meant")
        #expect(try await setup.automation.candidates(for: "ann").count == 2)
    }

    // MARK: People (D-043)

    /// Somebody at `a.example`; following changes with every call.
    private func friend(following: Bool = false, requested: Bool = false, notifying: String = "false") throws -> Setup {
        @Sendable func relation(_ following: Bool, _ notifying: String) -> String { #"{"id":"7","following":\#(following),"requested":\#(requested),"followed_by":false\#(notifying.isEmpty ? "" : #","notifying":\#(notifying)"#)}"# }
        return try setUp([("a", .mastodon, "a.example")]) { request in
            switch request.url!.path() {
            case "/api/v2/search": ok(#"{"accounts":[{"id":"7","acct":"ben"}]}"#)
            case "/api/v1/accounts/lookup": ok(#"{"id":"7","acct":"ben","display_name":"Ben"}"#)
            case "/api/v1/accounts/relationships": ok("[\(relation(following, notifying))]")
            case "/api/v1/accounts/7/follow": ok(relation(true, String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("true") ? "true" : "false"))
            case "/api/v1/accounts/7/unfollow": ok(relation(false, "false"))
            case "/api/v1/accounts/7/statuses": ok("[\(status(5, on: 5)),\(status(6, on: 6))]")
            default: HTTPAnswer(status: 404)
            }
        }
    }

    @Test func followsOnlyOnce() async throws {
        let setup = try friend(), ben = try await setup.automation.people(matching: "ben", count: 1)[0]
        setup.detail.openProfile(ben.person, through: ["a"], startsOver: true)
        guard case .profile(let page)? = setup.detail.page else { throw AccountError.accountNotFound }
        await page.finishLoading()
        try await setup.automation.setFollow(false, ben.id)
        #expect(setup.sent("/api/v1/accounts/7/unfollow").isEmpty)
        try await setup.automation.setFollow(true, ben.id)
        #expect(setup.sent("/api/v1/accounts/7/follow").count == 1)
        #expect(page.profile?.relation?.isFollowing == true, "an open profile shows it")
        let asked = try friend(requested: true)
        try await asked.automation.setFollow(true, ben.id)
        #expect(asked.sent("/api/v1/accounts/7/follow").isEmpty, "waiting for approval")
        try await asked.automation.setFollow(false, ben.id)
        #expect(asked.sent("/api/v1/accounts/7/unfollow").count == 1, "takes the request back")
    }

    @Test func theBellFollowsNobody() async throws {
        let stranger = try friend(), ben = try await stranger.automation.people(matching: "ben", count: 1)[0]
        await #expect(throws: AutomationError.noBell(.notFollowing, ben.account)) { try await stranger.automation.setNotify(true, ben.id) }
        try await stranger.automation.setNotify(false, ben.id)
        #expect(stranger.sent("/api/v1/accounts/7/follow").isEmpty)
        let pixelfed = try friend(following: true, notifying: "")
        await #expect(throws: AutomationError.noBell(.unsupported, ben.account)) { try await pixelfed.automation.setNotify(true, ben.id) }
        let known = try friend(following: true)
        try await known.automation.setNotify(false, ben.id)
        #expect(known.sent("/api/v1/accounts/7/follow").isEmpty)
        try await known.automation.setNotify(true, ben.id)
        #expect(known.sent("/api/v1/accounts/7/follow").map { String(decoding: $0.httpBody!, as: UTF8.self) } == [#"{"notify":true}"#])
        let on = try friend(following: true, notifying: "true")
        try await on.automation.setNotify(true, ben.id)
        #expect(on.sent("/api/v1/accounts/7/follow").isEmpty)
    }

    @Test func aPersonIsFoundAgainAfterRestart() async throws {
        let ben = try await friend().automation.people(matching: "ben", count: 1)[0], setup = try friend()
        #expect(try await setup.automation.person(ben.id).person.name == "Ben")
        #expect(try await setup.automation.posts(by: ben.id, count: 1).map(\.post.id) == ["https://a.example/6"])
        await #expect(throws: AccountError.accountNotFound) { try await setup.automation.person("nonsense") }
        await #expect(throws: AutomationError.noAccount) { try await setup.automation.person("gone|x|y") }
    }

    // MARK: Replying (D-043)

    @Test func repliesThroughTheAccountThatReceivedThePost() async throws {
        let setup = try setUp { request in
            switch request.url!.path() {
            case "/api/v1/instance": ok(#"{"configuration":{"statuses":{"max_characters":30}}}"#)
            case "/api/v1/statuses": ok(status(10, host: "b.example", on: 10))
            case "/api/v1/timelines/home": request.url!.host() == "b.example" ? ok("[\(status(5, host: "b.example", on: 5, #","spoiler_text":"Food""#))]") : ok("[]")
            default: HTTPAnswer(status: 404)
            }
        }
        let post = try await setup.automation.posts(count: 1)[0]
        await #expect(throws: AutomationError.blocked(.empty)) { try await setup.automation.prepareReply(" ", to: post.id) }
        await #expect(throws: AutomationError.blocked(.tooLong(by: 11))) { try await setup.automation.prepareReply(String(repeating: "x", count: 32), to: post.id) }
        let model = try await setup.automation.prepareReply("Nice", to: post.id)
        #expect(setup.sent("/api/v1/statuses").isEmpty)
        #expect(try await setup.automation.send(model)?.post.id == "https://b.example/10")
        let request = try #require(setup.sent("/api/v1/statuses").first)
        #expect(request.url!.host() == "b.example")
        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        #expect(body["status"] as? String == "@ann Nice")
        #expect(body["in_reply_to_id"] as? String == "5")
        #expect(body["spoiler_text"] as? String == "Food")
        #expect(setup.composer.current == nil && setup.detail.page == nil)
    }

    // MARK: Markdown

    @Test func markdownKeepsLinksAndTamesTheText() {
        var post = Post(id: "1", reference: .remote, author: Author(id: "a", name: "Ann *A*", handle: "ann@m.example"), createdAt: Date(timeIntervalSince1970: 0),
                        text: HTMLText.parse(#"<p># no heading [x] <a href="https://m.example/tags/sea">#sea</a> <a href="https://w.example/a_(b)">w.example/a…</a></p>"#), visibility: .everyone)
        post.media = [Media(kind: .image, url: URL(string: "https://m.example/1.jpg"), altText: "A\nboat")]
        post.webURL = URL(string: "https://m.example/@ann/1")
        #expect(post.markdown == """
            **Ann \\*A\\*** (@ann@m.example) · 1970-01-01T00:00:00Z

            \\# no heading \\[x\\] [\\#sea](https://m.example/tags/sea) <https://w.example/a_%28b%29>

            ![A boat](https://m.example/1.jpg)

            <https://m.example/@ann/1>
            """)
    }
}
