import Foundation

/// A poll being written; only Mastodon has them (A13, D-011).
public struct PollDraft: Sendable, Equatable {
    public struct Option: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public var text = ""
        public init() {}
    }
    public var options = [Option(), Option()]
    /// In seconds.
    public var duration = 86_400
    public var allowsSeveral = false
    public init() {}

    static let durations = [300, 1800, 3600, 21_600, 43_200, 86_400, 259_200, 604_800]

    /// Without lines left empty.
    var answers: [String] { options.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
}

/// A mention being typed at the cursor.
public struct TypedMention: Equatable, Sendable {
    /// Includes the @, counted the way text views do.
    public let range: NSRange
    public let query: String

    public static func find(in text: String, cursor: Int) -> TypedMention? {
        guard let end = Range(NSRange(location: 0, length: cursor), in: text)?.upperBound,
              let match = text[..<end].firstMatch(of: #/(?:^|[\s(])(@([\p{L}\p{N}_][\p{L}\p{N}_.@-]+))$/#) else { return nil }
        return TypedMention(range: NSRange(match.1.startIndex..<end, in: text), query: String(match.2))
    }
}
