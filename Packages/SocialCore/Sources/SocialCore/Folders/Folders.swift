import Foundation
import Observation

/// A list of its own beside the stream, mixed from hashtags and the local posts of servers (A31, D-045, D-046).
public struct Folder: Codable, Equatable, Identifiable, Sendable {
    public private(set) var id = UUID().uuidString
    public var name = ""
    /// Named without "#".
    public private(set) var tags: [String] = []
    /// Hosts. An own account there is not needed.
    public private(set) var servers: Set<String> = []

    public init() {}

    public var isComplete: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !(tags.isEmpty && servers.isEmpty) }

    /// - Parameter text: one or more hashtags, with or without "#".
    /// - Returns: false if something in it cannot be a hashtag; then nothing is added.
    public mutating func add(tags text: String) -> Bool {
        let words = text.split { $0.isWhitespace || $0 == "," }, names = words.compactMap { SearchModel.tag(String($0)) }
        guard names.count == words.count else { return false }
        for name in names where !tags.contains(where: { $0.lowercased() == name.lowercased() }) { tags.append(name) }
        return true
    }

    public mutating func remove(tag: String) { tags.removeAll { $0 == tag } }

    public mutating func set(_ server: String, isIncluded: Bool) {
        if isIncluded { servers.insert(server) } else { servers.remove(server) }
    }
}

/// All folders, kept on this device and shared with the others (A20).
@MainActor @Observable
public final class Folders {
    /// A folder as all devices see it; the later change wins.
    private struct Entry: Codable {
        var id: Folder.ID, changed: Date
        /// Missing if it was deleted. The entry stays, so that a missing entry never means a deletion.
        var folder: Folder?
    }

    private var entries: [Folder.ID: Entry] = [:]
    @ObservationIgnored private var models: [Folder.ID: MixedPosts] = [:]
    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let shared: (any SharedStorage)?

    /// - Parameters:
    ///   - file: nil forgets the folders with the app.
    ///   - shared: nil keeps them on this device.
    init(accounts: AccountStore, file: URL? = nil, shared: (any SharedStorage)? = nil) {
        (self.accounts, self.file, self.shared) = (accounts, file, shared)
        if let file, let data = try? Data(contentsOf: file) {
            if let stored = try? JSONDecoder().decode([Entry].self, from: data) {
                entries = Dictionary(stored.map { ($0.id, $0) }) { a, _ in a }
            } else {
                // Keep an unreadable list for inspection instead of overwriting it.
                let copy = file.appendingPathExtension("broken")
                try? FileManager.default.removeItem(at: copy)
                try? FileManager.default.moveItem(at: file, to: copy)
            }
        }
        sync()
        shared?.onChange { [weak self] in self?.sync() }
    }

    /// By name.
    public var all: [Folder] {
        entries.values.compactMap(\.folder).sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }

    public subscript(id: Folder.ID) -> Folder? { entries[id]?.folder }

    /// Finds posts of foreign servers when they are opened or reacted to. Pixelfed only if there is no Mastodon account.
    private var finder: Account? {
        let own = accounts.accounts.filter { $0.service.network == .activityPub }
        return own.first { !$0.needsLogin && $0.service == .mastodon } ?? own.first { !$0.needsLogin } ?? own.first
    }

    private func account(at host: String) -> Account? {
        let there = accounts.accounts.filter { $0.service.network == .activityPub && $0.server.host() == host }
        return there.first { !$0.needsLogin } ?? there.first
    }

    /// Without a Mastodon or Pixelfed account nobody could open the posts.
    public var canHaveServers: Bool { finder != nil }

    /// Asks a server whether it shows its posts, before it goes into a folder.
    /// - Parameter input: "example.social", also as a web address.
    /// - Returns: its host.
    public func check(server input: String) async throws -> String {
        let timeline = try PublicTimeline(host: input, transport: accounts.transport)
        if let host = timeline.server.host(), account(at: host) != nil { return host }
        return try await timeline.check()
    }

    // MARK: Changing

    public func save(_ folder: Folder) throws {
        var folder = folder
        folder.name = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard folder.isComplete, folder != self[folder.id] else { return }
        try change(folder.id, to: folder)
    }

    public func delete(_ id: Folder.ID) throws {
        guard self[id] != nil else { return }
        try change(id, to: nil)
    }

    private func change(_ id: Folder.ID, to folder: Folder?) throws {
        // Later than the change it replaces, even if the clock of another device is ahead.
        let changed = max(Date.now, entries[id].map { $0.changed.addingTimeInterval(0.001) } ?? .distantPast)
        let entry = Entry(id: id, changed: changed, folder: folder)
        var new = entries
        new[id] = entry
        try write(new)
        publish(entry)
    }

    private func write(_ new: [Folder.ID: Entry]) throws {
        if let file {
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(new.values.sorted { $0.id < $1.id }).write(to: file, options: .atomic)
            } catch { throw AccountError.storage }
        }
        entries = new
        dropDeleted()
    }

    private func sync() {
        guard let shared else { return }
        var new = entries, found: [Folder.ID: Date] = [:]
        for (key, data) in shared.values where key.hasPrefix(SharedKey.folder) {
            guard let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.folder == nil || entry.folder?.id == entry.id else { continue }
            found[entry.id] = entry.changed
            if entry.changed > new[entry.id]?.changed ?? .distantPast { new[entry.id] = entry }
        }
        if new.contains(where: { entries[$0.key]?.changed != $0.value.changed }) {
            // What arrived must show even if it cannot be stored; it arrives again after the next start.
            do { try write(new) } catch { entries = new; dropDeleted() }
        }
        for entry in entries.values where found[entry.id] ?? .distantPast < entry.changed { publish(entry) }
    }

    private func publish(_ entry: Entry) {
        if let shared, let data = SharedKey.encode(entry) { shared.set(data, for: SharedKey.make(SharedKey.folder, entry.id)) }
    }

    // MARK: Posts

    /// Kept while the app runs, so changing back and forth does not load again. Loads anew once the folder or the accounts changed.
    public func posts(in folder: Folder) -> MixedPosts {
        let sources = sources(of: folder)
        if let model = models[folder.id], model.sources == sources { return model }
        models[folder.id]?.cancel()
        let model = MixedPosts(sources: sources, accounts: accounts)
        models[folder.id] = model
        model.reload()
        return model
    }

    private func sources(of folder: Folder) -> [MixedPosts.Source] {
        let servers = folder.servers.sorted().compactMap { host in
            // The own account may see more, and its server need not be public.
            account(at: host).map { MixedPosts.Source(accountID: $0.id, question: .server) } ?? finder.map { MixedPosts.Source(accountID: $0.id, question: .foreignServer(host)) }
        }
        return folder.tags.flatMap { tag in accounts.accounts.map { MixedPosts.Source(accountID: $0.id, question: .tag(tag)) } } + servers
    }

    private func dropDeleted() {
        for (id, model) in models where self[id] == nil {
            model.cancel()
            models[id] = nil
        }
    }

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) { for model in models.values { model.update(id, for: accountID, change) } }
    func postDeleted(_ id: Post.ID) { models.values.forEach { $0.postDeleted(id) } }
    func hide(_ person: Author.ID, from accountID: Account.ID) { models.values.forEach { $0.hide(person, from: accountID) } }
}
