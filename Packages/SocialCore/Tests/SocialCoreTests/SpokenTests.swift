import Foundation
@testable import SocialCore
import Testing

/// Reading aloud (A32).
struct SpokenTests {
    private let words = SpokenWords(link: "LINK", sensitive: "COVERED", poll: "POLL", unavailable: "GONE", media: { "\($0.rawValue) \($1)" }, quote: { "QUOTE \($0)" })
    private let german = "Heute war ich am Hafen und habe den Schiffen lange zugesehen."
    private let english = "Today I went to the harbor and watched the ships for a long time."

    private func post(_ text: AttributedString, language: String? = nil) -> Post {
        var post = Post(id: "1", reference: .remote, author: Author(id: "a", name: "Ann", handle: "ann@m.example"), createdAt: .now, text: text, visibility: .everyone)
        post.language = language
        return post
    }

    private func said(_ post: Post, open: Set<Covered> = []) -> [String] { post.spoken(words, isOpen: open.contains).map(\.text) }

    @Test func wholePostInReadingOrder() {
        var post = post(AttributedString(german))
        post.media = [Media(kind: .image, altText: english), Media(kind: .video)]
        post.poll = Poll(id: "p", options: [.init(title: "Ja"), .init(title: "Nein")], allowsSeveral: false, hasEnded: false, hasVoted: false, ownVotes: [], votes: 0)
        post.card = LinkCard(url: URL(string: "https://w.example")!, title: "Title", summary: "")
        var inner = self.post(AttributedString(english))
        inner.author.name = "Bob"
        post.quote = .post(inner.quoted)
        let pieces = post.spoken(words) { _ in false }
        #expect(pieces.map(\.text) == ["Ann", german, "image true", english, "video false", "POLL", "Ja.\nNein", "LINK", "Title", "QUOTE Bob", english])
        #expect(pieces[1].language == "de" && pieces[3].language == "en" && pieces.last?.language == "en", "each part in its own language")
        #expect(pieces[0].language == nil && pieces[9].language == nil)
        post.quote = .unavailable
        #expect(said(post).last == "GONE")
    }

    @Test func foldedPartsAreNotRead() {
        var post = post("Secret")
        post.media = [Media(kind: .image, altText: "Alt")]
        post.isSensitive = true
        #expect(said(post) == ["Ann", "Secret", "COVERED"])
        #expect(said(post, open: [.media("1")]) == ["Ann", "Secret", "image true", "Alt"])
        post.contentWarning = "Spoiler"
        #expect(said(post) == ["Ann", "Spoiler"])
        #expect(said(post, open: [.media("1")]) == ["Ann", "Spoiler"])
        #expect(said(post, open: [.warning("1")]) == ["Ann", "Spoiler", "Secret", "image true", "Alt"], "opening the warning also shows the media")

        var outer = self.post("Look")
        outer.quote = .post(post.quoted)
        #expect(said(outer) == ["Ann", "Look", "QUOTE Ann", "Spoiler"])
    }

    @Test func addressesAndServersAreLeftOut() {
        let text = HTMLText.parse("<p>Hi <a href='https://m.example/@bob'>@bob@m.example</a>, see <a href='https://w.example/a/b'>w.example/a/b</a> and <a href='https://w.example/c'>this page</a> <a href='https://m.example/tags/sea'>#sea</a> https://x.example/y</p>")
        #expect(text.spoken(words, stated: nil).map(\.text) == ["Hi bob, see LINK and this page sea LINK"])
        #expect(AttributedString.linkSpoken("@ann.bsky.example", words) == "ann")
        #expect(AttributedString("  \n").spoken(words, stated: "de").isEmpty)
    }

    @Test func textDecidesUnlessItIsTooShort() {
        #expect(SpokenLanguage.detect(german, stated: "en") == "de", "stated wrongly")
        #expect(SpokenLanguage.detect("Moin!", stated: "de") == "de")
        #expect(SpokenLanguage.detect("Moin!", stated: "fr") == "fr")
        #expect(SpokenLanguage.detect("12:30", stated: nil) == nil)
        #expect(SpokenLanguage.detect("12:30", stated: "") == nil)
        #expect(SpokenLanguage.detect("12:30", stated: "und") == nil)
        // Hashtags must not decide.
        var text = AttributedString("Oh ja ")
        for name in ["#beautiful", "#weather", "#in", "#the", "#morning", "#with", "#friends", "#and", "#their", "#wonderful", "#children", "#should", "#remember", "#everything"] {
            var tag = AttributedString(name)
            tag.link = URL(string: "https://m.example/tags/x")
            text += tag + " "
        }
        let piece = text.spoken(words, stated: "de").first
        #expect(piece?.language == "de")
        #expect(SpokenLanguage.detect(piece?.text ?? "", stated: "de") == "en", "they would have")
    }

    @Test func findsTheBestVoiceLanguage() {
        let voices = ["de-AT", "de-DE", "en-AU", "en-GB", "en-US", "nb-NO", "zh-CN", "zh-TW"]
        func match(_ language: String, _ preferred: String...) -> String? { SpokenLanguage.match(language, among: voices, preferred: preferred) }
        #expect(match("de") == "de-DE")
        #expect(match("de", "de-AT") == "de-AT", "the region of the person")
        #expect(match("en", "de-DE", "en-GB") == "en-GB")
        #expect(match("en", "de-DE") == "en-US")
        #expect(match("en-AU", "en-GB") == "en-AU")
        #expect(match("zh-Hant") == "zh-TW")
        #expect(match("zh-Hans") == "zh-CN")
        #expect(match("zh-Hant", "zh-Hans-CN") == "zh-TW", "the writing counts more than the region")
        #expect(match("no") == "nb-NO")
        #expect(match("tlh") == nil)
        #expect(SpokenLanguage.base("de-AT") == "de")
    }

    @Test func servicesStateTheLanguage() throws {
        let mastodon = #"[{"id":"1","uri":"https://m.example/1","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"ann"},"content":"x","language":"de","quote":{"state":"accepted","quoted_status":{"id":"2","created_at":"2026-01-01T00:00:00Z","account":{"id":"1","acct":"ann"},"content":"y","language":"fr"}}}]"#
        let first = try #require(try MastodonMapping(host: "m.example").timeline(from: Data(mastodon.utf8)).entries.first).post
        #expect(first.language == "de")
        guard case .post(let quoted)? = first.quote else { Issue.record("no quote"); return }
        #expect(quoted.language == "fr")
        #expect(first.quoted.language == "de")

        func atProto(_ langs: String) throws -> String? {
            let feed = #"{"feed":[{"post":{"uri":"at://d/app.bsky.feed.post/1","cid":"c","author":{"did":"d","handle":"ann.example"},"record":{"text":"x","createdAt":"2026-01-01T00:00:00Z","langs":\#(langs)},"indexedAt":"2026-01-01T00:00:00Z"}}]}"#
            return try #require(try ATProtoMapping().timeline(from: Data(feed.utf8)).entries.first).post.language
        }
        #expect(try atProto(#"["en-GB"]"#) == "en-GB")
        #expect(try atProto(#"["en","de"]"#) == nil, "mixed, so the text decides")
        #expect(try atProto("[]") == nil)
        #expect(try atProto("7") == nil)
    }
}
