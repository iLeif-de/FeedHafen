import Foundation
import SwiftData

/// Keeps loaded posts and reading positions on this device (D-005).
protocol StreamCaching: Sendable {
    func load() async throws -> StoredStream
    func save(_ feed: LoadedFeed, for accountID: Account.ID) async throws
    func save(_ readings: [String: Reading]) async throws
    func remove(_ accountID: Account.ID) async throws
}

struct StoredStream: Sendable {
    var feeds: [Account.ID: LoadedFeed] = [:]
    var readings: [String: Reading] = [:]
}

@Model final class StoredEntry {
    #Index<StoredEntry>([\.accountID])
    var accountID: String
    var entryID: String
    var position: Date
    var rank: Int
    var batch: Int
    var cursorBelow: String?
    /// The entry as JSON, so changes to the model of a post need no migration.
    var content: Data

    init(accountID: String, item: LoadedFeed.Entry, content: Data) {
        self.accountID = accountID
        entryID = item.entry.id
        position = item.position
        rank = item.rank
        batch = item.batch
        cursorBelow = item.cursorBelow
        self.content = content
    }
}

@Model final class StoredFeed {
    @Attribute(.unique) var accountID: String
    var cursor: String?
    var reachedEnd: Bool
    init(accountID: String, cursor: String?, reachedEnd: Bool) {
        self.accountID = accountID
        self.cursor = cursor
        self.reachedEnd = reachedEnd
    }
}

@Model final class StoredReading {
    @Attribute(.unique) var timeline: String
    var content: Data
    init(timeline: String, content: Data) {
        self.timeline = timeline
        self.content = content
    }
}

@ModelActor
actor SwiftDataStreamCache: StreamCaching {
    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys // equal posts give equal data
        return encoder
    }

    /// The cache can always be loaded again, so a damaged one is replaced instead of blocking the app.
    static func open(at file: URL) -> SwiftDataStreamCache? {
        func container() throws -> ModelContainer {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            return try ModelContainer(for: StoredEntry.self, StoredFeed.self, StoredReading.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
        }
        if let container = try? container() { return SwiftDataStreamCache(modelContainer: container) }
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(at: URL(filePath: file.path(percentEncoded: false) + suffix)) }
        return (try? container()).map { SwiftDataStreamCache(modelContainer: $0) }
    }

    func load() throws -> StoredStream {
        let decoder = JSONDecoder()
        var stored = StoredStream()
        let rows = Dictionary(grouping: try modelContext.fetch(FetchDescriptor<StoredEntry>()), by: \.accountID)
        for feed in try modelContext.fetch(FetchDescriptor<StoredFeed>()) {
            let entries = (rows[feed.accountID] ?? []).compactMap { row in
                (try? decoder.decode(TimelineEntry.self, from: row.content)).map {
                    LoadedFeed.Entry(entry: $0, position: row.position, rank: row.rank, batch: row.batch, cursorBelow: row.cursorBelow)
                }
            }
            // Unreadable rows would be silent holes; load such an account anew.
            guard entries.count == rows[feed.accountID]?.count else { continue }
            stored.feeds[feed.accountID] = LoadedFeed(entries: entries, cursor: feed.cursor, reachedEnd: feed.reachedEnd)
        }
        for row in try modelContext.fetch(FetchDescriptor<StoredReading>()) {
            stored.readings[row.timeline] = try? decoder.decode(Reading.self, from: row.content)
        }
        return stored
    }

    func save(_ feed: LoadedFeed, for accountID: Account.ID) throws {
        try change {
            var old = Dictionary(try rows(accountID).map { ($0.entryID, $0) }, uniquingKeysWith: { first, _ in first })
            for item in feed.entries {
                let content = try encoder.encode(item.entry)
                if let row = old.removeValue(forKey: item.entry.id) {
                    if row.content != content { row.content = content }
                    if row.rank != item.rank { row.rank = item.rank }
                    if row.position != item.position { row.position = item.position }
                    if row.batch != item.batch { row.batch = item.batch }
                    if row.cursorBelow != item.cursorBelow { row.cursorBelow = item.cursorBelow }
                } else {
                    modelContext.insert(StoredEntry(accountID: accountID, item: item, content: content))
                }
            }
            old.values.forEach(modelContext.delete)
            modelContext.insert(StoredFeed(accountID: accountID, cursor: feed.cursor, reachedEnd: feed.reachedEnd))
        }
    }

    func save(_ readings: [String: Reading]) throws {
        try change {
            for row in try modelContext.fetch(FetchDescriptor<StoredReading>()) where readings[row.timeline] == nil { modelContext.delete(row) }
            for (timeline, reading) in readings { modelContext.insert(StoredReading(timeline: timeline, content: try encoder.encode(reading))) }
        }
    }

    func remove(_ accountID: Account.ID) throws {
        try change {
            try rows(accountID).forEach(modelContext.delete)
            try modelContext.fetch(FetchDescriptor<StoredFeed>(predicate: #Predicate { $0.accountID == accountID })).forEach(modelContext.delete)
        }
    }

    private func rows(_ accountID: Account.ID) throws -> [StoredEntry] {
        try modelContext.fetch(FetchDescriptor<StoredEntry>(predicate: #Predicate { $0.accountID == accountID }))
    }

    /// All or nothing.
    private func change(_ work: () throws -> Void) throws {
        do {
            try work()
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}
