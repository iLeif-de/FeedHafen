import Foundation
@testable import SocialCore
import Testing

private func status(_ id: Int, answers parent: Int?) -> String {
    #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"a"},"content":"\#(id)","in_reply_to_id":\#(parent.map { "\"\($0)\"" } ?? "null")}"#
}
private func context(_ above: [String], _ below: [String]) -> Data {
    Data(#"{"ancestors":[\#(above.joined(separator: ","))],"descendants":[\#(below.joined(separator: ","))]}"#.utf8)
}
private func mastodonPost(_ id: Int, isReply: Bool = false) -> Post {
    var post = Post(id: "https://m.example/\(id)", reference: .mastodon(id: "\(id)"), author: Author(id: "a", name: "A", handle: "a"), createdAt: .distantPast, text: "x", visibility: .everyone)
    post.isReply = isReply
    return post
}
private func outline(_ conversation: Conversation) -> [String] {
    conversation.rows.map { row in
        let name = if case .post(let post) = row.content { String(post.id.split(separator: "/").last!) } else { "?" }
        return String(repeating: "-", count: row.depth) + name
    }
}

struct MastodonConversationTests {
    let mapping = MastodonMapping(host: "m.example")

    @Test func ordersRepliesUnderTheirParents() throws {
        let data = context([status(1, answers: nil), status(2, answers: 1)], [status(4, answers: 3), status(6, answers: 3), status(5, answers: 4)])
        let result = try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: data)
        #expect(outline(result) == ["1", "2", "3", "-4", "--5", "-6"])
        #expect(result.focusID == "https://m.example/3")
    }

    @Test func showsWhereSomethingIsMissing() throws {
        let data = context([status(2, answers: 1)], [status(9, answers: 8), status(10, answers: 9)])
        let result = try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: data)
        #expect(outline(result) == ["?", "2", "3", "-?", "--9", "---10"])
        #expect(Set(result.rows.map(\.id)).count == result.rows.count)
    }

    @Test func replyWithoutAnythingAbove() throws {
        #expect(outline(try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: context([], []))) == ["?", "3"])
        #expect(outline(try mapping.conversation(around: mastodonPost(3), id: "3", from: context([], []))) == ["3"])
    }

    /// The origin server uses other numbers for the same addresses.
    private func far(_ id: Int, _ number: Int, answers parent: Int?, visibility: String = "public") -> String {
        #"{"id":"\#(number)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:0\#(id)Z","account":{"id":"1","acct":"a"},"content":"far","visibility":"\#(visibility)","in_reply_to_id":\#(parent.map { "\"\($0)\"" } ?? "null")}"#
    }

    @Test func originAddsWhatIsMissing() throws {
        // Own server: 4 answers something unknown. Origin: 1 is above, 5 lies between 3 and 4, 6 and 7 are new.
        let own = context([], [status(4, answers: 99)])
        let origin = context([far(1, 11, answers: nil)], [far(5, 15, answers: 13), far(4, 14, answers: 15), far(6, 16, answers: 13), far(7, 17, answers: 13, visibility: "private")])
        let result = try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: own, origin: (MastodonMapping(host: "far.example"), "13", origin))
        #expect(outline(result) == ["1", "3", "-5", "--4", "-6"])
        let references = result.rows.compactMap { row in if case .post(let post) = row.content { post.reference } else { nil } }
        #expect(references == [.remote, .mastodon(id: "3"), .remote, .mastodon(id: "4"), .remote], "foreign numbers must never be used")
    }

    @Test func ownKnowledgeSurvivesAPoorerOrigin() throws {
        let own = context([status(1, answers: nil), status(2, answers: 1)], [status(4, answers: 3)])
        let result = try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: own, origin: (mapping, "13", context([], [])))
        #expect(outline(result) == ["1", "2", "3", "-4"])
        let broken = try mapping.conversation(around: mastodonPost(3, isReply: true), id: "3", from: own, origin: (mapping, "13", Data("<html>".utf8)))
        #expect(outline(broken) == ["1", "2", "3", "-4"])
    }

    @Test func circlesDoNotHang() throws {
        let data = context([], [status(4, answers: 5), status(5, answers: 4), status(6, answers: 3)])
        #expect(outline(try mapping.conversation(around: mastodonPost(3), id: "3", from: data)) == ["3", "-6"])
    }

    @Test(arguments: ["1/../../admin", "", "1?x=2"]) func strangeNumbersNeverReachTheServer(id: String) {
        #expect(throws: AccountError.unsupportedServer) { try ConversationSource.number(id) }
    }
}

private func view(_ key: String, reply: Bool = false) -> String {
    #"{"uri":"at://did:plc:x/app.bsky.feed.post/\#(key)","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"\#(key)","createdAt":"2026-01-01T00:00:00Z"\#(reply ? #","reply":{}"# : "")},"indexedAt":"2026-01-01T00:00:00Z","likeCount":7}"#
}
private func atPost(_ key: String) -> Post {
    let uri = "at://did:plc:x/app.bsky.feed.post/\(key)"
    return Post(id: uri, reference: .atProto(uri: uri, cid: "c"), author: Author(id: "a", name: "A", handle: "a"), createdAt: .distantPast, text: "x", visibility: .everyone)
}

struct ATProtoConversationTests {
    @Test func readsTreeAndPlaceholders() throws {
        let json = #"""
        {"thread":{"post":\#(view("c", reply: true)),
          "parent":{"post":\#(view("b", reply: true)),"parent":{"$type":"app.bsky.feed.defs#notFoundPost","uri":"at://gone","notFound":true}},
          "replies":[{"post":\#(view("d", reply: true)),"replies":[{"post":\#(view("e", reply: true))}]},{"$type":"app.bsky.feed.defs#blockedPost","uri":"at://blocked","blocked":true}]}}
        """#
        let result = try ATProtoMapping().conversation(around: atPost("c"), from: Data(json.utf8))
        #expect(outline(result) == ["?", "b", "c", "-d", "--e", "-?"])
        guard case .post(let focus) = result.rows[2].content else { Issue.record("focus missing"); return }
        #expect(focus.counts.likes == 7, "fresher than the stream")
    }

    @Test func missingFocusCountsAsDeleted() {
        let json = #"{"thread":{"$type":"app.bsky.feed.defs#notFoundPost","uri":"at://x","notFound":true}}"#
        #expect(throws: AccountError.postDeleted) { try ATProtoMapping().conversation(around: atPost("c"), from: Data(json.utf8)) }
    }
}

@MainActor struct ConversationModelTests {
    private func setUp(_ context: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) async throws -> (Detail, HomeStream) {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([Account(id: "m", service: .mastodon, server: URL(string: "https://m.example")!, handle: "me", name: "Me")]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: "m")
        let transport = FakeTransport { request in
            request.url!.path().hasSuffix("/home") ? ok("[\(status(3, answers: nil)),\(status(2, answers: nil))]") : try await context(request)
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil)
        await stream.start()
        return (Detail(accounts: store, stream: stream), stream)
    }

    private func conversation(_ detail: Detail) throws -> ConversationModel {
        guard case .conversation(let model)? = detail.page else { throw AccountError.postDeleted }
        return model
    }

    @Test func opensGoesDeeperAndBack() async throws {
        let (detail, stream) = try await setUp { _ in HTTPAnswer(status: 200, body: context([], [status(4, answers: 3)])) }
        detail.open(stream.items(in: .home)[0])
        let model = try conversation(detail)
        #expect(outline(model.conversation) == ["3"], "the post shows at once")
        #expect(model.isLoading)
        await model.finishLoading()
        #expect(outline(model.conversation) == ["3", "-4"])
        guard case .post(let reply) = model.conversation.rows[1].content else { Issue.record("reply missing"); return }
        detail.open(reply, through: "m")
        #expect(try conversation(detail).target.post.id == "https://m.example/4")
        #expect(detail.rootPostID == "https://m.example/3")
        #expect(detail.canGoBack)
        detail.goBack()
        #expect(try conversation(detail) === model)
        #expect(!detail.canGoBack)
    }

    @Test func everyTabKeepsItsOwnPages() async throws {
        let (detail, stream) = try await setUp { _ in HTTPAnswer(status: 200, body: context([], [])) }
        detail.show("home")
        detail.open(stream.items(in: .home)[0])
        let first = try conversation(detail)
        detail.show("accounts")
        #expect(detail.pages.isEmpty)
        #expect(detail.pages(in: "home").count == 1)
        detail.open(stream.items(in: .home)[0])
        #expect(detail.pages.count == 1, "the same post opens here as well")
        detail.update("https://m.example/3", for: "m") { $0.counts.likes = 99 }
        guard case .post(let waiting) = first.conversation.rows.first?.content else { Issue.record("post missing"); return }
        #expect(waiting.counts.likes == 99, "waiting pages stay up to date")
        detail.show("home")
        #expect(try conversation(detail) === first)
    }

    @Test func goingBackLeavesPagesOfTheRightTab() async throws {
        let (detail, stream) = try await setUp { _ in HTTPAnswer(status: 200, body: context([], [])) }
        detail.show("home")
        for item in stream.items(in: .home) { detail.open(item.entry.post, through: "m") }
        #expect(detail.pages.count == 2)
        detail.show("accounts")
        detail.goBack(to: 1, in: "home")
        detail.goBack(to: 0, in: "accounts")
        #expect(detail.pages(in: "home").count == 1)
        detail.show("home")
        detail.goBack(to: 0, in: "home")
        #expect(detail.pages.isEmpty)
    }

    @Test func pagesOpenBeforeTheTabsStay() async throws {
        let (detail, stream) = try await setUp { _ in HTTPAnswer(status: 200, body: context([], [])) }
        detail.open(stream.items(in: .home)[0])
        detail.show("home")
        #expect(detail.pages.count == 1, "a window that became narrow keeps its page")
    }

    @Test func deletedPostLeavesTheStream() async throws {
        let (detail, stream) = try await setUp { _ in HTTPAnswer(status: 404) }
        detail.open(stream.items(in: .home)[0])
        let model = try conversation(detail)
        await model.finishLoading()
        #expect(model.problem == .postDeleted)
        #expect(outline(model.conversation) == ["?"])
        #expect(stream.items(in: .home).map(\.id) == ["https://m.example/2"])
    }

    @Test func failureKeepsThePostVisible() async throws {
        let (detail, stream) = try await setUp { _ in throw AccountError.noConnection }
        detail.open(stream.items(in: .home)[0])
        let model = try conversation(detail)
        await model.finishLoading()
        #expect(model.problem == .noConnection)
        #expect(outline(model.conversation) == ["3"])
        #expect(stream.items(in: .home).count == 2)
    }

    @Test func lateAnswerDoesNotReplaceTheNewChoice() async throws {
        let gate = Gate()
        let (detail, stream) = try await setUp { request in
            if request.url!.path().contains("/3/") { await gate.wait(); return HTTPAnswer(status: 200, body: context([], [status(9, answers: 3)])) }
            return HTTPAnswer(status: 200, body: context([], []))
        }
        detail.open(stream.items(in: .home)[0])
        try await Task.sleep(for: .milliseconds(20))
        let old = try conversation(detail)
        detail.open(stream.items(in: .home)[1])
        let model = try conversation(detail)
        await model.finishLoading()
        await gate.open()
        try await Task.sleep(for: .milliseconds(20))
        await old.finishLoading()
        #expect(outline(model.conversation) == ["2"])
        #expect(outline(old.conversation) == ["3"])
    }
}

/// Posts inside other posts (A3, A4).
@MainActor struct QuotedPostTests {
    private nonisolated static let quotedURI = "at://did:plc:q/app.bsky.feed.post/q"
    private nonisolated static let quotedView = #"{"uri":"at://did:plc:q/app.bsky.feed.post/q","cid":"cid-q","author":{"did":"did:plc:q","handle":"q.example"},"record":{"text":"Q","createdAt":"2026-01-01T00:00:00Z"},"indexedAt":"2026-01-01T00:00:00Z","likeCount":7}"#

    private nonisolated static func home(_ host: String) -> String {
        switch host {
        case "sky.example":
            #"{"feed":[{"post":{"uri":"at://did:plc:x/app.bsky.feed.post/o","cid":"cid-o","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"Outer","createdAt":"2026-01-02T00:00:00Z"},"indexedAt":"2026-01-02T00:00:00Z","embed":{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"\#(quotedURI)","cid":"cid-q","author":{"did":"did:plc:q","handle":"q.example"},"value":{"text":"Q","createdAt":"2026-01-01T00:00:00Z"},"indexedAt":"2026-01-01T00:00:00Z"}}}}]}"#
        default:
            // The same posts, but every server has its own numbers.
            #"[{"id":"\#(host == "a.example" ? 30 : 31)","uri":"https://far.example/3","created_at":"2026-01-02T00:00:00Z","account":{"id":"1","acct":"x@far.example"},"content":"Outer","quote":{"state":"accepted","quoted_status":\#(quotedStatus(host))}}]"#
        }
    }

    private nonisolated static func quotedStatus(_ host: String) -> String {
        #"{"id":"\#(host == "a.example" ? 10 : 11)","uri":"https://far.example/1","created_at":"2026-01-01T00:00:00Z","account":{"id":"2","acct":"q@far.example"},"content":"Q","visibility":"unlisted","favourites_count":7,"favourited":true}"#
    }

    private func setUp(_ accounts: [Account], _ handler: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) async throws -> (Detail, HomeStream, FakeTransport) {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(accounts).write(to: file)
        let secrets = MemoryCredentials()
        for account in accounts { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport { request in
            let path = request.url!.path()
            return path.hasSuffix("/home") || path.hasSuffix("getTimeline") ? ok(Self.home(request.url!.host()!)) : try await handler(request)
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil)
        await stream.start()
        return (Detail(accounts: store, stream: stream), stream, transport)
    }

    private nonisolated static func mastodon(_ name: String) -> Account {
        Account(id: name, service: .mastodon, server: URL(string: "https://\(name).example")!, handle: name, name: name)
    }
    private nonisolated static let sky = Account(id: "atproto:did:plc:me", service: .bluesky, server: URL(string: "https://sky.example")!, handle: "me.example", name: "Me")

    private func conversation(_ detail: Detail) throws -> ConversationModel {
        guard case .conversation(let model)? = detail.page else { throw AccountError.postNotFoundThere }
        return model
    }

    @Test func opensOnBluesky() async throws {
        let (detail, stream, transport) = try await setUp([Self.sky]) { _ in ok(#"{"thread":{"post":\#(Self.quotedView),"replies":[]}}"#) }
        let item = try #require(stream.items(in: .home).first)
        detail.openQuoted(in: item.copies, startsOver: true)
        let model = try conversation(detail)
        #expect(model.conversation.rows.isEmpty, "counters are unknown until the service answers")
        await model.finishLoading()
        #expect(outline(model.conversation) == ["q"])
        #expect(model.target.copies.map(\.post.reference) == [.atProto(uri: Self.quotedURI, cid: "cid-q")], "reactions need the hash")
        #expect(model.target.copies.first?.post.counts.likes == 7)
        let asked = transport.requests.withLock { $0.last?.url?.query(percentEncoded: false) ?? "" }
        #expect(asked.contains("uri=\(Self.quotedURI)"))

        detail.openQuoted(in: item.copies, startsOver: true)
        #expect(try conversation(detail) === model, "a second click changes nothing")
    }

    @Test func opensOnMastodonWithTheNumbersOfOneAccount() async throws {
        let (detail, stream, transport) = try await setUp([Self.mastodon("a"), Self.mastodon("b")]) { request in
            if request.url!.host() == "far.example" { return HTTPAnswer(status: 404) }
            return request.url!.path().hasSuffix("/context") ? HTTPAnswer(status: 200, body: context([], [])) : ok(Self.quotedStatus(request.url!.host()!))
        }
        let item = try #require(stream.items(in: .home).first)
        #expect(item.copies.count == 2)
        detail.openQuoted(in: item.copies.reversed(), startsOver: true)
        let model = try conversation(detail)
        await model.finishLoading()
        let paths = transport.requests.withLock { $0.compactMap(\.url).filter { $0.path().contains("/statuses/") && $0.host() != "far.example" }.map { "\($0.host()!)\($0.path())" } }
        let (host, number) = model.accountID == "a" ? ("a.example", "10") : ("b.example", "11")
        #expect(paths == ["\(host)/api/v1/statuses/\(number)", "\(host)/api/v1/statuses/\(number)/context"])
        #expect(model.target.copies.map(\.accountID) == [model.accountID], "other accounts know only the quote")
        let post = try #require(model.target.copies.first?.post)
        #expect(post.viewer.isLiked && post.counts.likes == 7 && post.visibility == .unlisted)
    }

    @Test func anotherAccountStepsIn() async throws {
        let (detail, stream, _) = try await setUp([Self.mastodon("b")]) { request in
            if request.url!.host() == "far.example" { return HTTPAnswer(status: 404) }
            return request.url!.path().hasSuffix("/context") ? HTTPAnswer(status: 200, body: context([], [])) : ok(Self.quotedStatus("b.example"))
        }
        let copy = try #require(stream.items(in: .home).first?.copies.first)
        detail.openQuoted(in: [.init(accountID: "gone", post: copy.post), copy], startsOver: true)
        let model = try conversation(detail)
        #expect(model.accountID == "b")
        #expect(model.conversation.rows.isEmpty, "still nothing but the quote is known")
        await model.finishLoading()
        #expect(outline(model.conversation) == ["1"])
    }

    @Test func insideTheRightColumnThereIsAWayBack() async throws {
        let (detail, stream, _) = try await setUp([Self.sky]) { _ in throw AccountError.noConnection }
        let item = try #require(stream.items(in: .home).first)
        detail.open(item)
        detail.openQuoted(in: item.copies, startsOver: false)
        #expect(detail.pages.count == 2)
        #expect(detail.rootPostID == item.id)
        let model = try conversation(detail)
        await model.finishLoading()
        #expect(model.problem == .noConnection)
        #expect(model.conversation.rows.isEmpty)
    }

    @Test func deletedMeanwhile() async throws {
        let (detail, stream, _) = try await setUp([Self.mastodon("a")]) { _ in HTTPAnswer(status: 404) }
        let item = try #require(stream.items(in: .home).first)
        detail.openQuoted(in: item.copies, startsOver: true)
        let model = try conversation(detail)
        await model.finishLoading()
        #expect(model.problem == .postDeleted)
        #expect(outline(model.conversation) == ["?"], "not an empty page")
        #expect(stream.items(in: .home).count == 1, "the post around it stays")
    }

    @Test func withoutAQuoteNothingOpens() async throws {
        let (detail, _, _) = try await setUp([Self.sky]) { _ in HTTPAnswer(status: 404) }
        detail.openQuoted(in: [.init(accountID: Self.sky.id, post: atPost("c"))], startsOver: true)
        #expect(detail.page == nil)
    }

    /// On Bluesky the address may be in the preview only.
    @Test(arguments: [false, true]) func keepsTheLinkPreview(withPost: Bool) throws {
        let link = #"{"$type":"app.bsky.embed.external#view","external":{"uri":"https://news.example/a","title":"T","description":"D"}}"#
        let embed = withPost ? #"{"$type":"app.bsky.embed.recordWithMedia#view","record":{"record":{"$type":"app.bsky.embed.record#viewNotFound"}},"media":\#(link)}"# : link
        let json = Self.home("sky.example").replacing(#""value":{"text":"Q""#, with: #""embeds":[\#(embed)],"value":{"text":"Q""#)
        let page = try ATProtoMapping().timeline(from: Data(json.utf8))
        guard case .post(let quoted)? = page.entries.first?.post.quote else { Issue.record("quote missing"); return }
        #expect(quoted.card == LinkCard(url: URL(string: "https://news.example/a")!, title: "T", summary: "D"))
    }

    @Test func quotesStoredEarlierStayReadable() throws {
        let page = try MastodonMapping(host: "a.example").timeline(from: Data(Self.home("a.example").utf8))
        guard case .post(var quoted)? = page.entries.first?.post.quote else { Issue.record("quote missing"); return }
        #expect(quoted.partial.reference == .mastodon(id: "10"))
        quoted.number = nil
        let data = try JSONEncoder().encode(quoted)
        #expect(!String(decoding: data, as: UTF8.self).contains("number"))
        #expect(try JSONDecoder().decode(QuotedPost.self, from: data).partial.reference == .remote, "found by its address instead")
    }
}
