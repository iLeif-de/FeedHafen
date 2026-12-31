import Foundation

/// What another app handed over (A30).
public struct SharedContent: Equatable, Sendable {
    /// Plain text, for example from Notes.
    public var text: String?
    public var link: URL?
    /// What was selected on the page behind `link`.
    public var selection: String?

    public init(text: String? = nil, link: URL? = nil, selection: String? = nil) { (self.text, self.link, self.selection) = (text, link, selection) }

    /// The start of a post; nil if nothing useful arrived.
    public func draft(quotes: (String, String) = (Locale.current.quotationBeginDelimiter ?? "“", Locale.current.quotationEndDelimiter ?? "”")) -> String? {
        let clean = { (text: String?) in text?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
        // Files and pages inside an app have addresses too.
        let link = link.flatMap { safeWebURL($0.absoluteString) }?.absoluteString
        if let selection = clean(selection) { return [quotes.0 + selection + quotes.1, link].compactMap(\.self).joined(separator: "\n\n") }
        guard let text = clean(text) else { return link }
        guard let link, !text.contains(link) else { return text }
        return text + "\n\n" + link
    }
}

/// Folder in which the share menu leaves drafts for the app. Both only meet here.
public struct SharedInbox: Sendable {
    public struct Item: Equatable, Sendable { public let file: URL, text: String }
    private struct Stored: Codable { let text: String }
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// The folder of the app group; nil in builds without a developer team.
    public init?(group: String?) {
        guard let group = group?.nonEmpty, let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        self.init(folder: container.appending(path: "Library/Application Support/shared", directoryHint: .isDirectory))
    }

    public func add(_ text: String, at date: Date = .now) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The name sorts by time: the number keeps its length until the year 2286.
        let name = "\(Int(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
        try JSONEncoder().encode(Stored(text: text)).write(to: folder.appending(path: name), options: .atomic)
    }

    /// The oldest one. Unreadable files are passed over.
    public func next() -> Item? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.lazy.compactMap { file in
            (try? JSONDecoder().decode(Stored.self, from: Data(contentsOf: file))).map { Item(file: file, text: $0.text) }
        }.first
    }

    public func remove(_ item: Item) { try? FileManager.default.removeItem(at: item.file) }
}
