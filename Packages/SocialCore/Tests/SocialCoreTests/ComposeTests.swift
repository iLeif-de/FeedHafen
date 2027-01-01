import CoreGraphics
import Foundation
import ImageIO
@testable import SocialCore
import Synchronization
import Testing
import UniformTypeIdentifiers

/// Noise compresses badly, so size limits matter. Carries a place, like a photo from a phone.
func picture(_ width: Int, _ height: Int, type: UTType = .jpeg, orientation: Int = 1) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let bytes = context.data!.assumingMemoryBound(to: UInt32.self)
    var state: UInt32 = 1
    for index in 0..<width * height { state = state &* 1_664_525 &+ 1_013_904_223; bytes[index] = state }
    let result = NSMutableData()
    let target = CGImageDestinationCreateWithData(result, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(target, context.makeImage()!, [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"],
    ] as CFDictionary)
    CGImageDestinationFinalize(target)
    return result as Data
}
private func properties(_ data: Data) -> [CFString: Any] {
    CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as? [CFString: Any] ?? [:]
}

struct ImagePreparationTests {
    @Test func dropsThePlaceAndFitsTheLimits() throws {
        let original = picture(1600, 1200)
        #expect(properties(original)[kCGImagePropertyGPSDictionary] != nil)
        let result = try #require(ImagePreparation.prepare(original, maxBytes: 300_000, maxPixels: 1_000_000))
        #expect(properties(result.data)[kCGImagePropertyGPSDictionary] == nil)
        #expect(result.data.count <= 300_000)
        #expect(result.width * result.height <= 1_000_000)
        #expect(result.mimeType == "image/jpeg")
        #expect(abs(Double(result.width) / Double(result.height) - 4.0 / 3) < 0.02)
    }

    @Test func turnsPicturesUpright() throws {
        let result = try #require(ImagePreparation.prepare(picture(400, 200, orientation: 6), maxBytes: 10_000_000, maxPixels: 10_000_000))
        #expect((result.width, result.height) == (200, 400))
        #expect(properties(result.data)[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
    }

    @Test func pngStaysIfItFits() throws {
        let png = picture(200, 200, type: .png)
        #expect(ImagePreparation.prepare(png, maxBytes: 1_000_000, maxPixels: 1_000_000)?.mimeType == "image/png")
        #expect(ImagePreparation.prepare(png, maxBytes: 60_000, maxPixels: 1_000_000)?.mimeType == "image/jpeg")
    }

    @Test func knowsTheShapeAsShown() throws {
        #expect(ImagePreparation.aspectRatio(picture(400, 200)) == 2)
        let turned = picture(400, 200, orientation: 6), small = try #require(ImagePreparation.thumbnail(turned, longestEdge: 100))
        #expect(ImagePreparation.aspectRatio(turned) == 0.5)
        #expect((small.width, small.height) == (50, 100))
    }

    @Test func rejectsOtherFiles() {
        #expect(ImagePreparation.aspectRatio(Data("hello".utf8)) == nil)
        #expect(ImagePreparation.prepare(Data("hello".utf8), maxBytes: 1000, maxPixels: 1000) == nil)
    }
}

struct ComposeRulesTests {
    @Test func countsLikeEachService() {
        let text = "Hi @ben@far.example https://example.org/a/very/long/address/that/goes/on 👩‍👩‍👧"
        #expect(ComposeRules(.mastodon).length(text, warning: "ab") == "Hi @ben ".count + 23 + 2 + 2)
        #expect(ComposeRules(.bluesky).length(text, warning: "") == text.count)
        #expect(ComposeRules(.pixelfed).length("👩‍👩‍👧", warning: "ab") == 5)
    }

    @Test func marksInBytes() {
        let text = "ü @ben.example, https://example.org/ä(1). #grün #2026 mail@x.example (@c.example)"
        let marks = TextMark.find(in: text)
        #expect(marks.map(\.kind) == [.mention(handle: "ben.example"), .link("https://example.org/ä(1)"), .tag("grün"), .mention(handle: "c.example")])
        let bytes = Array(text.utf8)
        #expect(marks.map { String(decoding: bytes[$0.start..<$0.end], as: UTF8.self) } == ["@ben.example", "https://example.org/ä(1)", "#grün", "@c.example"])
    }

    @Test func highlightsWhatTheServiceShows() {
        let text = "👩‍👩‍👧 @ben @zoe@far.example @c.example #tag https://example.org"
        func shown(_ network: Network) -> Set<String> { Set(TextMark.highlights(in: text, network).map { (text as NSString).substring(with: $0) }) }
        #expect(shown(.activityPub) == ["@ben", "@zoe@far.example", "@c.example", "#tag", "https://example.org"])
        #expect(shown(.atProto) == ["@c.example", "#tag", "https://example.org"])
    }

    @Test @MainActor func completesAddresses() {
        #expect(ComposeModel.webAddress(" example.org/a ") == "https://example.org/a")
        #expect(ComposeModel.webAddress("http://example.org") == "http://example.org")
        for wrong in ["", "hello", "two words.org", "javascript://x.y", "file:///etc"] { #expect(ComposeModel.webAddress(wrong) == nil) }
    }

    @Test func findsTheMentionBeingTyped() {
        func query(_ text: String, _ cursor: Int? = nil) -> String? { TypedMention.find(in: text, cursor: cursor ?? (text as NSString).length)?.query }
        #expect(query("Hi @be") == "be")
        #expect(query("@jör") == "jör")
        #expect(query("👩‍👩‍👧 (@ben@far.ex") == "ben@far.ex")
        #expect(query("@ben hi", 3) == "be", "only up to the cursor")
        for text in ["@", "@b", "@ben ", "mail@example", "ben"] { #expect(query(text) == nil) }
        #expect(TypedMention.find(in: "é @be", cursor: 5)?.range == NSRange(location: 2, length: 3))
        #expect(TypedMention.find(in: "x", cursor: 9) == nil)
    }

    @Test func readsPages() {
        func read(_ html: String, _ type: String? = nil) -> [String?] { let r = LinkPreview.read(Data(html.utf8), charset: type); return [r.title, r.summary, r.image] }
        #expect(read(#"<title>Plain</title><meta content='A &gt; b' property="og:title"><META name=description content="Two\#n  lines"><meta property="og:image" content="/a.png?x=1&amp;y=2">"#) == ["A > b", "Two lines", "/a.png?x=1&y=2"])
        #expect(read("<title lang=en>\n Caf&eacute; </title>").first == "Café")
        #expect(read("<p>nothing</p>") == [nil, nil, nil])
        #expect(LinkPreview.read(Data([0x3C]) + Data("title>".utf8) + Data([0xE4]) + Data("</title>".utf8), charset: "text/html; charset=ISO-8859-1").title == "ä")
    }

    @Test func staysOutOfTheLocalNetwork() {
        for address in ["https://localhost/a", "https://192.168.1.1/a", "https://[::1]/a", "https://nas.local/a", "https://me:pw@example.org", "file:///etc/hosts"] {
            #expect(LinkPreview.reachable(URL(string: address)!) == nil, "\(address)")
        }
        #expect(LinkPreview.reachable(URL(string: "http://example.org/a#b")!)?.absoluteString == "https://example.org/a")
    }

    @Test func recordKeysAreValidAndOrdered() {
        let early = PostSender.recordKey(Date(timeIntervalSince1970: 1_700_000_000)), late = PostSender.recordKey(Date(timeIntervalSince1970: 1_700_000_001))
        #expect(early.wholeMatch(of: #/[234567abcdefghij][234567a-z]{12}/#) != nil)
        #expect(early < late)
    }
}

@MainActor struct ComposeTests {
    @MainActor struct Setup {
        let composer: Composer, detail: Detail, stream: HomeStream, transport: FakeTransport, store: AccountStore
        var copy: StreamItem.Copy { stream.items(in: .home)[0].copies[0] }
        func posts(_ path: String) -> [URLRequest] { transport.requests.withLock { $0.filter { $0.httpMethod == "POST" && $0.url!.path() == path } } }
        func body(_ request: URLRequest?) throws -> [String: Any] {
            let data = try #require(request?.httpBody)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        func new() throws -> ComposeModel { composer.startNew(); return try #require(composer.current) }
        func reply() throws -> ComposeModel { composer.reply(to: [copy]); return try #require(composer.current) }
    }

    private nonisolated static func status(_ id: String, visibility: String = "public", warning: String = "") -> String {
        #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:00Z","account":{"id":"7","acct":"ben"},"content":"x","visibility":"\#(visibility)","spoiler_text":"\#(warning)","mentions":[{"acct":"me"},{"acct":"zoe@far.example"}]}"#
    }
    private nonisolated static func atPost(_ key: String, root: String? = nil) -> String {
        #"{"uri":"at://did:plc:x/app.bsky.feed.post/\#(key)","cid":"cid-\#(key)","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"\#(root.map { #","reply":{"root":{"uri":"\#($0)","cid":"cid-root"},"parent":{"uri":"p","cid":"c"}}"# } ?? "")},"indexedAt":"2026-01-01T00:00:00Z"}"#
    }

    private func setUp(_ service: Service, visibility: String = "public", warning: String = "", old: Bool = false, _ handler: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer? = { _ in nil }) async throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = service.network == .atProto ? atID : "m"
        var account = Account(id: id, service: service, server: URL(string: "https://m.example")!, handle: "me@m.example", name: "Me")
        if !old { account.scopes = MastodonLogin.scopes(service) }
        try JSONEncoder().encode([account]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: id)
        let transport = FakeTransport { request in
            if let answer = try await handler(request) { return answer }
            switch request.url!.path() {
            case "/api/v1/timelines/home": return ok("[\(Self.status("3", visibility: visibility, warning: warning))]")
            case "/api/v1/instance": return ok(#"{"configuration":{"statuses":{"max_characters":50,"max_media_attachments":2},"polls":{"max_options":3,"max_characters_per_option":10,"min_expiration":3600,"max_expiration":86400}}}"#)
            case "/api/v1/preferences": return ok(#"{"posting:default:visibility":"unlisted"}"#)
            case "/xrpc/app.bsky.actor.getPreferences": return ok(#"{"preferences":[]}"#)
            case "/api/v1/media", "/api/v2/media": return ok(#"{"id":"900"}"#)
            case "/api/v1/statuses": return ok(Self.status("10"))
            case "/xrpc/app.bsky.feed.getTimeline": return ok(#"{"feed":[{"post":\#(Self.atPost("p"))}]}"#)
            case "/xrpc/app.bsky.feed.getPosts": return ok(#"{"posts":[\#(Self.atPost("p", root: "at://root"))]}"#)
            case "/xrpc/com.atproto.repo.uploadBlob": return ok(#"{"blob":{"$type":"blob","ref":{"$link":"bafy"},"mimeType":"image/jpeg","size":5}}"#)
            case "/xrpc/com.atproto.repo.createRecord": return ok(#"{"uri":"at://new","cid":"c"}"#)
            case "/xrpc/com.atproto.identity.resolveHandle": return request.url!.query()!.contains("ben") ? ok(#"{"did":"did:plc:ben"}"#) : HTTPAnswer(status: 400)
            default: return HTTPAnswer(status: 404)
            }
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        await stream.start()
        let composer = Composer(accounts: store, detail: detail, reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false))
        composer.pollDelay = .milliseconds(1)
        composer.loadRules(account)
        await composer.loading?.value
        return Setup(composer: composer, detail: detail, stream: stream, transport: transport, store: store)
    }

    // MARK: Arrival in the stream (D-035)

    /// Bluesky that lists what was sent only at the third request after sending.
    private nonisolated static func lateBluesky(alsoNew: Bool = false) -> @Sendable (URLRequest) async throws -> HTTPAnswer? {
        let state = Mutex((key: String?.none, looks: 0))
        return { request in
            switch request.url!.path() {
            case "/xrpc/com.atproto.repo.createRecord":
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any], key = body["rkey"] as! String
                state.withLock { $0.key = key }
                return nil
            case "/xrpc/app.bsky.feed.getPosts": return ok(#"{"posts":[]}"#)
            case "/xrpc/app.bsky.feed.getTimeline":
                let key: String? = state.withLock { state in
                    if state.key != nil { state.looks += 1 }
                    return state.looks >= 3 ? state.key : nil
                }
                let sent = key.map { #"{"post":\#(Self.atPost($0).replacing("did:plc:x", with: did))},"# } ?? ""
                let other = alsoNew && key != nil ? #"{"post":\#(Self.atPost("other"))},"# : ""
                return ok(#"{"feed":[\#(sent)\#(other){"post":\#(Self.atPost("p"))}]}"#)
            default: return nil
            }
        }
    }

    @Test(arguments: [false, true]) func sentPostArrivesInTheStream(alsoNew: Bool) async throws {
        let setup = try await setUp(.bluesky, Self.lateBluesky(alsoNew: alsoNew)), model = try setup.new()
        let before = setup.transport.paths.filter { $0.hasSuffix("getTimeline") }.count
        model.text = "x"
        await model.send()
        await setup.composer.arrival?.value
        let items = setup.stream.items(in: .home)
        #expect(items.count == (alsoNew ? 3 : 2))
        #expect(items.first?.id.hasPrefix("at://\(did)/") == true)
        #expect(setup.transport.paths.filter { $0.hasSuffix("getTimeline") }.count == before + 3, "stops asking once it is there")
        #expect(setup.stream.aboveCount(in: .home) == (alsoNew ? 2 : 0), "shown at once, but never past something unread")
    }

    @Test func askingForASentPostEnds() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        let before = setup.transport.paths.filter { $0.hasSuffix("timelines/home") }.count
        model.text = "x"
        await model.send()
        await setup.composer.arrival?.value
        #expect(setup.transport.paths.filter { $0.hasSuffix("timelines/home") }.count == before + HomeStream.waitsForSent.count)
    }

    // MARK: Mastodon and Pixelfed

    @Test func startsWithAMentionFromAMenu() async throws {
        let setup = try await setUp(.mastodon)
        setup.composer.preferredAccountID = "gone"
        setup.composer.startNew(text: "@ben@far.example ", as: "m")
        let model = try #require(setup.composer.current)
        #expect(model.text == "@ben@far.example ")
        #expect(model.accountID == "m")
        #expect(!model.hasContent, "closing it untouched asks nothing")
    }

    @Test func loadsPicturesWithoutCredentials() async throws {
        let picture = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        let setup = try await setUp(.mastodon) { request in
            guard request.url!.host() == "img.example" else { return nil }
            return request.url!.path() == "/a.png" ? HTTPAnswer(status: 200, body: picture) : HTTPAnswer(status: 200, body: Data("<html>".utf8))
        }
        func load(_ url: String, _ kind: Media.Kind = .image) async throws -> Data { try await setup.store.picture(Media(kind: kind, url: URL(string: url))) }
        #expect(try await load("https://img.example/a.png") == picture)
        #expect(setup.transport.requests.withLock { $0.last?.value(forHTTPHeaderField: "Authorization") } == nil)
        await #expect(throws: AccountError.pictureUnavailable) { try await load("https://img.example/page") }
        await #expect(throws: AccountError.pictureUnavailable) { try await load("https://127.0.0.1/a.png") }
        await #expect(throws: AccountError.pictureUnavailable) { try await load("https://img.example/a.png", .video) }
    }

    @Test func sendsTextWithWarningAndDefaultVisibility() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        #expect(model.blocker == .empty)
        #expect(model.visibility == .unlisted, "as set at the server")
        model.text = " Hello @me@m.example @zoe@far.example \n"
        model.hasWarning = true
        model.warning = "Careful"
        await model.send()
        let body = try setup.body(setup.posts("/api/v1/statuses").first)
        #expect(body["status"] as? String == "Hello @me @zoe@far.example")
        #expect(body["spoiler_text"] as? String == "Careful")
        #expect(body["sensitive"] as? Bool == true)
        #expect(body["visibility"] as? String == "unlisted")
        #expect(body["media_ids"] == nil)
        #expect(setup.composer.current == nil, "closed after sending")
        #expect(setup.detail.rootPostID == "https://m.example/10", "the new post is shown")
    }

    @Test func limitsComeFromTheServer() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        model.text = String(repeating: "a", count: 53)
        #expect(model.blocker == .tooLong(by: 3))
        await model.send()
        #expect(setup.posts("/api/v1/statuses").isEmpty)
        model.text = "a"
        let small = picture(70, 70)
        for _ in 0..<3 { model.addPicture(small) }
        #expect(model.blocker == .tooManyPictures(max: 2))
        #expect(!model.addPicture(Data("no".utf8)))
    }

    @Test func picturesGoFirstAndWaitUntilProcessed() async throws {
        let polls = Mutex(0)
        let setup = try await setUp(.mastodon) { request in
            switch request.url!.path() {
            case "/api/v2/media": return HTTPAnswer(status: 202, body: Data(#"{"id":"901"}"#.utf8))
            case "/api/v1/media/901": return polls.withLock { $0 += 1; return $0 < 3 ? HTTPAnswer(status: 206) : ok("{}") }
            default: return nil
            }
        }
        let model = try setup.new()
        model.addPicture(picture(70, 70))
        #expect(model.lacksAltText)
        model.setAltText("A gray square", for: model.pictures[0].id)
        #expect(!model.lacksAltText)
        await model.send()
        #expect(polls.withLock { $0 } == 3)
        let upload = String(decoding: try #require(setup.posts("/api/v2/media").first?.httpBody), as: UTF8.self)
        #expect(upload.contains("name=\"description\"\r\n\r\nA gray square\r\n"))
        #expect(try setup.body(setup.posts("/api/v1/statuses").first)["media_ids"] as? [String] == ["901"])
    }

    @Test func pixelfedNeedsAPictureButNotForReplies() async throws {
        let setup = try await setUp(.pixelfed), model = try setup.new()
        model.text = "x"
        #expect(model.blocker == .pictureNeeded)
        model.addPicture(picture(70, 70))
        #expect(model.blocker == nil)
        #expect(!model.visibilities.contains(.mentioned))
        await model.send()
        #expect(setup.posts("/api/v1/media").count == 1)
        let reply = try setup.reply()
        #expect(reply.blocker == nil)
    }

    @Test func brokenConnectionKeepsEverythingAndRepeatsSafely() async throws {
        let isBroken = Mutex(true)
        let setup = try await setUp(.mastodon) { request in
            if request.url!.path() == "/api/v1/statuses", isBroken.withLock({ $0 }) { throw AccountError.noConnection }
            return nil
        }
        let model = try setup.new()
        model.text = "Hello"
        model.addPicture(picture(70, 70))
        await model.send()
        #expect(model.problem == .unclear)
        #expect(setup.composer.current === model)
        #expect(model.text == "Hello")
        #expect(setup.posts("/api/v1/statuses").count == 1, "never repeated by itself")
        await model.send()
        model.text = "Hello again"
        isBroken.withLock { $0 = false }
        await model.send()
        let keys = setup.posts("/api/v1/statuses").map { $0.value(forHTTPHeaderField: "Idempotency-Key") }
        #expect(keys.count == 3)
        #expect(keys[0] == keys[1], "same content, same key")
        #expect(keys[1] != keys[2], "changed content is a new post")
        #expect(setup.posts("/api/v2/media").count == 1, "the picture is not uploaded again")
        #expect(setup.composer.current == nil)
    }

    @Test(arguments: [(422, SendProblem.refused("Too bad")), (429, .notSent(.rateLimited)), (503, .unclear), (409, .unclear)])
    func failures(status: Int, expected: SendProblem) async throws {
        let setup = try await setUp(.mastodon) { $0.url!.path() == "/api/v1/statuses" ? HTTPAnswer(status: status, body: Data(#"{"error":"Too bad"}"#.utf8)) : nil }
        let model = try setup.new()
        model.text = "x"
        await model.send()
        #expect(model.problem == expected)
        #expect(!model.isSending)
        #expect(model.hasContent)
    }

    @Test func failedUploadSendsNothing() async throws {
        let setup = try await setUp(.mastodon) { $0.url!.path() == "/api/v2/media" ? HTTPAnswer(status: 500) : nil }
        let model = try setup.new()
        model.text = "x"
        model.addPicture(picture(70, 70))
        await model.send()
        #expect(model.problem == .notSent(.serverProblem(status: 500)))
        #expect(setup.posts("/api/v1/statuses").isEmpty)
    }

    @Test func oldSignInCannotSendPictures() async throws {
        let setup = try await setUp(.mastodon, old: true), model = try setup.new()
        model.text = "x"
        #expect(model.blocker == nil)
        model.addPicture(picture(70, 70))
        #expect(model.blocker == .rightsMissing)
    }

    @Test(arguments: [Service.mastodon, .bluesky]) func findsPeopleToMention(service: Service) async throws {
        let setup = try await setUp(service) { request in
            switch request.url!.path() {
            case "/api/v1/accounts/search": ok(#"[{"id":"7","acct":"ben","display_name":"Ben"},{"broken":1}]"#)
            case "/xrpc/app.bsky.actor.searchActorsTypeahead": ok(#"{"actors":[{"did":"did:plc:ben","handle":"ben.example"},{"broken":1}]}"#)
            default: nil
            }
        }
        let model = try setup.new(), before = setup.transport.paths.count
        #expect(try await model.findPeople(" @ ").isEmpty)
        #expect(setup.transport.paths.count == before, "nothing to ask for")
        #expect(try await model.findPeople("@be").map(\.handle) == [service == .mastodon ? "ben@m.example" : "ben.example"])
        #expect(setup.transport.requests.withLock { $0.last?.url?.query()?.contains("q=be") } == true)
    }

    // MARK: Polls

    @Test func sendsPolls() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        #expect(model.rules.maxPollOptions == 3)
        #expect(model.rules.pollDurations == [3600, 21_600, 43_200, 86_400])
        model.text = "Which?"
        model.poll = PollDraft()
        #expect(model.blocker == .pollIncomplete)
        model.poll?.options[0].text = " One "
        model.poll?.options[1].text = "One"
        #expect(model.blocker == .pollIncomplete, "twice the same")
        model.poll?.options[1].text = "Two and more"
        #expect(model.blocker == .pollAnswerTooLong(max: 10))
        model.poll?.options[1].text = "Two"
        model.poll?.options.append(.init())
        model.poll?.allowsSeveral = true
        model.addPicture(picture(70, 70))
        #expect(model.blocker == .pollWithPictures)
        model.removePicture(model.pictures[0].id)
        await model.send()
        let poll = try #require(try setup.body(setup.posts("/api/v1/statuses").first)["poll"] as? [String: Any])
        #expect(poll["options"] as? [String] == ["One", "Two"])
        #expect(poll["expires_in"] as? Int == 86_400)
        #expect(poll["multiple"] as? Bool == true)
    }

    @Test(arguments: [Service.bluesky, .pixelfed]) func pollsOnlyAtMastodon(service: Service) async throws {
        let setup = try await setUp(service), model = try setup.new()
        model.text = "x"
        if service == .pixelfed { model.addPicture(picture(70, 70)) }
        model.poll = PollDraft()
        #expect(model.blocker == .pollNotOffered)
        #expect(model.hasContent)
    }

    // MARK: Link previews

    private func page(_ image: Data? = nil) -> @Sendable (URLRequest) async throws -> HTTPAnswer? {
        { request in
            guard request.url!.host() == "news.example" else { return nil }
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil, "no credentials for strangers")
            if request.url!.path() == "/a.png" { return image.map { HTTPAnswer(status: 200, body: $0) } ?? HTTPAnswer(status: 404) }
            return HTTPAnswer(status: 200, headers: ["content-type": "text/html"], body: Data(#"<meta property="og:title" content="News"><meta property="og:image" content="/a.png">"#.utf8), url: request.url)
        }
    }

    @Test(arguments: [true, false]) func attachesTheCard(hasImage: Bool) async throws {
        let setup = try await setUp(.bluesky, page(hasImage ? picture(70, 70) : nil)), model = try setup.new()
        model.text = "Look: https://news.example/1."
        #expect(model.previewLink == "https://news.example/1")
        await model.send()
        #expect(setup.transport.requests.withLock { $0.count { $0.url!.path() == "/1" } } == 1)
        let record = try #require(try setup.body(setup.posts("/xrpc/com.atproto.repo.createRecord").first)["record"] as? [String: Any])
        let card = try #require((record["embed"] as? [String: Any])?["external"] as? [String: Any])
        #expect(card["uri"] as? String == "https://news.example/1")
        #expect(card["title"] as? String == "News")
        #expect((card["thumb"] != nil) == hasImage)
    }

    @Test func cardCanBeRemovedAndPicturesWin() async throws {
        let setup = try await setUp(.bluesky, page()), model = try setup.new()
        model.text = "https://news.example/1"
        await model.loadPreview()
        #expect(model.preview?.card.title == "News")
        model.addPicture(picture(70, 70))
        #expect(model.preview == nil)
        model.removePicture(model.pictures[0].id)
        #expect(model.preview != nil)
        model.removePreview()
        #expect(model.preview == nil)
        await model.send()
        let record = try #require(try setup.body(setup.posts("/xrpc/com.atproto.repo.createRecord").first)["record"] as? [String: Any])
        #expect(record["embed"] == nil)
    }

    @Test(arguments: [
        ("Look: https://news.example/1", "Look:"), ("https://news.example/1", ""), ("Above\nhttps://news.example/1\nBelow", "Above\nBelow"),
        ("See https://news.example/1 for more", nil), ("Look: https://news.example/1.", nil),
    ]) func cardReplacesTheLink(text: String, sent: String?) async throws {
        let setup = try await setUp(.bluesky, page()), model = try setup.new()
        model.text = text
        await model.loadPreview()
        await model.send()
        let record = try #require(try setup.body(setup.posts("/xrpc/com.atproto.repo.createRecord").first)["record"] as? [String: Any])
        #expect(record["text"] as? String == sent ?? text)
        #expect(((record["embed"] as? [String: Any])?["external"] as? [String: Any])?["uri"] as? String == "https://news.example/1")
    }

    @Test func aLinkStillBeingTypedStays() async throws {
        let setup = try await setUp(.bluesky, page()), model = try setup.new()
        for character in "Look: https://news.example/1" { model.text.append(character) }
        await model.loadPreview()
        #expect(model.preview != nil)
        #expect(model.text == "Look: https://news.example/1")
        model.text += " "
        #expect(model.text == "Look: ")
        #expect(model.preview != nil)
        model.text += "and more"
        #expect(model.preview != nil, "the card stays while writing on")
    }

    @Test func theLinkReturnsWithoutItsCard() async throws {
        let setup = try await setUp(.bluesky, page()), model = try setup.new()
        model.text = "Look: https://news.example/1"
        await model.loadPreview()
        #expect(model.text == "Look: ")
        #expect(model.hasContent)
        model.addPicture(picture(70, 70))
        #expect(model.text == "Look: https://news.example/1", "pictures leave no place for a card")
        model.removePicture(model.pictures[0].id)
        #expect(model.text == "Look: ")
        model.removePreview()
        #expect(model.text == "Look: https://news.example/1")
        #expect(model.preview == nil)
    }

    @Test func whoeverBringsTheLinkBackKeepsIt() async throws {
        let setup = try await setUp(.bluesky, page()), model = try setup.new()
        model.text = "Look: https://news.example/1"
        await model.loadPreview()
        model.text = "Look: https://news.example/1" // undo
        #expect(model.text == "Look: https://news.example/1")
        #expect(model.preview != nil)
    }

    @Test func mastodonMakesItsOwnCards() async throws {
        let setup = try await setUp(.mastodon, page(picture(70, 70))), model = try setup.new()
        model.text = "https://news.example/1"
        await model.loadPreview()
        #expect(model.preview?.card.title == "News", "shown while writing")
        #expect(!model.attachesCard)
        await model.send()
        let body = try setup.body(setup.posts("/api/v1/statuses").first)
        #expect(body["status"] as? String == "https://news.example/1", "Mastodon needs the link")
        #expect(setup.posts("/api/v2/media").isEmpty)
    }

    @Test func showsMastodonsCardOnceItIsMade() async throws {
        let asked = Mutex(0)
        let setup = try await setUp(.mastodon) { request in
            let post = Self.status("10").replacing(#""content":"x""#, with: #""content":"<a href=\"https://news.example/1\">news.example/1</a>""#)
            switch request.url!.path() {
            case "/api/v1/statuses": return ok(post)
            case "/api/v1/statuses/10":
                let count = asked.withLock { $0 += 1; return $0 }
                return ok(count < 2 ? post : post.dropLast() + #","card":{"url":"https://news.example/1","title":"News","description":""}}"#)
            default: return nil
            }
        }
        let model = try setup.new()
        model.text = "https://news.example/1"
        await model.send()
        await setup.composer.cardSearch?.value
        guard case .conversation(let page)? = setup.detail.page else { Issue.record("not shown"); return }
        #expect(page.target.copies[0].post.card?.title == "News")
    }

    // MARK: Replies

    @Test(arguments: [("public", Visibility.unlisted), ("unlisted", .unlisted), ("private", .followers), ("direct", .mentioned), ("strange", .mentioned)])
    func repliesAreNeverMorePublic(original: String, expected: Visibility) async throws {
        let setup = try await setUp(.mastodon, visibility: original), model = try setup.reply()
        #expect(model.visibility == expected)
        model.visibility = .everyone
        #expect(model.visibility == (original == "public" ? .everyone : model.visibilities.first))
        #expect(model.visibilities.allSatisfy { $0 >= (original == "public" ? .everyone : expected) })
    }

    @Test func replyAddressesPeopleAndTheRightPost() async throws {
        let setup = try await setUp(.mastodon, warning: "Topic"), model = try setup.reply()
        #expect(model.text == "@ben@m.example @zoe@far.example ", "without oneself")
        #expect(model.warning == "Topic")
        #expect(!model.hasContent, "nothing written yet")
        model.text += "Hi"
        #expect(model.hasContent)
        await model.send()
        let body = try setup.body(setup.posts("/api/v1/statuses").first)
        #expect(body["in_reply_to_id"] as? String == "3")
        #expect(body["status"] as? String == "@ben @zoe@far.example Hi")
        #expect(setup.detail.rootPostID == "https://m.example/3")
    }

    @Test func namesTheReadersOfAPrivateReply() async throws {
        let setup = try await setUp(.mastodon, visibility: "direct"), model = try setup.reply()
        #expect(setup.copy.post.isPrivate)
        #expect(model.privateReaders == ["@ben@m.example", "@zoe@far.example"])
        model.text += "Hi @me @kim, see https://x.example/@ann #sea"
        #expect(model.privateReaders == ["@ben@m.example", "@zoe@far.example", "@kim"], "whoever is mentioned can read it, too")
        model.text = "@ben@m.example Hi"
        await model.send()
        #expect(try setup.body(setup.posts("/api/v1/statuses").first)["visibility"] as? String == "direct")
    }

    @Test func aPrivatePostWithoutMentionsReachesNobody() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        #expect(model.privateReaders == nil, "not private yet")
        model.visibility = .mentioned
        model.text = "Note to myself"
        #expect(model.privateReaders == [])
    }

    @Test func directPostCannotBeAnsweredAtPixelfed() async throws {
        let setup = try await setUp(.pixelfed, visibility: "direct"), model = try setup.reply()
        model.text = "x"
        #expect(model.blocker == .replyNotAllowed)
    }

    // MARK: Bluesky and Eurosky

    @Test func atProtoReplyNamesParentAndRoot() async throws {
        let setup = try await setUp(.bluesky), model = try setup.reply()
        #expect(model.text.isEmpty)
        #expect(model.visibilities.isEmpty)
        model.text = "Hé @ben.example @nobody.example"
        model.addPicture(picture(80, 40))
        model.setAltText("Alt", for: model.pictures[0].id)
        await model.send()
        #expect(model.problem == nil)
        let body = try setup.body(setup.posts("/xrpc/com.atproto.repo.createRecord").first), record = try #require(body["record"] as? [String: Any])
        #expect(body["repo"] as? String == did)
        #expect((body["rkey"] as? String)?.count == 13)
        let reply = try #require(record["reply"] as? [String: [String: String]])
        #expect(reply["root"] == ["uri": "at://root", "cid": "cid-root"])
        #expect(reply["parent"] == ["uri": "at://did:plc:x/app.bsky.feed.post/p", "cid": "cid-p"])
        let facets = try #require(record["facets"] as? [[String: Any]])
        #expect(facets.count == 1, "unknown people stay plain text")
        #expect(facets[0]["index"] as? [String: Int] == ["byteStart": 4, "byteEnd": 16])
        let image = try #require(((record["embed"] as? [String: Any])?["images"] as? [[String: Any]])?.first)
        #expect(image["alt"] as? String == "Alt")
        #expect(image["aspectRatio"] as? [String: Int] == ["width": 80, "height": 40])
        #expect(((image["image"] as? [String: Any])?["ref"] as? [String: String]) == ["$link": "bafy"])
    }

    @Test(arguments: [(200, 1), (400, 2)]) func atProtoLooksBeforeRepeating(status: Int, writes: Int) async throws {
        let count = Mutex(0)
        let setup = try await setUp(.eurosky) { request in
            switch request.url!.path() {
            case "/xrpc/com.atproto.repo.createRecord": if count.withLock({ $0 += 1; return $0 }) == 1 { throw AccountError.noConnection }; return nil
            case "/xrpc/com.atproto.repo.getRecord": return HTTPAnswer(status: status, body: Data("{}".utf8))
            default: return nil
            }
        }
        let model = try setup.new()
        model.text = "x"
        await model.send()
        #expect(model.problem == .unclear)
        await model.send()
        #expect(model.problem == nil)
        #expect(setup.composer.current == nil)
        let keys = try setup.posts("/xrpc/com.atproto.repo.createRecord").map { try setup.body($0)["rkey"] as? String }
        #expect(keys.count == writes)
        #expect(Set(keys).count == 1)
    }

    // MARK: Settings of the account (A33)

    @Test func theAccountDecidesUnlessSomebodyChooses() async throws {
        let setup = try await setUp(.mastodon) { request in
            request.url!.path() == "/api/v1/preferences" ? ok(#"{"posting:default:visibility":"public","posting:default:sensitive":true,"posting:default:language":"fr","posting:default:quote_policy":"followers"}"#) : nil
        }
        let model = try setup.new()
        #expect(model.language == "fr", "nothing written yet")
        model.text = "Der Hafen liegt heute ganz ruhig im Nebel."
        model.addPicture(picture(70, 70))
        #expect((model.language, model.hidesPictures, model.quotes) == ("de", true, .followers))
        await model.send()
        let first = try setup.body(setup.posts("/api/v1/statuses").last)
        #expect(first["language"] as? String == "de")
        #expect(first["sensitive"] as? Bool == true)
        #expect(first["spoiler_text"] == nil)
        #expect(first["quote_approval_policy"] as? String == "followers")

        let other = try setup.new()
        other.addPicture(picture(70, 70))
        (other.language, other.hidesPictures, other.quotes) = ("it", false, .nobody)
        other.text = "Der Hafen liegt heute ganz ruhig im Nebel."
        #expect(other.language == "it", "typing does not change a choice")
        await other.send()
        let second = try setup.body(setup.posts("/api/v1/statuses").last)
        #expect(second["language"] as? String == "it")
        #expect(second["sensitive"] as? Bool == false)
        #expect(second["quote_approval_policy"] as? String == "nobody")
    }

    @Test func aServerThatSaysNothingDecidesItself() async throws {
        let setup = try await setUp(.mastodon), model = try setup.new()
        model.text = "x"
        model.addPicture(picture(70, 70))
        #expect(model.quoteRules.isEmpty)
        await model.send()
        let body = try setup.body(setup.posts("/api/v1/statuses").last)
        #expect(body["sensitive"] == nil)
        #expect(body["quote_approval_policy"] == nil)
    }

    @Test func shortTextsUseTheLanguageOfThePostBefore() async throws {
        let setup = try await setUp(.bluesky), model = try setup.new()
        setup.composer.systemLanguage = "en"
        model.text = "Ok"
        #expect(model.language == "en")
        model.language = "da"
        await model.send()
        #expect(try setup.new().language == "da")
        setup.composer.lastLanguage = nil
        #expect(setup.composer.current?.language == "en")
    }

    @Test func keepsTheExactLanguageOfTheAccount() async throws {
        let setup = try await setUp(.mastodon) { $0.url!.path() == "/api/v1/preferences" ? ok(#"{"posting:default:language":"zh-TW"}"#) : nil }, model = try setup.new()
        model.text = "今天港口非常安靜，船隻都在霧中等待著出發的時刻到來，大家都在碼頭上聊天。"
        #expect(model.language == "zh-TW")
    }

    @Test func rulesGoOutTogetherWithThePost() async throws {
        let setup = try await setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getPreferences": ok(#"{"preferences":[{"$type":"app.bsky.actor.defs#postInteractionSettingsPref","threadgateAllowRules":[{"$type":"app.bsky.feed.threadgate#followerRule"},{"$type":"app.bsky.feed.threadgate#listRule","list":"at://l/1"}],"postgateEmbeddingRules":[{"$type":"app.bsky.feed.postgate#disableRule"}]}]}"#)
            case "/xrpc/com.atproto.repo.applyWrites": ok("{}")
            default: nil
            }
        }
        let model = try setup.new()
        model.text = "x"
        #expect(model.accountReplies == model.replies)
        #expect(model.quotes == .nobody)
        await model.send()
        #expect(model.problem == nil)
        #expect(setup.posts("/xrpc/com.atproto.repo.createRecord").isEmpty)
        let writes = try #require(try setup.body(setup.posts("/xrpc/com.atproto.repo.applyWrites").first)["writes"] as? [[String: Any]])
        #expect(writes.map { $0["collection"] as? String } == ["app.bsky.feed.post", "app.bsky.feed.threadgate", "app.bsky.feed.postgate"])
        #expect(Set(writes.map { $0["rkey"] as? String }).count == 1)
        let key = try #require(writes[0]["rkey"] as? String), values = writes.map { $0["value"] as? [String: Any] }
        #expect(values[1]?["post"] as? String == "at://\(did)/app.bsky.feed.post/\(key)")
        #expect(values[1]?["allow"] as? [[String: String]] == [["$type": "app.bsky.feed.threadgate#followerRule"], ["$type": "app.bsky.feed.threadgate#listRule", "list": "at://l/1"]])
        #expect(values[2]?["embeddingRules"] as? [[String: String]] == [["$type": "app.bsky.feed.postgate#disableRule"]])

        let open = try setup.new()
        (open.text, open.replies, open.quotes) = ("y", .everyone, .everyone)
        await open.send()
        #expect(setup.posts("/xrpc/com.atproto.repo.createRecord").count == 1, "no rules needed")
    }

    @Test func nobodyMayAnswerIsAnEmptyList() async throws {
        let setup = try await setUp(.bluesky) { $0.url!.path().hasSuffix("applyWrites") ? ok("{}") : nil }, model = try setup.new()
        (model.text, model.replies) = ("x", .nobody)
        await model.send()
        let writes = try #require(try setup.body(setup.posts("/xrpc/com.atproto.repo.applyWrites").first)["writes"] as? [[String: Any]])
        #expect(((writes[1]["value"] as? [String: Any])?["allow"] as? [Any])?.isEmpty == true)
    }

    @Test(arguments: [Service.mastodon, .bluesky]) func sendsNothingWhileTheSettingsAreUnknown(service: Service) async throws {
        let isBroken = Mutex(true)
        let setup = try await setUp(service) { request in
            if request.url!.path().lowercased().hasSuffix("preferences"), isBroken.withLock({ $0 }) { throw AccountError.noConnection }
            return nil
        }
        let model = try setup.new()
        model.text = "x"
        await model.send()
        #expect(model.problem == .notSent(.noConnection))
        #expect(setup.transport.requests.withLock { $0.allSatisfy { $0.httpMethod != "POST" } })
        isBroken.withLock { $0 = false }
        await model.send()
        #expect(setup.composer.current == nil)
    }

    @Test func blueskyLimits() async throws {
        let setup = try await setUp(.bluesky), model = try setup.new()
        model.text = String(repeating: "é", count: 301)
        #expect(model.blocker == .tooLong(by: 1))
        model.text = String(repeating: "👩‍👩‍👧", count: 200)
        #expect(model.blocker == .tooLong(by: 200 * 18 - 3000), "too many bytes")
    }
}
