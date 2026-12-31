import Foundation

/// One line of the common stream (A2).
public struct StreamItem: Sendable, Identifiable, Equatable {
    /// How one account received the post; reactions go out through it (A5).
    public struct Copy: Sendable, Equatable {
        public let accountID: Account.ID
        public internal(set) var post: Post

        public init(accountID: Account.ID, post: Post) {
            self.accountID = accountID
            self.post = post
        }
    }

    public var id: String { entry.post.id }
    public var entry: TimelineEntry
    /// Decides the place in the stream; may differ from the time to show.
    public var date: Date
    /// All accounts through which the post arrived, in the order of the sidebar.
    public var copies: [Copy]
}

/// Mixes the loaded feeds into one stream.
struct StreamMerger {
    /// Where a post was first shown. Later copies join it there instead of moving it.
    private var places: [Post.ID: TimelineEntry.ID] = [:]

    /// - Parameter feeds: in the order of the sidebar; failed ones do not hold back the others.
    mutating func merge(_ feeds: [(accountID: Account.ID, feed: LoadedFeed, isReachable: Bool)]) -> [StreamItem] {
        // Down to here every reachable account is complete. Anything older waits, so nothing slips in between later.
        let horizon = feeds.filter { $0.isReachable && $0.feed.hasLoaded }.compactMap(\.feed.horizon).max() ?? .distantPast

        struct Candidate { let order: Int; let accountID: Account.ID; let item: LoadedFeed.Entry }
        var candidates: [Candidate] = []
        for (order, feed) in feeds.enumerated() {
            candidates += feed.feed.entries.prefix { $0.position >= horizon }.map { Candidate(order: order, accountID: feed.accountID, item: $0) }
        }

        var items: [StreamItem] = []
        for (postID, group) in Dictionary(grouping: candidates, by: \.item.entry.post.id) {
            let sorted = group.sorted { $0.item.position != $1.item.position ? $0.item.position > $1.item.position : $0.order < $1.order }
            let firstBatch = group.map(\.item.batch).min()
            let shown = sorted.first { $0.item.entry.id == places[postID] } ?? sorted.first { $0.item.batch == firstBatch } ?? sorted[0]
            places[postID] = shown.item.entry.id
            var copies: [StreamItem.Copy] = []
            for candidate in group.sorted(by: { $0.order < $1.order }) where !copies.contains(where: { $0.accountID == candidate.accountID }) {
                copies.append(.init(accountID: candidate.accountID, post: candidate.item.entry.post))
            }
            items.append(StreamItem(entry: shown.item.entry, date: shown.item.position, copies: copies))
        }
        // The order inside one account must survive equal times, so remember the row as well.
        var rows: [String: Int] = [:]
        for (row, candidate) in candidates.enumerated() where rows[candidate.item.entry.id] == nil { rows[candidate.item.entry.id] = row }
        return items.sorted { $0.date != $1.date ? $0.date > $1.date : rows[$0.entry.id, default: 0] < rows[$1.entry.id, default: 0] }
    }
}
