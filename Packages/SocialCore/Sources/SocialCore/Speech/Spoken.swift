import Foundation
import NaturalLanguage

/// Something to read aloud in one voice (A32).
public struct SpokenPiece: Sendable, Equatable {
    public var text: String
    /// Such as "de" or "zh-Hant"; nil is the language of the app.
    public var language: String?

    public init(_ text: String, language: String? = nil) { (self.text, self.language) = (text, language) }
}

/// What the app says around the words of others, in its own language.
public struct SpokenWords: Sendable {
    /// Instead of an address, which nobody wants to hear.
    let link: String
    let sensitive: String
    let poll: String
    let unavailable: String
    /// - Parameter hasDescription: it follows.
    let media: @Sendable (Media.Kind, _ hasDescription: Bool) -> String
    let quote: @Sendable (_ author: String) -> String

    public init(link: String, sensitive: String, poll: String, unavailable: String, media: @escaping @Sendable (Media.Kind, Bool) -> String, quote: @escaping @Sendable (String) -> String) {
        (self.link, self.sensitive, self.poll, self.unavailable, self.media, self.quote) = (link, sensitive, poll, unavailable, media, quote)
    }
}

/// What may be folded in, so it is only read once the reader has opened it.
public enum Covered: Hashable, Sendable { case warning(String), media(String) }

extension Post {
    public func spoken(_ words: SpokenWords, isOpen: (Covered) -> Bool) -> [SpokenPiece] {
        var pieces = [SpokenPiece(author.name)]
        if let contentWarning { pieces.append(.init(contentWarning, language: SpokenLanguage.detect(contentWarning, stated: language))) }
        guard contentWarning == nil || isOpen(.warning(id)) else { return pieces }
        pieces += shownText.spoken(words, stated: language)
        pieces += media.spoken(words, stated: language, isCovered: isSensitive && contentWarning == nil && !isOpen(.media(id)))
        if let poll {
            pieces.append(.init(words.poll))
            let answers = poll.options.map(\.title).joined(separator: ".\n")
            pieces.append(.init(answers, language: SpokenLanguage.detect(answers, stated: language)))
        }
        if let card { pieces += card.spoken(words, stated: language) }
        if let quote { pieces += quote.spoken(words, isOpen: isOpen) }
        return pieces.filter { !$0.text.isEmpty }
    }
}

extension Quote {
    public func spoken(_ words: SpokenWords, isOpen: (Covered) -> Bool) -> [SpokenPiece] {
        guard case .post(let post) = self else { return [.init(words.unavailable)] }
        return post.spoken(words, isOpen: isOpen)
    }
}

extension QuotedPost {
    public func spoken(_ words: SpokenWords, isOpen: (Covered) -> Bool) -> [SpokenPiece] {
        var pieces = [SpokenPiece(words.quote(author.name))]
        if let contentWarning { pieces.append(.init(contentWarning, language: SpokenLanguage.detect(contentWarning, stated: language))) }
        guard contentWarning == nil || isOpen(.warning(id)) else { return pieces }
        pieces += shownText.spoken(words, stated: language)
        pieces += media.spoken(words, stated: language, isCovered: isSensitive && contentWarning == nil && !isOpen(.media(id)))
        if let card { pieces += card.spoken(words, stated: language) }
        return pieces
    }
}

extension LinkCard {
    public func spoken(_ words: SpokenWords, stated: String?) -> [SpokenPiece] {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return [SpokenPiece(words.link)] + (title.isEmpty ? [] : [.init(title, language: SpokenLanguage.detect(title, stated: stated))])
    }
}

extension Media {
    public func spoken(_ words: SpokenWords, stated: String?) -> [SpokenPiece] {
        guard let altText = altText?.trimmingCharacters(in: .whitespacesAndNewlines), !altText.isEmpty else { return [.init(words.media(kind, false))] }
        return [.init(words.media(kind, true)), .init(altText, language: SpokenLanguage.detect(altText, stated: stated))]
    }
}

extension [Media] {
    fileprivate func spoken(_ words: SpokenWords, stated: String?, isCovered: Bool) -> [SpokenPiece] {
        if isEmpty { return [] }
        return isCovered ? [.init(words.sensitive)] : flatMap { $0.spoken(words, stated: stated) }
    }
}

extension AttributedString {
    /// The text as somebody would read it out: no addresses, no servers behind names, no signs before hashtags.
    public func spoken(_ words: SpokenWords, stated: String?) -> [SpokenPiece] {
        var said = "", own = ""
        for run in runs {
            let shown = String(self[run.range].characters)
            if run.link == nil {
                let plain = shown.replacing(#/https?:\/\/\S+/#, with: words.link)
                said += plain
                own += shown.replacing(#/https?:\/\/\S+/#, with: " ")
            } else {
                said += Self.linkSpoken(shown, words)
                own += " "
            }
        }
        said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        if said.isEmpty { return [] }
        // Names, hashtags and addresses tell little about the language.
        return [.init(said, language: SpokenLanguage.detect(own.contains(where: \.isLetter) ? own : said, stated: stated))]
    }

    static func linkSpoken(_ shown: String, _ words: SpokenWords) -> String {
        if shown.hasPrefix("#") { return String(shown.dropFirst()) }
        if shown.hasPrefix("@") { return String(shown.dropFirst().prefix { $0 != "@" && $0 != "." }) }
        let isAddress = !shown.contains(where: \.isWhitespace) && (shown.contains(".") || shown.contains("://"))
        return isAddress ? words.link : shown
    }
}

public enum SpokenLanguage {
    /// The author's app often states its own language instead of the text's. So the text decides, unless it is too short to tell.
    public static func detect(_ text: String, stated: String?) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let best = recognizer.languageHypotheses(withMaximum: 1).first
        let stated = stated.flatMap { $0.isEmpty || $0 == "und" ? nil : $0 }
        if let best, text.count(where: \.isLetter) >= 20, best.value >= 0.7 { return best.key.rawValue }
        return stated ?? best.flatMap { $0.value >= 0.7 ? $0.key.rawValue : nil }
    }

    /// Without region and script: "de" for "de-AT". Voices are chosen by it.
    public static func base(_ language: String) -> String {
        let code = Locale.Language(identifier: language).languageCode?.identifier.lowercased() ?? language.lowercased()
        return code == "no" ? "nb" : code // Norwegian has two names, the voices know one
    }

    /// The voice language that fits best, such as "zh-TW" for "zh-Hant".
    /// - Parameter preferred: languages of the person, for the region: "en-GB" before "en-US".
    public static func match(_ language: String, among voices: [String], preferred: [String]) -> String? {
        let fitting = voices.filter { base($0) == base(language) }
        if let same = fitting.first(where: { $0.lowercased() == language.lowercased() }) { return same }
        let script = script(language), sameScript = fitting.filter { self.script($0) == script }
        let choice = sameScript.isEmpty ? fitting : sameScript
        for own in preferred where base(own) == base(language) {
            if let region = Locale.Language(identifier: own).region, let voice = choice.first(where: { Locale.Language(identifier: $0).region == region }) { return voice }
        }
        // The usual region of the language, Germany for "de".
        let usual = Locale.Language(identifier: Locale.Language(identifier: language).maximalIdentifier).region
        return choice.first { Locale.Language(identifier: $0).region == usual } ?? choice.first
    }

    private static func script(_ language: String) -> Locale.Script? {
        Locale.Language(identifier: Locale.Language(identifier: language).maximalIdentifier).script
    }
}
