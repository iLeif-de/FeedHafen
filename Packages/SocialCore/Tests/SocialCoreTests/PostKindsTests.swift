import Foundation
@testable import SocialCore
import Synchronization
import Testing

/// Quoting, voting, deleting (D-013) and passing on (D-014).
@MainActor struct PostKindsTests {
    @MainActor struct Setup {
        let composer: Composer, reactions: Reactions, detail: Detail, stream: HomeStream, transport: FakeTransport, store: AccountStore
        func copies(_ id: String) -> [StreamItem.Copy] { stream.items(in: .home).first { $0.copies[0].post.id == id }?.copies ?? [] }
        func post(_ id: String) -> Post? { copies(id).first?.post }
        func sent(_ method: String, _ path: String) -> [URLRequest] { transport.requests.withLock { $0.filter { $0.httpMethod == method && $0.url!.path() == path } } }
        func body(_ request: URLRequest?) throws -> [String: Any] {
            let data = try #require(request?.httpBody)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        var record: [String: Any] {
            get throws { try #require(try body(sent("POST", "/xrpc/com.atproto.repo.createRecord").last)["record"] as? [String: Any]) }
        }
    }

    private nonisolated static func status(_ id: String, by: String = "ben", _ more: String = "") -> String {
        #"{"id":"\#(id)","uri":"https://m.example/\#(id)","url":"https://m.example/@\#(by)/\#(id)","created_at":"2026-01-01T00:00:\#(id)Z","account":{"id":"7","acct":"\#(by)","display_name":"\#(by.capitalized)"},"content":"<p>Text \#(id)</p>"\#(more.contains("visibility") ? "" : #","visibility":"public""#)\#(more)}"#
    }
    private nonisolated static func poll(voted: Bool = false, expired: Bool = false, multiple: Bool = false) -> String {
        #"{"id":"77","expires_at":"2099-01-01T00:00:00Z","expired":\#(expired),"multiple":\#(multiple),"votes_count":4,"voters_count":\#(multiple ? "2" : "4"),"voted":\#(voted),"own_votes":\#(voted ? "[1]" : "[]"),"options":[{"title":"A","votes_count":1},{"title":"B","votes_count":\#(multiple ? "2" : "3")}]}"#
    }
    private nonisolated static func atPost(_ key: String, by: String = "did:plc:x", _ more: String = "") -> String {
        #"{"uri":"at://\#(by)/app.bsky.feed.post/\#(key)","cid":"cid-\#(key)","author":{"did":"\#(by)","handle":"x.example","displayName":"Xenia"},"record":{"text":"Sky \#(key)"},"indexedAt":"2026-01-01T00:00:00Z"\#(more)}"#
    }

    private func setUp(mastodon: [String] = [], sky: [String] = [], services: [Service] = [.mastodon, .bluesky], _ handler: @escaping @Sendable (URLRequest) -> HTTPAnswer? = { _ in nil }) async throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let secrets = MemoryCredentials()
        let accounts = try services.map { service in
            let id = service.network == .atProto ? atID : service.name
            var account = Account(id: id, service: service, server: URL(string: service == .pixelfed ? "https://p.example" : service == .mastodon ? "https://m.example" : "https://sky.example")!, handle: service.network == .atProto ? "me.example" : service == .pixelfed ? "me@p.example" : "me@m.example", name: "Me")
            account.scopes = MastodonLogin.scopes(service)
            try secrets.save(Credentials(accessToken: "t"), for: id)
            return account
        }
        try JSONEncoder().encode(accounts).write(to: file)
        let transport = FakeTransport { request in
            if let answer = handler(request) { return answer }
            switch (request.httpMethod ?? "GET", request.url!.host()!, request.url!.path()) {
            case ("GET", "m.example", "/api/v1/timelines/home"): return ok("[\(mastodon.joined(separator: ","))]")
            case ("GET", _, "/api/v1/timelines/home"): return ok("[]")
            case ("GET", _, "/xrpc/app.bsky.actor.getPreferences"): return ok(#"{"preferences":[]}"#)
            case ("GET", _, "/xrpc/app.bsky.feed.getTimeline"): return ok("{\"feed\":[\(sky.map { "{\"post\":\($0)}" }.joined(separator: ","))]}")
            case ("POST", _, "/api/v1/statuses"): return ok(Self.status("50", by: "me"))
            case ("POST", _, "/xrpc/com.atproto.repo.createRecord"): return ok(#"{"uri":"at://new","cid":"c"}"#)
            case ("POST", _, "/xrpc/com.atproto.repo.deleteRecord"): return ok("{}")
            case ("POST", _, "/xrpc/com.atproto.repo.uploadBlob"): return ok(#"{"blob":{"$type":"blob","ref":{"$link":"bafy"},"mimeType":"image/jpeg","size":5}}"#)
            default: return HTTPAnswer(status: 404)
            }
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        await stream.start()
        let reactions = Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false)
        return Setup(composer: Composer(accounts: store, detail: detail, reactions: reactions), reactions: reactions, detail: detail, stream: stream, transport: transport, store: store)
    }

    // MARK: Quoting

    @Test(arguments: [("automatic", true), ("manual", true), ("denied", false), ("unknown", false)])
    func mastodonDecidesWhoMayQuote(answer: String, allowed: Bool) async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","quote_approval":{"current_user":"\#(answer)"}"#), Self.status("11")])
        #expect(setup.composer.canQuote(setup.copies("https://m.example/10")) == allowed)
        #expect(!setup.composer.canQuote(setup.copies("https://m.example/11")), "older servers do not offer it")
    }

    @Test func quotesOnMastodon() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","quote_approval":{"current_user":"automatic"},"visibility":"private""#)])
        setup.composer.quote(setup.copies("https://m.example/10"))
        let model = try #require(setup.composer.current)
        #expect(model.blocker == .empty, "without own words it would be a share")
        #expect(model.visibilities == [.followers], "not more public, no private mention")
        model.text = "Look"
        await model.send()
        let body = try setup.body(setup.sent("POST", "/api/v1/statuses").first)
        #expect(body["quoted_status_id"] as? String == "10")
        #expect(body["in_reply_to_id"] == nil)
    }

    @Test func quotesOnBlueskyAlsoWithPicture() async throws {
        let id = "at://did:plc:x/app.bsky.feed.post/a"
        let setup = try await setUp(sky: [Self.atPost("a"), Self.atPost("b", #","viewer":{"embeddingDisabled":true}"#)])
        #expect(!setup.composer.canQuote(setup.copies("at://did:plc:x/app.bsky.feed.post/b")))
        for withPicture in [false, true] {
            setup.composer.quote(setup.copies(id))
            let model = try #require(setup.composer.current)
            model.text = "Look"
            if withPicture { model.addPicture(picture(70, 70)) }
            await model.send()
            #expect(model.problem == nil)
            let embed = try #require(try setup.record["embed"] as? [String: Any])
            #expect(embed["$type"] as? String == (withPicture ? "app.bsky.embed.recordWithMedia" : "app.bsky.embed.record"))
            let quote = withPicture ? (embed["record"] as? [String: Any])?["record"] : embed["record"]
            #expect(quote as? [String: String] == ["uri": id, "cid": "cid-a"])
        }
    }

    @Test func showsQuotesWaitingForConsent() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","quote":{"state":"pending","quoted_status":null}"#)])
        #expect(setup.post("https://m.example/10")?.quote == .pending)
    }

    // MARK: Voting

    @Test func votesOnceAndShowsTheResult() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","poll":\#(Self.poll())"#)]) { $0.url!.path() == "/api/v1/polls/77/votes" ? ok(Self.poll(voted: true)) : nil }
        let id = "https://m.example/10", copy = try #require(setup.copies(id).first)
        #expect(copy.post.unsupported.isEmpty)
        await setup.reactions.vote([0, 1], on: copy)
        await setup.reactions.vote([5], on: copy)
        await setup.reactions.vote([], on: copy)
        #expect(setup.sent("POST", "/api/v1/polls/77/votes").isEmpty, "only one valid answer")
        await setup.reactions.vote([1], on: copy)
        #expect(try setup.body(setup.sent("POST", "/api/v1/polls/77/votes").first)["choices"] as? [Int] == [1])
        let poll = try #require(setup.post(id)?.poll)
        #expect(poll.hasVoted && poll.ownVotes == [1])
        #expect(poll.share(1) == 0.75)
        await setup.reactions.vote([0], on: try #require(setup.copies(id).first))
        #expect(setup.sent("POST", "/api/v1/polls/77/votes").count == 1)
    }

    @Test func refusedVoteChangesNothing() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","poll":\#(Self.poll())"#)]) { $0.url!.path().hasSuffix("votes") ? HTTPAnswer(status: 422) : nil }
        await setup.reactions.vote([1], on: try #require(setup.copies("https://m.example/10").first))
        #expect(setup.reactions.failure == .notAllowed)
        #expect(setup.post("https://m.example/10")?.poll?.hasVoted == false)
    }

    @Test func endedPollsAndSharesOfPeople() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","poll":\#(Self.poll(expired: true, multiple: true))"#), Self.status("11", #","poll":{"broken":1}"#)])
        let copy = try #require(setup.copies("https://m.example/10").first)
        #expect(!setup.reactions.canVote(on: copy))
        #expect(copy.post.poll?.share(1) == 1, "both people chose it")
        #expect(setup.post("https://m.example/11")?.unsupported == [.poll])
    }

    // MARK: Deleting

    @Test func deletesOnlyOwnPosts() async throws {
        let own = "https://m.example/11"
        let setup = try await setUp(mastodon: [Self.status("11", by: "me"), Self.status("10")]) { $0.httpMethod == "DELETE" ? ok("{}") : nil }
        #expect(!setup.reactions.canDelete(setup.copies("https://m.example/10")))
        await setup.reactions.delete(setup.copies("https://m.example/10"))
        await setup.reactions.delete(setup.copies(own))
        #expect(setup.transport.requests.withLock { $0.filter { $0.httpMethod == "DELETE" }.map { $0.url!.path() } } == ["/api/v1/statuses/11"])
        #expect(setup.post(own) == nil)
    }

    @Test(arguments: [(404, true), (403, false), (500, false)]) func staysUntilTheServiceDeletedIt(status: Int, gone: Bool) async throws {
        let setup = try await setUp(mastodon: [Self.status("11", by: "me")]) { $0.httpMethod == "DELETE" ? HTTPAnswer(status: status) : nil }
        await setup.reactions.delete(setup.copies("https://m.example/11"))
        #expect((setup.post("https://m.example/11") == nil) == gone)
        #expect((setup.reactions.failure == nil) == gone)
    }

    @Test func numbersOfOtherAccountsAreNotUsedForDeleting() async throws {
        // The own Pixelfed post arrives through Mastodon, where it has a different number.
        let post = #"{"id":"11","uri":"https://p.example/p/9","created_at":"2026-01-01T00:00:00Z","account":{"id":"7","acct":"me@p.example"},"content":"x","visibility":"public"}"#
        let setup = try await setUp(mastodon: [post], services: [.mastodon, .pixelfed]) { request in
            if request.url!.path() == "/api/v2/search" { return ok("{\"statuses\":[\(post.replacing("\"id\":\"11\"", with: "\"id\":\"9\"").replacing("me@p.example", with: "me"))]}") }
            return request.httpMethod == "DELETE" ? ok("{}") : nil
        }
        await setup.reactions.delete(setup.copies("https://p.example/p/9"))
        #expect(setup.transport.requests.withLock { $0.filter { $0.httpMethod == "DELETE" }.map { $0.url!.absoluteString } } == ["https://p.example/api/v1/statuses/9"])
    }

    @Test func deletesOnBluesky() async throws {
        let setup = try await setUp(sky: [Self.atPost("a", by: did)])
        await setup.reactions.delete(setup.copies("at://\(did)/app.bsky.feed.post/a"))
        #expect(setup.transport.body("/xrpc/com.atproto.repo.deleteRecord") == ["repo": did, "collection": "app.bsky.feed.post", "rkey": "a"])
        #expect(setup.stream.items(in: .home).isEmpty)
    }

    // MARK: Passing on

    private nonisolated static let media = #","media_attachments":[{"type":"image","url":"https://files.example/a.jpg","preview_url":"https://files.example/s.jpg","description":"A square"},{"type":"video","url":"https://files.example/v.mp4"}]"#
    private nonisolated static func files(_ request: URLRequest) -> HTTPAnswer? {
        guard request.url!.host() == "files.example" else { return nil }
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        return HTTPAnswer(status: 200, body: picture(70, 70))
    }

    @Test func postsOfOthersBecomeACard() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", Self.media)], Self.files)
        let post = try #require(setup.post("https://m.example/10")), target = try #require(setup.composer.forwardChoices(post).last)
        #expect(target.service == .bluesky)
        setup.composer.forward(post, to: target)
        let model = try #require(setup.composer.current)
        #expect(model.text.isEmpty && model.pictures.isEmpty)
        #expect(!model.hasContent)
        #expect(model.blocker == nil, "the card is enough")
        await model.send()
        let card = try #require((try setup.record["embed"] as? [String: Any])?["external"] as? [String: Any])
        #expect(card["uri"] as? String == "https://m.example/@ben/10")
        #expect(card["title"] as? String == "Ben (@ben@m.example)")
        #expect(card["description"] as? String == "Text 10")
        #expect(card["thumb"] != nil)
    }

    @Test func warningsAreNotUncovered() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", #","spoiler_text":"Spoiler","sensitive":true\#(Self.media)"#)], Self.files)
        let post = try #require(setup.post("https://m.example/10"))
        setup.composer.forward(post, to: try #require(setup.composer.forwardChoices(post).last))
        let model = try #require(setup.composer.current)
        await model.preparation?.value
        #expect(model.preview?.card.summary == "Spoiler")
        #expect(model.preview?.image == nil)
    }

    @Test func toMastodonTheLinkIsInTheText() async throws {
        let setup = try await setUp(sky: [Self.atPost("a")], services: [.mastodon, .pixelfed, .bluesky])
        let post = try #require(setup.stream.items(in: .home).first?.copies[0].post), choices = setup.composer.forwardChoices(post)
        #expect(choices.map(\.service) == [.mastodon, .bluesky], "Pixelfed needs a picture")
        setup.composer.forward(post, to: choices[0])
        #expect(setup.composer.current?.text == "\n\nhttps://bsky.app/profile/did:plc:x/post/a")
        #expect(setup.composer.current?.hasContent == false)
    }

    @Test func ownPostsGoCompletely() async throws {
        let content = #"{"id":"10","uri":"https://m.example/10","url":"https://m.example/@me/10","created_at":"2026-01-01T00:00:00Z","account":{"id":"7","acct":"me"},"content":"<p>See <a href=\"https://example.org/a/long/way\">example.org/a…</a> <a href=\"https://m.example/tags/x\">#x</a></p>","visibility":"public"\#(Self.media)}"#
        let setup = try await setUp(mastodon: [content], Self.files)
        let post = try #require(setup.post("https://m.example/10"))
        setup.composer.forward(post, to: try #require(setup.composer.forwardChoices(post).first))
        let model = try #require(setup.composer.current)
        #expect(model.blocker == .preparing)
        await model.preparation?.value
        #expect(model.text == "See https://example.org/a/long/way #x")
        #expect(model.pictures.map(\.altText) == ["A square"])
        #expect(model.losesContent, "the video stays behind")
        #expect(!model.hasContent, "nothing changed yet")
        await model.send()
        #expect((try setup.record["embed"] as? [String: Any])?["$type"] as? String == "app.bsky.embed.images")
    }

    @Test func ownPostsGoToAccountsOfTheSameNetwork() async throws {
        let content = #"{"id":"10","uri":"https://m.example/10","url":"https://m.example/@me/10","created_at":"2026-01-01T00:00:00Z","account":{"id":"7","acct":"me"},"content":"<p><a href=\"https://m.example/@ben\">@ben</a> hi</p>","mentions":[{"acct":"ben"},{"acct":"zoe@far.example"}],"spoiler_text":"Careful","visibility":"public"\#(Self.media)}"#
        let setup = try await setUp(mastodon: [content], services: [.mastodon, .pixelfed, .bluesky], Self.files)
        let post = try #require(setup.post("https://m.example/10")), choices = setup.composer.forwardChoices(post)
        #expect(choices.map(\.service) == [.pixelfed, .bluesky], "not to the account that wrote it")
        setup.composer.forward(post, to: choices[0])
        let model = try #require(setup.composer.current)
        await model.preparation?.value
        #expect(model.choices.map(\.service) == [.pixelfed], "the draft fits one network")
        #expect(model.text == "@ben@m.example hi", "the same person on another server")
        #expect(model.warning == "Careful" && model.hasWarning)
        #expect(!model.losesWarning)
        #expect(model.pictures.count == 1)
        #expect(model.blocker == nil)
    }

    @Test func postsOfOthersGoToAllAccounts() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", Self.media)], services: [.mastodon, .pixelfed, .bluesky], Self.files)
        let post = try #require(setup.post("https://m.example/10")), choices = setup.composer.forwardChoices(post)
        #expect(choices.map(\.service) == [.mastodon, .bluesky])
        setup.composer.forward(post, to: choices[0])
        #expect(setup.composer.current?.text == "\n\nhttps://m.example/@ben/10")
        #expect(setup.composer.current?.pictures.isEmpty == true, "pictures of others are not copied")
    }

    @Test func nothingPrivateIsPassedOn() async throws {
        let setup = try await setUp(mastodon: [Self.status("10", by: "me", #","visibility":"private""#)])
        #expect(setup.composer.forwardChoices(try #require(setup.post("https://m.example/10"))).isEmpty)
    }

    @Test func accountFromTheMenuGoesBeforeTheOneInTheSidebar() async throws {
        let setup = try await setUp(), accounts = setup.composer.accounts.accounts
        setup.composer.preferredAccountID = accounts[0].id
        setup.composer.startNew(as: accounts[1].id)
        #expect(setup.composer.current?.accountID == accounts[1].id)
    }
}
