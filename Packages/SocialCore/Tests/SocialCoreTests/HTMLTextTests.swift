import Foundation
@testable import SocialCore
import Testing

struct HTMLTextTests {
    @Test(arguments: [
        ("<p>One</p><p>Two</p>", "One\n\nTwo"),
        ("<p>One<br>Two<br/>Three</p>", "One\nTwo\nThree"),
        ("<p>a &lt;b&gt; &amp;amp; &#39;c&#x27; &unknown;</p>", "a <b> &amp; 'c' &unknown;"),
        ("I <3 this & that", "I <3 this & that"),
        ("plain\n  text", "plain text"),
        ("<ul><li>x</li><li>y</li></ul>", "• x\n• y"),
        ("<p>a</p><script>alert(1)</script><p>b</p>", "a\n\nb"),
        ("<p>open <strong>end", "open end"),
        ("</p></a>stray", "stray"),
        ("<a href=\"x", "<a href=\"x"),
        ("👩‍👩‍👧 é", "👩‍👩‍👧 é"),
        ("", ""),
    ])
    func convertsToPlainText(html: String, expected: String) {
        #expect(HTMLText.parse(html).plain == expected)
    }

    @Test func keepsSpacesBetweenElements() {
        #expect(HTMLText.parse("<p><b>one</b> <i>two</i> three</p>").plain == "one two three")
    }

    @Test func onlyWebAddressesBecomeLinks() {
        let text = HTMLText.parse(#"<a href="javascript:alert(1)">a</a> <a href="file:///etc/hosts">b</a> <a href="other-app://host.example/x">x</a> <a href='https://ok.example/?a=1&amp;b=2'>c</a>"#)
        #expect(text.plain == "a b x c")
        #expect(text.links == ["c → https://ok.example/?a=1&b=2"])
    }

    @Test func keepsEmphasis() {
        let text = HTMLText.parse("<p>a <strong>b</strong></p>")
        #expect(text.runs.last?.inlinePresentationIntent == .stronglyEmphasized)
    }
}
