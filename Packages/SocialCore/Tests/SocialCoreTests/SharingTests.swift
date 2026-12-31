import Foundation
import Testing
@testable import SocialCore

/// Drafts from the share menu of other apps (A30).
@MainActor struct SharingTests {
    private let folder = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/shared")
    private var inbox: SharedInbox { SharedInbox(folder: folder) }

    private func composer(accounts count: Int = 1) throws -> (Composer, AccountStore) {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let secrets = MemoryCredentials()
        let accounts = (0..<count).map { Account(id: "a\($0)", service: .mastodon, server: URL(string: "https://a.example")!, handle: "me@a.example", name: "Me") }
        try JSONEncoder().encode(accounts).write(to: file)
        for account in accounts { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport { request in
            request.url!.path() == "/api/v1/statuses" ? HTTPAnswer(status: 200, body: Data(#"{"id":"1","uri":"https://a.example/1","created_at":"2026-12-27T10:00:00Z","visibility":"public","content":"x","account":{"id":"1","username":"me","acct":"me","display_name":"Me"}}"#.utf8)) : HTTPAnswer(status: 404)
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        let composer = Composer(accounts: store, detail: detail, reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false))
        composer.pollDelay = .milliseconds(1)
        composer.inbox = inbox
        return (composer, store)
    }

    @Test(arguments: [
        (SharedContent(link: URL(string: "https://w.example/a")), "https://w.example/a"),
        (SharedContent(text: " Shopping\nMilk \n"), "Shopping\nMilk"),
        (SharedContent(link: URL(string: "https://w.example/a"), selection: " A lighthouse "), "“A lighthouse”\n\nhttps://w.example/a"),
        (SharedContent(link: URL(string: "https://w.example/a"), selection: " \n"), "https://w.example/a"),
        (SharedContent(text: "Title", link: URL(string: "https://w.example/a")), "Title\n\nhttps://w.example/a"),
        (SharedContent(text: "See https://w.example/a", link: URL(string: "https://w.example/a")), "See https://w.example/a"),
        (SharedContent(text: "Note", link: URL(string: "file:///private/note.txt")), "Note"),
        (SharedContent(link: URL(string: "file:///private/note.txt")), nil),
        (SharedContent(text: " "), nil), (SharedContent(), nil),
    ] as [(SharedContent, String?)])
    func draftOfWhatArrives(content: SharedContent, draft: String?) { #expect(content.draft(quotes: ("“", "”")) == draft) }

    @Test func oldestFirstAndBrokenFilesDoNotBlock() throws {
        #expect(inbox.next() == nil, "no folder yet")
        // These numbers no longer fit into 32 bits, and their lower halves sort the other way round.
        try inbox.add("Third", at: Date(timeIntervalSince1970: 1_798_000_000))
        try inbox.add("Second", at: Date(timeIntervalSince1970: 1_797_000_000))
        try inbox.add("First", at: Date(timeIntervalSince1970: 1_794_000_000))
        try Data("{".utf8).write(to: folder.appending(path: "0.json"))
        for text in ["First", "Second", "Third"] {
            let item = try #require(inbox.next())
            #expect(item.text == text)
            inbox.remove(item)
        }
        #expect(inbox.next() == nil)
    }

    @Test func opensOneAfterTheOther() throws {
        let (composer, _) = try composer()
        composer.openShared()
        #expect(composer.current == nil)
        try inbox.add("First", at: .now.addingTimeInterval(-5))
        try inbox.add("Second")
        composer.openShared()
        #expect(composer.current?.text == "First")
        #expect(composer.current?.hasContent == true, "asks before throwing it away")
        composer.current?.text = "First, changed"
        composer.openShared()
        #expect(composer.current?.text == "First, changed")
        #expect(inbox.next()?.text == "First", "comes back if the app ends now")
        composer.close()
        #expect(inbox.next()?.text == "Second")
        composer.openShared()
        #expect(composer.current?.text == "Second")
        composer.close()
        #expect(inbox.next() == nil)
    }

    @Test func waitsForAnotherPostAndForAnAccount() throws {
        let (composer, _) = try composer()
        composer.startNew(text: "Mine")
        try inbox.add("Shared")
        composer.openShared()
        #expect(composer.current?.text == "Mine")
        composer.close()
        #expect(inbox.next()?.text == "Shared", "closing another post keeps it")
        let (nobody, _) = try self.composer(accounts: 0)
        nobody.openShared()
        #expect(nobody.current == nil)
        #expect(inbox.next()?.text == "Shared")
    }

    @Test func sendingRemovesIt() async throws {
        let (composer, _) = try composer()
        try inbox.add("Shared")
        composer.openShared()
        await composer.current?.send()
        #expect(composer.current == nil)
        #expect(inbox.next() == nil)
    }
}
