import Foundation
@testable import SocialCore
import Synchronization
import Testing

@MainActor struct CardMakerTests {
    private let account = Account(id: "a", service: .mastodon, server: URL(string: "https://a.example")!, handle: "me@a.example", name: "Me")

    private func post(_ html: String) -> Post {
        Post(id: "1", reference: .remote, author: Author(id: "b", name: "B", handle: "b"), createdAt: .now, text: HTMLText.parse(html), visibility: .everyone)
    }
    private var linked: Post { post("<a href='https://a.example/@ann'>@ann</a> <a href='https://news.example/1'>news.example/1</a>") }

    private func setUp(version: String = "WordPress/7.2, EMA/1.7.0", file: URL? = nil, now: @escaping () -> Date = Date.init, isDown: Bool = false) throws -> (CardMaker, AccountSession, FakeTransport) {
        let transport = FakeTransport { request in
            if request.url!.host() == "a.example" { return isDown ? HTTPAnswer(status: 500) : ok(#"{"version":"\#(version)"}"#) }
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil, "no credentials for strangers")
            guard request.url!.path() == "/1" else { return HTTPAnswer(status: 404) }
            return HTTPAnswer(status: 200, headers: ["content-type": "text/html"], body: Data(#"<meta property="og:title" content="News"><meta property="og:image" content="/a.png">"#.utf8), url: request.url)
        }
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: account.id)
        return (CardMaker(transport: transport, file: file, now: now), AccountSession(account: account, store: secrets, transport: transport) {}, transport)
    }

    @Test func makesTheCardWhereTheServerDoesNot() async throws {
        let (maker, session, transport) = try setUp()
        #expect(maker.known(linked, account) == nil)
        async let first = maker.card(for: linked, account, session), second = maker.card(for: linked, account, session)
        let cards = await [first, second]
        #expect(cards.map(\.?.title) == ["News", "News"])
        #expect(cards[0]?.imageURL?.absoluteString == "https://news.example/a.png")
        #expect(transport.paths.sorted() == ["/1", "/api/v1/instance"], "each only once, and not the picture")
        #expect(maker.known(linked, account)?.title == "News")
    }

    @Test(arguments: ["4.4.0", "4.4.0+glitch", "2.7.2 (compatible; Pleroma 2.6)"]) func opensNoPagesForOtherServers(version: String) async throws {
        let (maker, session, transport) = try setUp(version: version)
        #expect(await maker.card(for: linked, account, session) == nil)
        #expect(await maker.card(for: linked, account, session) == nil)
        #expect(transport.paths == ["/api/v1/instance"])
    }

    @Test func opensNoPagesIfTheServerIsUnknown() async throws {
        let (maker, session, transport) = try setUp(isDown: true)
        #expect(await maker.card(for: linked, account, session) == nil)
        #expect(!transport.paths.contains("/1"))
    }

    @Test func leavesOtherPostsAlone() async throws {
        let (maker, session, transport) = try setUp()
        var pictured = linked, carded = linked
        pictured.media = [Media(kind: .image, url: URL(string: "https://a.example/1.jpg"))]
        carded.card = LinkCard(url: URL(string: "https://news.example/1")!, title: "T", summary: "")
        for post in [pictured, carded, post("no link <a href='https://a.example/tags/x'>#x</a>"), post("<a href='https://router.local/1'>router.local/1</a>")] {
            #expect(await maker.card(for: post, account, session) == nil)
        }
        #expect(transport.requests.withLock { $0.isEmpty })
    }

    @Test func remembersCardsForAMonth() async throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/cards.json"), clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let (maker, session, _) = try setUp(file: file, now: { clock.withLock { $0 } })
        _ = await maker.card(for: linked, account, session)
        #expect(try setUp(file: file, now: { clock.withLock { $0 } }).0.known(linked, account)?.title == "News")
        clock.withLock { $0 += 31 * 86_400 }
        #expect(try setUp(file: file, now: { clock.withLock { $0 } }).0.known(linked, account) == nil)
    }
}
