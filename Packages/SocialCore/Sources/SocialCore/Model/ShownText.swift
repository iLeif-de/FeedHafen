import Foundation

extension Post {
    /// The text without a link that the card below repeats (A3). Links inside a sentence stay.
    public var shownText: AttributedString { shownText(above: card) }

    /// - Parameter card: the one shown, which the app may have made itself.
    public func shownText(above card: LinkCard?) -> AttributedString { text.withoutLink(repeatedBy: card) }
}

extension QuotedPost {
    public var shownText: AttributedString { text.withoutLink(repeatedBy: card) }
}

extension AttributedString {
    fileprivate func withoutLink(repeatedBy card: LinkCard?) -> AttributedString {
        let text = self
        guard let card else { return text }
        let links = text.runs[\.link].compactMap { url, range in url.map { (url: $0, range: range, shown: String(text[range].characters)) } }
            .filter { !$0.shown.hasPrefix("@") && !$0.shown.hasPrefix("#") }
        // The service may name the page by another address, so with a single link the server decides.
        guard let link = links.last(where: { $0.url == card.url || (links.count == 1 && Self.site($0.url) == Self.site(card.url)) }),
              Self.isAddress(link.shown, of: link.url) else { return text }
        var before = AttributedString(text[..<link.range.lowerBound]), after = AttributedString(text[link.range.upperBound...])
        let endsLine = after.characters.first?.isNewline ?? true, startsLine = before.characters.last?.isNewline ?? true
        if after.characters.allSatisfy(\.isWhitespace) {
            while before.characters.last?.isWhitespace == true { before.characters.removeLast() }
            return before
        }
        guard startsLine, endsLine else { return text }
        while after.characters.first?.isWhitespace == true { after.characters.removeFirst() }
        return before + after
    }

    private static func site(_ url: URL) -> String? {
        url.host()?.lowercased().replacing(#/^www\./#, with: "")
    }

    /// Words that carry a link say something of their own.
    private static func isAddress(_ shown: String, of url: URL) -> Bool {
        guard let site = site(url), !shown.contains(where: \.isWhitespace) else { return false }
        return shown.lowercased().replacing(#/^https?:\/\//#, with: "").replacing(#/^www\./#, with: "").hasPrefix(site)
    }
}
