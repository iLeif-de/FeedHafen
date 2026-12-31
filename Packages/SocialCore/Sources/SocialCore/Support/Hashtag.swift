import Foundation

extension AttributedString {
    /// The hashtag behind a link in this text, without "#"; nil for every other link (A23).
    ///
    /// The text decides, not the address: every server software builds its tag addresses differently,
    /// and an ordinary page may have "/tags/" in its address, too.
    public func hashtag(linkedTo url: URL) -> String? {
        var shown = ""
        for run in runs {
            if run.link == url {
                shown += String(characters[run.range])
            } else if !shown.isEmpty { break }
        }
        guard let mark = shown.first, mark == "#" || mark == "＃" else { return nil }
        let name = shown.dropFirst()
        // "#1" is a number, not a tag; services refuse it.
        guard !name.isEmpty, !name.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "#" }), name.contains(where: { !$0.isNumber }) else { return nil }
        return String(name)
    }
}
