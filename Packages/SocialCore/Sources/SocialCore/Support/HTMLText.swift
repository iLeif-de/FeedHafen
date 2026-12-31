import Foundation

/// Turns the small HTML subset used in posts into styled text.
/// Written by hand because the system converter needs AppKit or UIKit, runs on the main thread only and may load remote content.
enum HTMLText {
    /// - Parameter dropQuoteFallback: leave out the "RE: link" line that Mastodon adds for apps without quote support.
    static func parse(_ html: String, dropQuoteFallback: Bool = false) -> AttributedString {
        var parser = Parser(input: Array(html.unicodeScalars), dropQuoteFallback: dropQuoteFallback)
        return parser.run()
    }

    private struct Element {
        var name: String
        var link: URL?
        var style: InlinePresentationIntent = []
        var hidden = false
        var ellipsis = false
    }

    private struct Parser {
        let input: [Unicode.Scalar]
        let dropQuoteFallback: Bool
        var position = 0
        var open: [Element] = []
        var output = AttributedString()
        var pendingBreaks = 0
        var pendingSpace = false

        init(input: [Unicode.Scalar], dropQuoteFallback: Bool) {
            self.input = input
            self.dropQuoteFallback = dropQuoteFallback
        }

        mutating func run() -> AttributedString {
            var text = String.UnicodeScalarView()
            while position < input.count {
                let scalar = input[position]
                if scalar == "<", let tag = readTag() {
                    append(String(text)); text = .init()
                    handle(tag)
                } else if scalar == "&", let decoded = readEntity() {
                    text.append(contentsOf: decoded.unicodeScalars)
                } else {
                    text.append(scalar)
                    position += 1
                }
            }
            append(String(text))
            return output
        }

        // MARK: Reading

        /// Returns nil and does not move when "<" is ordinary text, as in "<3".
        mutating func readTag() -> String? {
            guard position + 1 < input.count else { return nil }
            let next = input[position + 1]
            guard next == "/" || next == "!" || next.properties.isAlphabetic else { return nil }
            var index = position + 1
            var quote: Unicode.Scalar?
            while index < input.count {
                let scalar = input[index]
                if let current = quote {
                    if scalar == current { quote = nil }
                } else if scalar == "\"" || scalar == "'" {
                    quote = scalar
                } else if scalar == ">" {
                    var tag = String.UnicodeScalarView()
                    tag.append(contentsOf: input[(position + 1)..<index])
                    position = index + 1
                    return String(tag)
                }
                index += 1
            }
            return nil
        }

        mutating func readEntity() -> String? {
            guard let (text, length) = HTMLText.entity(in: input[position...]) else { return nil }
            position += length
            return text
        }

        // MARK: Structure

        mutating func handle(_ tag: String) {
            if tag.hasPrefix("!") { return }
            if tag.hasPrefix("/") {
                let name = tag.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
                guard let index = open.lastIndex(where: { $0.name == name }) else { return }
                if open[index].ellipsis, !isHidden { append("…") }
                let wasHidden = isHidden
                open.removeSubrange(index...)
                if !wasHidden { endBlock(name) }
                return
            }
            let name = tag.prefix { !$0.isWhitespace && $0 != "/" }.lowercased()
            if name == "br" { if !isHidden { pendingBreaks += 1; pendingSpace = false }; return }
            if ["img", "hr", "wbr", "input"].contains(name) { return }

            var element = Element(name: name)
            let classes = Set((attribute("class", in: tag) ?? "").split(separator: " ").map(String.init))
            switch name {
            case "a": element.link = attribute("href", in: tag).flatMap(safeWebURL)
            case "strong", "b": element.style = .stronglyEmphasized
            case "em", "i": element.style = .emphasized
            case "code", "pre": element.style = .code
            case "del", "s": element.style = .strikethrough
            case "script", "style": element.hidden = true
            default: break
            }
            if classes.contains("invisible") { element.hidden = true }
            if classes.contains("ellipsis") { element.ellipsis = true }
            if dropQuoteFallback, classes.contains("quote-inline") { element.hidden = true }
            if !element.hidden, !isHidden { startBlock(name) }
            open.append(element)
        }

        mutating func startBlock(_ name: String) {
            switch name {
            case "p", "blockquote", "pre", "ul", "ol": pendingBreaks = max(pendingBreaks, 2)
            case "li": pendingBreaks = 1; append("• ", keepSpaces: true)
            case "div": pendingBreaks = max(pendingBreaks, 1)
            default: break
            }
        }

        mutating func endBlock(_ name: String) {
            switch name {
            case "p", "blockquote", "pre", "ul", "ol": pendingBreaks = max(pendingBreaks, 2)
            case "div", "li": pendingBreaks = max(pendingBreaks, 1)
            default: break
            }
        }

        var isHidden: Bool { open.contains(where: \.hidden) }

        /// Whitespace follows the browser rules: runs collapse to one space, none at line starts.
        mutating func append(_ raw: String, keepSpaces: Bool = false) {
            guard !raw.isEmpty, !isHidden else { return }
            var text = ""
            if keepSpaces || open.contains(where: { $0.name == "pre" }) {
                text = raw
            } else {
                for character in raw {
                    if character == " " || character == "\t" || character.isNewline {
                        pendingSpace = true
                    } else {
                        if pendingSpace, !(text.isEmpty && isAtLineStart) { text.append(" ") }
                        pendingSpace = false
                        text.append(character)
                    }
                }
            }
            guard !text.isEmpty else { return }
            if pendingBreaks > 0 {
                if !output.characters.isEmpty { output += AttributedString(String(repeating: "\n", count: min(pendingBreaks, 2))) }
                pendingBreaks = 0
            }
            // A space before a link belongs to the text around it.
            if !keepSpaces, text.first == " ", text.count > 1 { output += AttributedString(" "); text.removeFirst() }
            var piece = AttributedString(text)
            if let link = open.last(where: { $0.link != nil })?.link { piece.link = link }
            let style = open.reduce(into: InlinePresentationIntent()) { $0.formUnion($1.style) }
            if !style.isEmpty { piece.inlinePresentationIntent = style }
            output += piece
        }

        var isAtLineStart: Bool {
            pendingBreaks > 0 || output.characters.isEmpty || output.characters.last == " " || output.characters.last == "\n"
        }

        func attribute(_ name: String, in tag: String) -> String? {
            let pattern = #/(?i)\s([a-z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/#
            for match in tag.matches(of: pattern) where match.output.1.lowercased() == name {
                return HTMLText.decodeEntities(String(match.output.2 ?? match.output.3 ?? ""))
            }
            return nil
        }
    }

    // MARK: Entities

    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "hellip": "…", "ndash": "–", "mdash": "—",
                                "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„", "bull": "•", "euro": "€", "trade": "™"]
    /// Names of the characters from 161 on, in order.
    private static let latin = """
        iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para \
        middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave \
        Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc \
        Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc \
        iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
        """.split(separator: " ").map(String.init)

    private static func entity(in input: ArraySlice<Unicode.Scalar>) -> (String, Int)? {
        guard let end = input.prefix(12).firstIndex(of: ";") else { return nil }
        var name = String.UnicodeScalarView()
        name.append(contentsOf: input[(input.startIndex + 1)..<end])
        let text = String(name), length = end - input.startIndex + 1
        if let known = named[text] { return (known, length) }
        if let place = latin.firstIndex(of: text) { return (String(Character(Unicode.Scalar(UInt8(161 + place)))), length) }
        guard text.hasPrefix("#") else { return nil }
        let digits = text.dropFirst()
        let value = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        guard let value, value != 0, let scalar = Unicode.Scalar(value) else { return nil }
        return (String(Character(scalar)), length)
    }

    static func decodeEntities(_ text: String) -> String {
        let input = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView(), position = 0
        while position < input.count {
            if input[position] == "&", let (decoded, length) = entity(in: input[position...]) {
                output.append(contentsOf: decoded.unicodeScalars)
                position += length
            } else {
                output.append(input[position])
                position += 1
            }
        }
        return String(output)
    }
}
