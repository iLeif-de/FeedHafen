import Foundation

/// The common stream or the posts of one account. Each has its own reading position (A7).
public enum TimelineID: Hashable, Sendable {
    case home
    case account(Account.ID)

    /// Stored on disk, must not change.
    var key: String {
        switch self {
        case .home: "home"
        case .account(let id): "account:\(id)"
        }
    }
}

/// How far one timeline was read.
struct Reading: Sendable, Equatable, Codable {
    /// Post at the upper edge.
    var postID: Post.ID
    /// Finds the place again if the post is gone.
    var date: Date
    /// Fetched above the reading position and not reached yet.
    var unseen: Set<Post.ID> = []
    /// The oldest of the new posts; a line below it separates them from the known ones. Stays when they were reached.
    var newFrom: Post.ID?
    /// A jump to the top passed new posts by. The mark then waits for the reader to come back.
    /// Optional, so positions stored earlier stay readable.
    var hasSkipped: Bool?
    /// When someone last scrolled, here or on the device this position came from. Nil if nobody has yet.
    var readAt: Date?

    init(at item: StreamItem) { self.init(postID: item.id, date: item.date) }

    init(postID: Post.ID, date: Date) {
        self.postID = postID
        self.date = date
    }

    /// Where the position is in the list; the next older post if it was deleted, else the last one.
    func index(in items: [StreamItem]) -> Int? {
        items.firstIndex { $0.id == postID } ?? items.firstIndex { $0.date <= date } ?? items.indices.last
    }

    /// Everything from here down counts as seen. Scrolling back down therefore never raises the counter.
    mutating func move(to index: Int, in items: [StreamItem]) {
        postID = items[index].id
        date = items[index].date
        unseen.subtract(items[index...].map(\.id))
        if hasSkipped == true, let mark = mark(in: items), index >= mark { hasSkipped = nil }
    }

    /// Goes to the newest post, but remembers where the unread ones begin.
    mutating func moveToTop(in items: [StreamItem]) {
        guard !items.isEmpty else { return }
        if hasSkipped != true, let first = oldestUnseen(in: items), first > 0 {
            newFrom = items[first].id
            hasSkipped = true
        }
        move(to: 0, in: items)
    }

    /// Where the line is.
    func mark(in items: [StreamItem]) -> Int? { newFrom.flatMap { id in items.firstIndex { $0.id == id } } }

    private func oldestUnseen(in items: [StreamItem]) -> Int? { items.lastIndex { unseen.contains($0.id) } }

    /// Where someone who is further down wants to go first; nil if only the top is left.
    func stop(in items: [StreamItem]) -> Int? {
        guard let index = index(in: items), let mark = mark(in: items), index > mark + 1 else { return nil }
        return hasSkipped == true ? mark : oldestUnseen(in: items)
    }

    /// The list changed around the reader, who stays where they are.
    mutating func update(from old: [StreamItem], to new: [StreamItem], countingNew: Bool) {
        guard let index = index(in: new) else { return }
        let above = Set(new[..<index].map(\.id))
        let added = countingNew ? above.subtracting(old.map(\.id)) : []
        // Everything was reached: the new ones begin anew.
        if !added.isEmpty, unseen.isEmpty, hasSkipped != true { newFrom = nil }
        unseen.formUnion(added)
        unseen.formIntersection(above)
        // A slow account may add older ones; the marked post may have been deleted.
        let oldest = oldestUnseen(in: new), mark = mark(in: new)
        if mark == nil { hasSkipped = nil }
        if let oldest, oldest > mark ?? -1 { newFrom = new[oldest].id } else if mark == nil { newFrom = nil }
    }
}
