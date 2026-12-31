import Foundation

/// What is loaded of one account, newest first, in the order of its server.
///
/// Servers do not sort strictly by time (technical test, T5 and T6). Mixing accounts needs a time that agrees
/// with the server order, so every entry gets a position: its own time, raised where an older entry
/// below it is newer. Positions never change once given, so nothing moves while reading.
struct LoadedFeed: Sendable, Equatable {
    struct Entry: Sendable, Equatable {
        var entry: TimelineEntry
        let position: Date
        /// Row in server order; new rows on top count downward. Never changes.
        let rank: Int
        /// Number of the load that brought it. Where a post arrives twice, the first one keeps its place.
        let batch: Int
        /// Set on the last entry of a page: from here the server can continue.
        var cursorBelow: String?
    }

    private(set) var entries: [Entry] = []
    private(set) var cursor: String?
    private(set) var reachedEnd = false
    private(set) var hasLoaded = false
    private var known: Set<TimelineEntry.ID> = []

    init() {}

    /// From storage.
    init(entries: [Entry], cursor: String?, reachedEnd: Bool) {
        self.entries = entries.sorted { $0.rank < $1.rank }
        self.cursor = cursor
        self.reachedEnd = reachedEnd
        hasLoaded = true
        known = Set(entries.map(\.entry.id))
    }

    /// Time down to which this account is complete; nil if there is nothing older.
    var horizon: Date? { reachedEnd ? nil : entries.last?.position }

    mutating func appendOlder(_ page: TimelinePage, batch: Int) {
        let new = Self.rows([page], excluding: known)
        let start = (entries.last?.rank ?? -1) + 1
        entries += Self.positioned(new, floor: .distantPast, ceiling: entries.last?.position ?? .distantFuture, firstRank: start, batch: batch)
        known.formUnion(new.map(\.entry.id))
        advance(to: page)
    }

    /// Adds pages loaded from the top.
    /// - Parameter connected: whether they reach down to what was already loaded. Otherwise there is a gap,
    ///   and the older part is dropped; it can be loaded again.
    mutating func prepend(_ pages: [TimelinePage], connected: Bool, batch: Int) {
        if connected {
            let loaded = Dictionary(pages.flatMap(\.entries).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // The pages cover everything down to the last entry known before; what is missing there was deleted (A8).
            // If something was unreadable, missing does not prove anything.
            if pages.allSatisfy({ $0.unreadable == 0 }), let last = entries.lastIndex(where: { loaded[$0.entry.id] != nil }) {
                remove(Set(entries[..<last].filter { loaded[$0.entry.id] == nil }.map(\.entry.id)))
            }
            // Counters and reactions of known posts may have changed.
            for index in entries.indices { if let update = loaded[entries[index].entry.id] { entries[index].entry = update } }
            let new = Self.rows(pages, excluding: known)
            let start = (entries.first?.rank ?? new.count) - new.count
            entries = Self.positioned(new, floor: entries.first?.position ?? .distantPast, ceiling: .distantFuture, firstRank: start, batch: batch) + entries
            known.formUnion(new.map(\.entry.id))
        } else {
            self = LoadedFeed()
            let new = Self.rows(pages, excluding: [])
            entries = Self.positioned(new, floor: .distantPast, ceiling: .distantFuture, firstRank: 0, batch: batch)
            known = Set(new.map(\.entry.id))
            if let last = pages.last { advance(to: last) }
        }
        hasLoaded = true
    }

    /// Changes a post wherever it occurs, including when shared.
    mutating func update(_ id: Post.ID, _ change: (inout Post) -> Void) {
        for index in entries.indices where entries[index].entry.post.id == id { change(&entries[index].entry.post) }
    }

    /// Removes a deleted post and everyone's sharing of it.
    mutating func removePost(_ id: Post.ID) { remove(Set(entries.filter { $0.entry.post.id == id }.map(\.entry.id))) }

    /// Removes what somebody wrote or shared.
    mutating func removePerson(_ id: Author.ID) { remove(Set(entries.filter { $0.entry.isBy(id) }.map(\.entry.id))) }

    private mutating func remove(_ ids: Set<TimelineEntry.ID>) {
        // The end of a page must survive, or trimming could not continue there.
        for index in entries.indices.reversed() where index > 0 && ids.contains(entries[index].entry.id) && entries[index - 1].cursorBelow == nil {
            entries[index - 1].cursorBelow = entries[index].cursorBelow
        }
        entries.removeAll { ids.contains($0.entry.id) }
        known.subtract(ids)
    }

    func knowsAny(of page: TimelinePage) -> Bool { page.entries.contains { known.contains($0.id) } }

    /// Drops whole pages at the end that are older than the date. Cutting inside a page would leave no way to continue.
    mutating func trim(olderThan date: Date) {
        guard !entries.isEmpty else { return }
        let keep = entries.lastIndex { $0.position >= date } ?? 0
        guard let cut = entries[keep...].firstIndex(where: { $0.cursorBelow != nil }), cut < entries.count - 1 else { return }
        known.subtract(entries[(cut + 1)...].map(\.entry.id))
        entries.removeSubrange((cut + 1)...)
        cursor = entries[cut].cursorBelow
        reachedEnd = false
    }

    private mutating func advance(to page: TimelinePage) {
        // An empty page ends the timeline even if a cursor came along; otherwise loading could go on forever.
        let next = page.nextCursor, isEmpty = page.entries.isEmpty && page.unreadable == 0
        reachedEnd = isEmpty || next == nil || next == cursor
        cursor = next
    }

    private typealias Row = (entry: TimelineEntry, cursorBelow: String?)

    private static func rows(_ pages: [TimelinePage], excluding known: Set<TimelineEntry.ID>) -> [Row] {
        var seen = known, rows: [Row] = []
        for page in pages {
            let new = page.entries.filter { seen.insert($0.id).inserted }
            rows += new.map { ($0, nil) }
            // Only valid if the page's own last entry is the last row.
            if let last = new.last, last.id == page.entries.last?.id { rows[rows.count - 1].cursorBelow = page.nextCursor }
        }
        return rows
    }

    private static func positioned(_ rows: [Row], floor: Date, ceiling: Date, firstRank: Int, batch: Int) -> [Entry] {
        var lowest = floor
        return rows.enumerated().reversed().map { index, row in
            lowest = max(lowest, min(row.entry.date, ceiling))
            return Entry(entry: row.entry, position: lowest, rank: firstRank + index, batch: batch, cursorBelow: row.cursorBelow)
        }.reversed()
    }
}
