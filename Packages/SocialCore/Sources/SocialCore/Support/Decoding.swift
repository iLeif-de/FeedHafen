import Foundation

/// Decodes to nil instead of failing the surrounding list.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

/// Decodes a list and drops only the broken elements. Missing or null means empty.
struct LossyList<Value: Decodable>: Decodable {
    var values: [Value] = []
    init(from decoder: Decoder) throws {
        values = ((try? [Lossy<Value>](from: decoder)) ?? []).compactMap(\.value)
    }
}

extension KeyedDecodingContainer {
    func list<Value: Decodable>(_ type: Value.Type, _ key: Key) -> [Value] {
        (try? decodeIfPresent(LossyList<Value>.self, forKey: key))?.values ?? []
    }
    /// Missing, null or of an unexpected type: nil.
    func optional<Value: Decodable>(_ type: Value.Type, _ key: Key) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
    /// Some servers send numbers where Mastodon sends strings.
    func identifier(_ key: Key) throws -> String {
        if let number = optional(Int64.self, key) { return String(number) }
        return try decode(String.self, forKey: key)
    }
    func date(_ key: Key) throws -> Date {
        let text = try decode(String.self, forKey: key)
        guard let date = parseTimestamp(text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "not a timestamp")
        }
        return date
    }
    func webURL(_ key: Key) -> URL? { optional(String.self, key).flatMap(safeWebURL) }
}

func parseTimestamp(_ text: String) -> Date? {
    (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        ?? (try? Date(text, strategy: .iso8601))
}

/// Posts come from strangers: only web addresses may become links or be loaded.
func safeWebURL(_ text: String) -> URL? {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http", url.host() != nil else { return nil }
    return url
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
