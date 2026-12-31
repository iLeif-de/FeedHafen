import Foundation

extension Post {
    /// What a translator gets: the warning and the text; nothing if there are no words (A26).
    public var translatable: String? { words(warning: contentWarning, text, written: fullText) }
}

extension QuotedPost {
    public var translatable: String? { words(warning: contentWarning, text, written: String(text.characters)) }
}

private func words(warning: String?, _ text: AttributedString, written: String) -> String? {
    // Addresses, names and hashtags alone need no translation.
    let hasWords = text.runs.contains { $0.link == nil && text[$0.range].characters.contains(where: \.isLetter) }
    let parts = [warning, hasWords ? written : nil].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
}
