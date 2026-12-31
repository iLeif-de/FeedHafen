import Foundation
@testable import SocialCore
import Testing

struct ShownTextTests {
    @Test(arguments: [
        ("Look <a href='https://w.example/a'>w.example/a</a>", "https://w.example/a", "Look"),
        ("<a href='https://w.example/a'>https://w.example/a</a>", "https://w.example/a", ""),
        ("Look <a href='https://www.w.example/a?x=1'>w.example/a…</a>", "https://w.example/a", "Look"),
        ("<p>One</p><p><a href='https://w.example/a'>w.example/a</a></p><p><a href='https://m.example/tags/sea'>#sea</a></p>", "https://w.example/a", "One\n\n#sea"),
        ("See <a href='https://w.example/a'>w.example/a</a> for more", "https://w.example/a", nil),
        ("Read <a href='https://w.example/a'>this</a>", "https://w.example/a", nil),
        ("Look <a href='https://short.example/a'>short.example/a</a>", "https://w.example/a", nil),
        ("<a href='https://w.example/a'>w.example/a</a> <a href='https://w.example/b'>w.example/b</a>", "https://w.example/c", nil),
        ("Ask <a href='https://w.example/@ann'>@ann</a>", "https://w.example/@ann", nil),
    ]) func hidesWhatTheCardRepeats(html: String, card: String, shown: String?) {
        let text = HTMLText.parse(html)
        var post = Post(id: "1", reference: .remote, author: Author(id: "a", name: "A", handle: "a"), createdAt: .now, text: text, visibility: .everyone)
        #expect(post.shownText == text, "without a card everything stays")
        post.card = LinkCard(url: URL(string: card)!, title: "T", summary: "")
        #expect(String(post.shownText.characters) == shown ?? String(text.characters))
        #expect(post.text == text)
    }
}

/// What goes to the translator (A26).
@Suite struct TranslatableTests {
    private func post(_ text: AttributedString, warning: String? = nil) -> Post {
        var post = Post(id: "1", reference: .remote, author: Author(id: "a", name: "A", handle: "a"), createdAt: .now, text: text, visibility: .everyone)
        post.contentWarning = warning
        return post
    }

    private func link(_ shown: String, _ address: String) -> AttributedString {
        var text = AttributedString(shown)
        text.link = URL(string: address)
        return text
    }

    @Test func textIsHandedOverWithWholeAddresses() {
        let text = AttributedString("Read this: ") + link("news.example/ha…", "https://news.example/harbor")
        #expect(post(text).translatable == "Read this: https://news.example/harbor")
    }

    @Test func warningComesFirst() {
        #expect(post("The end is sad.\n", warning: "Spoiler").translatable == "Spoiler\n\nThe end is sad.")
        #expect(post("", warning: "Spoiler").translatable == "Spoiler")
    }

    @Test func withoutWordsThereIsNothingToTranslate() {
        #expect(post("").translatable == nil)
        #expect(post(" 🎉 \n").translatable == nil)
        #expect(post(link("news.example", "https://news.example") + AttributedString(" ") + link("#harbor", "https://a.example/tags/harbor")).translatable == nil)
        #expect(post("", warning: "").translatable == nil)
    }

    @Test func quotedPostHasItsOwnText() {
        var quoted = QuotedPost(id: "2", author: Author(id: "b", name: "B", handle: "b"), createdAt: .now, text: "Bonjour", webURL: nil)
        #expect(quoted.translatable == "Bonjour")
        quoted.contentWarning = "Attention"
        #expect(quoted.translatable == "Attention\n\nBonjour")
        quoted = QuotedPost(id: "2", author: quoted.author, createdAt: .now, text: "", webURL: nil)
        #expect(quoted.translatable == nil)
    }
}
