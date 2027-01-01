import Foundation
@testable import SocialCore
import Synchronization
import Testing

/// What is set at the service holds in the app, too (A33, D-057).
@MainActor struct PreferencesTests {
    private func mastodon(_ json: String) throws -> AccountPreferences { try #require(AccountPreferences.mastodon(Data(json.utf8))) }
    private func bluesky(_ items: String) throws -> AccountPreferences { try #require(AccountPreferences.atProto(Data("{\"preferences\":[\(items)]}".utf8))) }

    @Test func readsMastodon() throws {
        let full = try mastodon(#"{"posting:default:visibility":"private","posting:default:sensitive":false,"posting:default:language":null,"posting:default:quote_policy":"nobody","reading:expand:media":"show_all","reading:expand:spoilers":true}"#)
        #expect(full.visibility == .followers)
        #expect(full.hidesPictures == false)
        #expect(full.language == nil)
        #expect(full.quotes == .nobody)
        #expect(!full.covers(nil))
        for media in ["default", "hide_all"] { #expect(try mastodon("{\"reading:expand:media\":\"\(media)\"}").covers(nil)) }
        #expect(try mastodon(#"{"posting:default:visibility":7,"posting:default:quote_policy":"new"}"#) == AccountPreferences())
        #expect(AccountPreferences.mastodon(Data("<html>".utf8)) == nil)
    }

    @Test func missingRulesMeanEveryoneAndEmptyOnesNobody() throws {
        func replies(_ rules: String) throws -> ReplyRule { try bluesky("{\"$type\":\"app.bsky.actor.defs#postInteractionSettingsPref\"\(rules)}").replies }
        #expect(try replies("") == .everyone)
        #expect(try replies(#","threadgateAllowRules":[]"#) == .nobody)
        #expect(try replies(##","threadgateAllowRules":[{"$type":"app.bsky.feed.threadgate#mentionRule"},{"$type":"app.bsky.feed.threadgate#followingRule"}]"##) == .only([.mentioned, .following]))
        #expect(try replies(##","threadgateAllowRules":[{"$type":"app.bsky.feed.threadgate#laterRule"},{"broken":1}]"##) == .nobody, "never more people than chosen")
        #expect(try bluesky("").quotes == .everyone)
    }

    @Test func labelsDecideWhatIsCovered() throws {
        func label(_ name: String, _ choice: String, _ more: String = "") -> String { ##"{"$type":"app.bsky.actor.defs#contentLabelPref","label":"\##(name)","visibility":"\##(choice)"\##(more)}"## }
        let adult = ##"{"$type":"app.bsky.actor.defs#adultContentPref","enabled":true}"##
        let choice = try bluesky([adult, label("porn", "ignore"), label("graphic-media", "warn"), label("nudity", "show"), label("sexual", "ignore", #","labelerDid":"did:plc:l""#)].joined(separator: ","))
        #expect(!choice.covers(["porn"]))
        #expect(!choice.covers(["nudity", "porn"]))
        #expect(choice.covers(["porn", "graphic-media"]), "the strictest label counts")
        #expect(choice.covers(["sexual"]), "chosen for one labeler only")
        #expect(choice.covers(["!warn"]))
        #expect(choice.covers(nil))
        #expect(try bluesky(label("porn", "ignore")).covers(["porn"]), "adult content is off")
        #expect(try !bluesky(label("graphic-media", "ignore") + "," + adult).covers(["gore"]), "older name")
    }

    @Test func cautionWinsBetweenAccounts() async throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/preferences.json")
        let (store, _, _) = try setUp(file) { _ in ok(#"{"reading:expand:media":"show_all"}"#) }
        var post = Post(id: "1", reference: .remote, author: Author(id: "a", name: "A", handle: "a"), createdAt: .now, text: "x", visibility: .everyone)
        #expect(!store.coversMedia(of: post, for: ["m"]))
        post.isSensitive = true
        #expect(store.coversMedia(of: post, for: ["m"]), "not known yet")
        await store.refreshPreferences()
        #expect(!store.coversMedia(of: post, for: ["m"]))
        #expect(!store.coversMedia(of: post.quoted, for: ["m"]))
        #expect(store.coversMedia(of: post, for: ["m", "other"]))
        #expect(store.coversMedia(of: post, for: []))
    }

    @Test func labelsReachThePostAndItsQuote() throws {
        func decode(_ labels: String) throws -> Post {
            ATProtoMapping().post(try JSONDecoder().decode(ATProtoPostView.self, from: Data(##"{"uri":"at://did:plc:x/app.bsky.feed.post/1","cid":"c","author":{"did":"did:plc:x","handle":"x.example"},"record":{"text":"x"},"indexedAt":"2026-01-01T00:00:00Z","labels":[\##(labels)]}"##.utf8)))
        }
        let post = try decode(#"{"val":"nudity"},{"val":"porn","neg":true},{"val":"other"}"#)
        #expect(post.warningLabels == ["nudity"])
        #expect(post.isSensitive && post.quoted.warningLabels == ["nudity"])
        #expect(try !decode(#"{"val":"other"}"#).isSensitive)
    }

    private func setUp(_ file: URL, _ handler: @escaping FakeTransport.Handler) throws -> (store: AccountStore, transport: FakeTransport, account: Account) {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let account = Account(id: "m", service: .mastodon, server: URL(string: "https://m.example")!, handle: "me@m.example", name: "Me")
        try JSONEncoder().encode([account]).write(to: folder.appending(path: "accounts.json"))
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: "m")
        let transport = FakeTransport(handler)
        return (AccountStore(file: folder.appending(path: "accounts.json"), credentials: secrets, transport: transport, preferencesFile: file), transport, account)
    }

    @Test func asksSeldomAndRemembers() async throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/preferences.json")
        let language = Mutex("de")
        let (store, transport, account) = try setUp(file) { _ in
            guard let value = language.withLock({ $0.isEmpty ? nil : $0 }) else { throw AccountError.noConnection }
            return ok("{\"posting:default:language\":\"\(value)\"}")
        }
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        store.preferences.now = { time }
        await store.refreshPreferences()
        language.withLock { $0 = "fr" }
        time += 14 * 60
        await store.refreshPreferences()
        #expect(store.preferences["m"]?.language == "de")
        #expect(transport.paths.count == 1)
        time += 2 * 60
        await store.refreshPreferences()
        #expect(store.preferences["m"]?.language == "fr")
        language.withLock { $0 = "" }
        time += 16 * 60
        await store.refreshPreferences()
        #expect(store.preferences["m"]?.language == "fr", "the last known ones hold without a network")

        let (later, silent, _) = try setUp(file) { _ in throw AccountError.noConnection }
        #expect(later.preferences["m"]?.language == "fr", "also after a new start")
        #expect(try await later.preferences.need(account, later.session(for: account)).language == "fr")
        #expect(silent.paths.isEmpty)
        _ = try await later.remove(account)
        #expect(later.preferences["m"] == nil)
        #expect(try JSONDecoder().decode([String: AccountPreferences].self, from: Data(contentsOf: file)).isEmpty)
    }

    @Test(arguments: [(404, true), (403, false), (503, false)]) func serversWithoutSettings(status: Int, isFine: Bool) async throws {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/preferences.json")
        let (store, _, account) = try setUp(file) { _ in HTTPAnswer(status: status) }
        let result = try? await store.preferences.need(account, store.session(for: account))
        #expect(result == (isFine ? AccountPreferences() : nil))
    }
}
