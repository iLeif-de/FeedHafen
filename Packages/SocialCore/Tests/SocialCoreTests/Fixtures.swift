import Foundation

/// Invented answers with the same structure as real ones; no real names, texts or addresses.
func fixture(_ name: String) throws -> Data {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try Data(contentsOf: url)
}

func time(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

extension AttributedString {
    var plain: String { String(characters) }
    /// Linked parts as "text → address".
    var links: [String] { runs.compactMap { run in run.link.map { "\(String(self[run.range].characters)) → \($0.absoluteString)" } } }
}
