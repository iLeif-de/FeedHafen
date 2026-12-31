import Foundation

extension Post {
    /// The post as Markdown, for notes and archives (A24).
    public var markdown: String {
        var parts = ["**\(Self.escaped(author.name))** (@\(Self.escaped(author.handle))) · \(createdAt.formatted(.iso8601.year().month().day().timeZone(separator: .omitted).time(includingFractionalSeconds: false)))"]
        if let contentWarning { parts.append("⚠︎ \(Self.escaped(contentWarning))") }
        let body = text.runs.map { run in
            let shown = String(text[run.range].characters)
            guard let link = run.link else { return Self.escaped(shown) }
            // Mentions and hashtags keep their short form, other links their whole address.
            return shown.hasPrefix("@") || shown.hasPrefix("#") ? "[\(Self.escaped(shown))](\(Self.address(link)))" : "<\(Self.address(link))>"
        }.joined()
        if !body.isEmpty { parts.append(body) }
        for item in media { if let url = item.url ?? item.previewURL { parts.append("\(item.kind == .image ? "!" : "")[\(Self.escaped(item.altText?.replacing("\n", with: " ") ?? ""))](\(Self.address(url)))") } }
        if let card { parts.append("[\(Self.escaped(card.title.isEmpty ? card.url.absoluteString : card.title))](\(Self.address(card.url)))") }
        if let webURL { parts.append("<\(Self.address(webURL))>") }
        return parts.joined(separator: "\n\n")
    }

    /// A stranger's text must not turn into headings, tags or links of the note.
    private static func escaped(_ text: String) -> String {
        var result = ""
        for character in text {
            if "\\`*_[]<>#|~$".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    private static func address(_ url: URL) -> String {
        url.absoluteString.replacing("(", with: "%28").replacing(")", with: "%29").replacing(">", with: "%3E").replacing("<", with: "%3C")
    }
}
