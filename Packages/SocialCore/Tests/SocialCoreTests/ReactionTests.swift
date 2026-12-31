import Foundation
@testable import SocialCore
import Testing

private let mastodonPost = #"{"id":"3","uri":"https://m.example/3","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"VIS","favourites_count":5,"reblogs_count":2}"#
private let postURI = "at://did:plc:x/app.bsky.feed.post/p"
private let likeURI = "at://\(did)/app.bsky.feed.like/k1"

@MainActor struct ReactionTests {
    @MainActor struct Setup { let reactions: Reactions, stream: HomeStream, detail: Detail, transport: FakeTransport, store: AccountStore
        var copy: StreamItem.Copy { stream.items(in: .home)[0].copies[0] }
        var post: Post { copy.post }
    }

    private func setUp(_ service: Service, visibility: String = "public", viewer: String = "{}", _ write: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) async throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = service.network == .atProto ? atID : "m"
        try JSONEncoder().encode([Account(id: id, service: service, server: URL(string: "https://m.example")!, handle: "me", name: "Me")]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: id)
        let transport = FakeTransport { request in
            switch request.url!.path() {
            case "/api/v1/timelines/home": ok("[\(mastodonPost.replacingOccurrences(of: "VIS", with: visibility))]")
            case "/xrpc/app.bsky.feed.getTimeline": ok(#"{"feed":[{"post":{"uri":"\#(postURI)","cid":"cid1","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T00:00:00Z","likeCount":5,"repostCount":2,"viewer":\#(viewer)}}]}"#)
            default: try await write(request)
            }
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil)
        await stream.start()
        let detail = Detail(accounts: store, stream: stream)
        return Setup(reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false), stream: stream, detail: detail, transport: transport, store: store)
    }

    @Test(arguments: [Service.mastodon, .pixelfed]) func mastodonOnAndOff(service: Service) async throws {
        let setup = try await setUp(service) { _ in ok("{}") }
        for (reaction, on, off) in [(Reaction.like, "favourite", "unfavourite"), (.repost, "reblog", "unreblog")] {
            await setup.reactions.toggle(reaction, on: setup.copy)
            #expect(setup.post.has(reaction))
            #expect(setup.transport.paths.last == "/api/v1/statuses/3/\(on)")
            await setup.reactions.toggle(reaction, on: setup.copy)
            #expect(!setup.post.has(reaction))
            #expect(setup.transport.paths.last == "/api/v1/statuses/3/\(off)")
        }
        #expect(setup.post.counts == Counts(reposts: 2, likes: 5))
        #expect(setup.transport.requests.withLock { $0.last?.httpMethod } == "POST")
    }

    @Test func atProtoCreatesAndDeletesItsRecord() async throws {
        let setup = try await setUp(.eurosky) { request in
            request.url!.path().hasSuffix("createRecord") ? ok(#"{"uri":"\#(likeURI)","cid":"c"}"#) : ok("{}")
        }
        await setup.reactions.toggle(.like, on: setup.copy)
        #expect(setup.post.viewer.likeURI == likeURI)
        #expect(setup.post.counts.likes == 6)
        let body = try #require(setup.transport.requests.withLock { $0.last?.httpBody })
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any]), record = try #require(json["record"] as? [String: Any])
        #expect(json["repo"] as? String == did)
        #expect(json["collection"] as? String == "app.bsky.feed.like")
        #expect(record["$type"] as? String == "app.bsky.feed.like")
        #expect(record["subject"] as? [String: String] == ["uri": postURI, "cid": "cid1"])

        await setup.reactions.toggle(.like, on: setup.copy)
        #expect(setup.transport.body("/xrpc/com.atproto.repo.deleteRecord") == ["repo": did, "collection": "app.bsky.feed.like", "rkey": "k1"])
        #expect(setup.post.viewer == ViewerState())
        #expect(setup.post.counts.likes == 5)
    }

    @Test func failedRemovalKeepsTheRecordAddress() async throws {
        let setup = try await setUp(.bluesky, viewer: #"{"like":"\#(likeURI)"}"#) { _ in HTTPAnswer(status: 500) }
        await setup.reactions.toggle(.like, on: setup.copy)
        #expect(setup.post.viewer.isLiked)
        #expect(setup.post.viewer.likeURI == likeURI, "needed for the next try")
        #expect(setup.post.counts.likes == 5)
        #expect(setup.reactions.failure == .serverProblem(status: 500))
    }

    @Test func foreignRecordsAreNeverDeleted() async throws {
        let setup = try await setUp(.bluesky, viewer: #"{"like":"at://did:plc:other/app.bsky.feed.like/k"}"#) { _ in ok("{}") }
        let before = setup.transport.paths.count
        await setup.reactions.toggle(.like, on: setup.copy)
        #expect(setup.transport.paths.count == before)
        #expect(setup.reactions.failure == .notAllowed)
    }

    @Test func showsAtOnceAndGoesBackOnRefusal() async throws {
        let gate = Gate()
        let setup = try await setUp(.mastodon) { _ in await gate.wait(); return HTTPAnswer(status: 403) }
        let copy = setup.copy
        let running = Task { await setup.reactions.toggle(.repost, on: copy) }
        for _ in 0..<200 where !setup.post.viewer.isReposted { try await Task.sleep(for: .milliseconds(2)) }
        #expect(setup.post.viewer.isReposted)
        #expect(setup.post.counts.reposts == 3)
        await gate.open()
        await running.value
        #expect(!setup.post.viewer.isReposted)
        #expect(setup.post.counts.reposts == 2)
        #expect(setup.reactions.failure == .notAllowed)
    }

    @Test func doubleClickSendsOnce() async throws {
        let setup = try await setUp(.mastodon) { _ in try await Task.sleep(for: .milliseconds(30)); return ok("{}") }
        let copy = setup.copy, before = setup.transport.paths.count
        async let first: Void = setup.reactions.toggle(.like, on: copy)
        async let second: Void = setup.reactions.toggle(.like, on: copy)
        _ = await (first, second)
        #expect(setup.transport.paths.count == before + 1)
        #expect(setup.post.counts.likes == 6)
    }

    @Test(arguments: [("public", true), ("unlisted", true), ("private", false), ("direct", false)])
    func nonPublicPostsAreNotSpread(visibility: String, allowed: Bool) async throws {
        let setup = try await setUp(.mastodon, visibility: visibility) { _ in ok("{}") }
        #expect(setup.reactions.canReact(.repost, to: setup.copy) == allowed)
        #expect(setup.reactions.canReact(.like, to: setup.copy))
    }

    @Test func conversationAndStreamAgree() async throws {
        let setup = try await setUp(.mastodon) { $0.url!.path().hasSuffix("context") ? ok(#"{"ancestors":[],"descendants":[]}"#) : ok("{}") }
        setup.detail.open(setup.stream.items(in: .home)[0])
        guard case .conversation(let model)? = setup.detail.page else { Issue.record("page missing"); return }
        await model.finishLoading()
        await setup.reactions.toggle(.like, on: model.target.copies[0])
        #expect(setup.post.viewer.isLiked)
        #expect(model.target.copies[0].post.viewer.isLiked)
        guard case .post(let shown) = model.conversation.rows[0].content else { Issue.record("post missing"); return }
        #expect(shown.viewer.isLiked)
        #expect(shown.counts.likes == 6)
    }

    @Test func deletedPostLeavesTheStream() async throws {
        let setup = try await setUp(.mastodon) { _ in HTTPAnswer(status: 404) }
        await setup.reactions.toggle(.like, on: setup.copy)
        #expect(setup.reactions.failure == .postDeleted)
        #expect(setup.stream.items(in: .home).isEmpty)
    }
}

/// Reacting with an account the post did not arrive through.
@MainActor struct OtherAccountTests {
    private nonisolated static let uri = "https://m.example/3"
    private nonisolated static func found(_ uri: String = uri, liked: Bool = false) -> String {
        #"{"accounts":[],"statuses":[{"id":"77","uri":"\#(uri)","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"public","favourites_count":5,"favourited":\#(liked)}]}"#
    }

    private func setUp(visibility: String = "public", search: HTTPAnswer = ok(found())) async throws -> ReactionTests.Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let list = [("m", Service.mastodon, "m"), ("n", .pixelfed, "n"), (atID, .bluesky, "b")].map {
            Account(id: $0.0, service: $0.1, server: URL(string: "https://\($0.2).example")!, handle: $0.2, name: $0.2)
        }
        try JSONEncoder().encode(list).write(to: file)
        let secrets = MemoryCredentials()
        for account in list { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport { request in
            switch (request.url!.host()!, request.url!.path()) {
            case ("m.example", "/api/v1/timelines/home"): ok("[\(mastodonPost.replacingOccurrences(of: "VIS", with: visibility))]")
            case (_, "/api/v1/timelines/home"): ok("[]")
            case (_, "/xrpc/app.bsky.feed.getTimeline"): ok(#"{"feed":[]}"#)
            case ("n.example", "/api/v2/search"): search
            default: ok("{}")
            }
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        await stream.start()
        return .init(reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false), stream: stream, detail: detail, transport: transport, store: store)
    }

    private func writes(_ setup: ReactionTests.Setup) -> [String] {
        setup.transport.requests.withLock { $0.filter { $0.httpMethod == "POST" }.map { $0.url!.host()! + $0.url!.path() } }
    }

    @Test func offersTheSameNetworkReceivingAccountFirst() async throws {
        let setup = try await setUp()
        #expect(setup.reactions.choices(for: [setup.copy]).map(\.id) == ["m", "n"])
    }

    @Test func findsThePostThereReactsAndTakesBack() async throws {
        let setup = try await setUp(), other = setup.store.accounts[1]
        await setup.reactions.toggle(.like, on: [setup.copy], as: other)
        #expect(writes(setup) == ["n.example/api/v1/statuses/77/favourite"], "with the number of the other server")
        #expect(setup.reactions.has(.like, [setup.copy], as: other))
        #expect(!setup.post.viewer.isLiked, "the receiving account did nothing")
        #expect(setup.post.counts.likes == 6)
        await setup.reactions.toggle(.like, on: [setup.copy], as: other)
        #expect(writes(setup).last == "n.example/api/v1/statuses/77/unfavourite")
        #expect(!setup.reactions.has(.like, [setup.copy], as: other))
        #expect(setup.post.counts.likes == 5)
    }

    @Test func earlierReactionIsShownNotTakenBack() async throws {
        let setup = try await setUp(search: ok(Self.found(liked: true))), other = setup.store.accounts[1]
        await setup.reactions.toggle(.like, on: [setup.copy], as: other)
        #expect(writes(setup).isEmpty)
        #expect(setup.reactions.has(.like, [setup.copy], as: other))
        #expect(setup.post.counts.likes == 5)
    }

    @Test(arguments: [found("https://m.example/4"), #"{"accounts":[],"statuses":[]}"#])
    func neverReactsToAnotherPost(answer: String) async throws {
        let setup = try await setUp(search: ok(answer)), other = setup.store.accounts[1]
        await setup.reactions.toggle(.like, on: [setup.copy], as: other)
        #expect(writes(setup).isEmpty)
        #expect(setup.reactions.failure == .postNotFoundThere)
    }

    @Test func nonPublicPostsStayWithTheirAccount() async throws {
        let setup = try await setUp(visibility: "private"), before = setup.transport.paths.count
        #expect(!setup.reactions.canReact(.like, to: [setup.copy], as: setup.store.accounts[1]))
        #expect(setup.reactions.canReact(.like, to: [setup.copy], as: setup.store.accounts[0]))
        await setup.reactions.toggle(.like, on: [setup.copy], as: setup.store.accounts[1])
        #expect(setup.transport.paths.count == before)
    }

    @Test func plainClickTakesBackFirst() async throws {
        let setup = try await setUp()
        var liked = setup.post
        liked.viewer.isLiked = true
        let copies = [setup.copy, StreamItem.Copy(accountID: "n", post: liked)]
        #expect(setup.reactions.standard(.like, copies)?.accountID == "n")
        #expect(setup.reactions.standard(.repost, copies)?.accountID == "m")
    }
}

/// Replies that only the origin server knows (D-010).
@MainActor struct RemoteReplyTests {
    private nonisolated static func status(_ id: String, _ uri: String, parent: String? = nil, liked: Bool = false) -> String {
        #"{"id":"\#(id)","uri":"\#(uri)","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"a"},"content":"x","visibility":"public","favourites_count":5,"favourited":\#(liked),"in_reply_to_id":\#(parent.map { "\"\($0)\"" } ?? "null")}"#
    }
    private nonisolated static let root = "https://far.example/users/z/statuses/500", reply = "https://other.example/users/y/statuses/600"

    private func setUp(isFindable: Bool = true, liked: Bool = false, waitFor gate: Gate? = nil) async throws -> (ReactionTests.Setup, ConversationModel) {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([Account(id: "m", service: .mastodon, server: URL(string: "https://m.example")!, handle: "me", name: "Me")]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: "m")
        let transport = FakeTransport { request in
            switch (request.url!.host()!, request.url!.path()) {
            case ("m.example", "/api/v1/timelines/home"): return ok("[\(Self.status("3", Self.root))]")
            case ("m.example", "/api/v2/search"): return ok(#"{"statuses":[\#(isFindable ? Self.status("42", Self.reply, parent: "3", liked: liked) : "")]}"#)
            case ("m.example", "/api/v1/statuses/3/context"), ("m.example", "/api/v1/statuses/42/context"): return ok(#"{"ancestors":[],"descendants":[]}"#)
            case ("far.example", "/api/v1/statuses/500/context"):
                await gate?.wait()
                return ok(#"{"ancestors":[],"descendants":[\#(Self.status("77", Self.reply, parent: "500"))]}"#)
            case ("m.example", _): return ok("{}")
            default: return HTTPAnswer(status: 401)
            }
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        await stream.start()
        let reactions = Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false)
        detail.open(stream.items(in: .home)[0])
        guard case .conversation(let model)? = detail.page else { throw AccountError.postDeleted }
        if gate == nil { await model.finishLoading() }
        return (.init(reactions: reactions, stream: stream, detail: detail, transport: transport, store: store), model)
    }

    private func reply(_ model: ConversationModel) throws -> Post {
        guard case .post(let post)? = model.conversation.rows.first(where: { $0.id == Self.reply })?.content else { throw AccountError.postDeleted }
        return post
    }

    private func writes(_ setup: ReactionTests.Setup) -> [String] {
        setup.transport.requests.withLock { $0.filter { $0.httpMethod == "POST" }.map { $0.url!.path() } }
    }

    @Test func reactingFindsTheRealNumberFirst() async throws {
        let (setup, model) = try await setUp()
        #expect(try reply(model).reference == .remote)
        await setup.reactions.toggle(.like, on: .init(accountID: "m", post: try reply(model)))
        #expect(writes(setup) == ["/api/v1/statuses/42/favourite"])
        #expect(try reply(model).viewer.isLiked)
        #expect(try reply(model).counts.likes == 6)
        #expect(try reply(model).reference == .mastodon(id: "42"))
        await setup.reactions.toggle(.like, on: .init(accountID: "m", post: try reply(model)))
        #expect(writes(setup).last == "/api/v1/statuses/42/unfavourite")
        #expect(try reply(model).counts.likes == 5)
        let foreign = setup.transport.requests.withLock { $0.filter { $0.url!.host() != "m.example" } }
        #expect(!foreign.isEmpty && foreign.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func alreadyLikedIsOnlyShown() async throws {
        let (setup, model) = try await setUp(liked: true)
        await setup.reactions.toggle(.like, on: .init(accountID: "m", post: try reply(model)))
        #expect(writes(setup).isEmpty)
        #expect(try reply(model).viewer.isLiked)
    }

    @Test func unfindableReplyIsLeftAlone() async throws {
        let (setup, model) = try await setUp(isFindable: false)
        await setup.reactions.toggle(.like, on: .init(accountID: "m", post: try reply(model)))
        #expect(writes(setup).isEmpty)
        #expect(setup.reactions.failure == .postNotFoundThere)
        #expect(try !reply(model).viewer.isLiked)
    }

    @Test func openingARemoteReply() async throws {
        let (setup, model) = try await setUp()
        setup.detail.open(try reply(model), through: "m")
        guard case .conversation(let deeper)? = setup.detail.page else { Issue.record("page missing"); return }
        await deeper.finishLoading()
        #expect(deeper.problem == nil)
        #expect(setup.transport.paths.contains("/api/v1/statuses/42/context"))
        #expect(deeper.target.copies[0].post.reference == .mastodon(id: "42"))
    }

    @Test func reactionWhileWaitingForTheOriginSurvives() async throws {
        let gate = Gate()
        let (setup, model) = try await setUp(waitFor: gate)
        for _ in 0..<500 where !setup.transport.paths.contains("/api/v1/statuses/500/context") { try await Task.sleep(for: .milliseconds(2)) }
        #expect(model.isLoading)
        await setup.reactions.toggle(.like, on: model.target.copies[0])
        await gate.open()
        await model.finishLoading()
        #expect(model.conversation.rows.count == 2)
        guard case .post(let focus) = model.conversation.rows[0].content else { Issue.record("post missing"); return }
        #expect(focus.viewer.isLiked)
    }
}
