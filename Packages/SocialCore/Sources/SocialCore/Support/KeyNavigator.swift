import Foundation
import Observation

/// Moves through the columns with the keyboard (A28, D-039). Knows nothing about keys or views:
/// the app passes on the direction, the lists say what they contain.
@MainActor @Observable
public final class KeyNavigator {
    public enum Column: Sendable { case sidebar, list, page }
    /// `show` opens without leaving the list, `next` and `previous` lead through columns and the parts of a post.
    public enum Move: Sendable, CaseIterable { case left, right, up, down, open, show, next, previous, escape }

    /// Something inside a post that can be opened on its own, in reading order.
    public enum Part: Hashable, Comparable, Sendable { case sharer, author, action(Int), warning, link(Int), sensitive, media(Int), quote, card, original }

    /// What a list offers. The closures look at its model anew each time.
    public struct Rows {
        let ids: @MainActor () -> [String]
        let start: String?
        let show, open: @MainActor (String) -> Void
        let copies: @MainActor (String) -> [StreamItem.Copy]
        let says: @MainActor (String) -> [SpokenPiece]
        /// - Parameters:
        ///   - start: marked from the beginning, such as the chosen post of a conversation.
        ///   - show: brings a row into view.
        ///   - copies: the post of a row, for the menu; none for people and hashtags.
        ///   - says: what is read aloud before the post, or instead of it (A32).
        public init(ids: @escaping @MainActor () -> [String], start: String? = nil, copies: @escaping @MainActor (String) -> [StreamItem.Copy] = { _ in [] }, says: @escaping @MainActor (String) -> [SpokenPiece] = { _ in [] }, show: @escaping @MainActor (String) -> Void, open: @escaping @MainActor (String) -> Void) {
            (self.ids, self.start, self.copies, self.says, self.show, self.open) = (ids, start, copies, says, show, open)
        }
    }

    public private(set) var column = Column.list
    /// The mark is only shown to those who use the keys.
    private var isInUse = false
    private var marks: [Column: String] = [:]
    /// Part of the marked row on the right; nil is the whole row.
    public private(set) var part: Part?
    /// Columns whose mark was scrolled out of sight.
    private var outOfSight: Set<Column> = []
    @ObservationIgnored private var parts: [String: [Part: (owner: UUID, says: @MainActor () -> [SpokenPiece], open: @MainActor () -> Void)]] = [:]
    @ObservationIgnored private var lists: [Column: (owner: UUID, rows: Rows)] = [:]
    @ObservationIgnored private var visible: [Column: Set<String>] = [:]
    /// The page changed because of a key, so the column is already right.
    @ObservationIgnored private var expectsPage = false

    @ObservationIgnored private let detail: Detail
    /// Chooses the next (1) or previous (-1) entry of the sidebar.
    @ObservationIgnored public var stepInSidebar: (@MainActor (Int) -> Void)?
    /// The chosen entry of the sidebar, to be read aloud.
    @ObservationIgnored public var sidebarSays: (@MainActor () -> [SpokenPiece])?
    /// Stops reading aloud; false if nothing was being read.
    @ObservationIgnored public var stopReading: (@MainActor () -> Bool)?
    /// The keys must not end up in a hidden column. Asked with every key, as nothing tells when it is hidden.
    @ObservationIgnored public var sidebarIsVisible: @MainActor () -> Bool = { true }

    public init(detail: Detail) { self.detail = detail }

    public func isMarked(_ id: String, in column: Column) -> Bool { isInUse && self.column == column && marks[column] == id }

    /// The row whose parts Tab goes through.
    public var markedOnPage: String? { marks[.page] }

    public func isMarked(_ part: Part, of id: String) -> Bool { self.part == part && isMarked(id, in: .page) }

    /// The sidebar marks its chosen entry only then. After a click it is clear enough.
    public var isMovingInSidebar: Bool { isInUse && column == .sidebar }

    /// What the commands of the menu apply to: always something the reader can see.
    public var target: (copies: [StreamItem.Copy], isInList: Bool)? {
        guard let (rows, id, column) = focusedRow else { return nil }
        let copies = rows.copies(id)
        return copies.isEmpty ? nil : (copies, column == .list)
    }

    /// Without a mark on screen, it is the post that is open on the right.
    private var focusedRow: (rows: Rows, id: String, column: Column)? {
        let column = isInUse ? self.column : .page
        guard let rows = lists[column]?.rows, let id = isInUse ? marks[column] : rows.start, !isInUse || !outOfSight.contains(column), rows.ids().contains(id) else { return nil }
        return (rows, id, column)
    }

    /// What is read aloud: the part Tab has reached, else the whole row (A32).
    public var focus: (pieces: [SpokenPiece], post: Post?)? {
        if isMovingInSidebar { return sidebarSays.map { ($0(), nil) } }
        guard let (rows, id, column) = focusedRow else { return nil }
        if column == .page, let part, let says = parts[id]?[part]?.says() { return (says, nil) }
        let pieces = rows.says(id), post = rows.copies(id).first?.post
        return pieces.isEmpty && post == nil ? nil : (pieces, post)
    }

    // MARK: Lists

    public func register(_ rows: Rows, as column: Column, owner: UUID) {
        lists[column] = (owner, rows)
        visible[column] = nil
        outOfSight.remove(column)
        marks[column] = rows.start
        if column == .page { part = nil }
    }

    /// A list that is replaced may leave after the new one came.
    public func unregister(_ column: Column, owner: UUID) {
        guard lists[column]?.owner == owner else { return }
        (lists[column], visible[column], marks[column]) = (nil, nil, nil)
        if column == .page { part = nil }
    }

    /// A part of a row on the right appeared. What it does may change with each drawing, so this may be called again.
    public func offer(_ part: Part, of id: String, owner: UUID, says: @escaping @MainActor () -> [SpokenPiece] = { [] }, open: @escaping @MainActor () -> Void) { parts[id, default: [:]][part] = (owner, says, open) }

    public func withdraw(_ part: Part, of id: String, owner: UUID) {
        guard parts[id]?[part]?.owner == owner else { return }
        parts[id]?[part] = nil
        if parts[id]?.isEmpty == true { parts[id] = nil }
    }

    public func saw(_ ids: [String], in column: Column, owner: UUID) {
        guard lists[column]?.owner == owner else { return }
        visible[column] = Set(ids)
        noteSight(column)
    }

    /// Only touched when it changes, as scrolling would otherwise redraw the menu all the time.
    private func noteSight(_ column: Column) {
        let isGone = marks[column] != nil && current(column) == nil
        if isGone != outOfSight.contains(column) { if isGone { outOfSight.insert(column) } else { outOfSight.remove(column) } }
    }

    /// Something else was opened or closed on the right. After a click, the keys continue there.
    public func pageChanged() {
        if expectsPage { expectsPage = false; return }
        isInUse = false
        part = nil
        column = detail.canGoBack ? .page : .list
        if !detail.canGoBack, let id = detail.rootPostID, lists[.list]?.rows.ids().contains(id) == true { marks[.list] = id }
    }

    /// Somebody chose another entry of the sidebar with the mouse.
    public func leaveSidebar() { if column == .sidebar { column = .list } }

    /// The keys continue where the mouse was used, even if nothing opened.
    public func clicked(_ column: Column) {
        guard column != .page || detail.page != nil else { return }
        isInUse = false
        part = nil
        self.column = column
    }

    /// Out of the search field, to what it found.
    public func leaveField() {
        isInUse = true
        column = .list
        if !enter(.list), stepInSidebar != nil, sidebarIsVisible() { column = .sidebar }
    }

    /// The next entry that can be seen, also if the chosen one is folded away.
    public static func next<Item: Equatable>(after item: Item?, by distance: Int, in all: [Item], isVisible: (Item) -> Bool) -> Item? {
        guard let start = item.flatMap(all.firstIndex) else { return all.first(where: isVisible) }
        return distance > 0 ? all[(start + 1)...].first(where: isVisible) : all[..<start].last(where: isVisible)
    }

    // MARK: Moving

    /// - Returns: false if the key has no meaning here.
    @discardableResult
    public func press(_ move: Move) -> Bool {
        // Opening the marked post does not leave it.
        let staysThere = column == .list && [.show, .open, .right].contains(move)
        if !staysThere, stopReading?() == true, move == .escape { return true }
        isInUse = true
        if column == .sidebar, !sidebarIsVisible() { column = .list }
        switch (column, move) {
        case (.sidebar, .left): return false
        case (.sidebar, .escape): return false
        case (.sidebar, .previous): break
        case (.sidebar, .right), (.sidebar, .open), (.sidebar, .show), (.sidebar, .next):
            column = .list
            enter(.list)
        case (.sidebar, _):
            stepInSidebar?(move == .down ? 1 : -1)
        case (.list, .left):
            guard stepInSidebar != nil, sidebarIsVisible() else { return false }
            column = .sidebar
        case (.list, .previous):
            if stepInSidebar != nil, sidebarIsVisible() { column = .sidebar }
        case (.list, .next):
            // First to where the reader can see it.
            if current(.list) == nil, enter(.list) { break }
            guard detail.page != nil else { break }
            column = .page
            enter(.page)
        case (.list, .escape): return false
        case (.list, .show):
            guard let id = current(.list), let rows = lists[.list]?.rows else { return enter(.list) }
            changePage { rows.open(id) }
        case (.page, .next), (.page, .previous): stepThroughParts(forward: move == .next)
        case (.page, .escape):
            guard part != nil else { return false }
            part = nil
        case (.page, .left):
            part = nil
            if detail.canGoBack { changePage { detail.goBack() } } else { column = .list }
        case (_, .right), (_, .open), (_, .show):
            if column == .page, let part {
                // It may be gone, such as the button that revealed something.
                if let open = marks[.page].flatMap({ parts[$0]?[part]?.open }) { changePage(open) }
                break
            }
            guard let id = current(column), let rows = lists[column]?.rows else { return enter(column) }
            changePage { rows.open(id) }
            if detail.page != nil { column = .page }
        case (_, .up), (_, .down): return step(move == .down ? 1 : -1)
        }
        return true
    }

    /// For commands from the keyboard: what they open must not take the mark away.
    public func keepingPlace(_ change: () -> Void) { if isInUse { changePage(change) } else { change() } }

    private func changePage(_ change: () -> Void) {
        let before = detail.page
        change()
        guard detail.page != before else { return }
        expectsPage = true
        part = nil
    }

    /// The marked row, unless the reader has scrolled away from it.
    private func current(_ column: Column) -> String? {
        guard let id = marks[column], lists[column]?.rows.ids().contains(id) == true else { return nil }
        guard let visible = visible[column], !visible.isEmpty else { return id }
        return visible.contains(id) ? id : nil
    }

    @discardableResult
    private func enter(_ column: Column) -> Bool {
        if current(column) != nil { return true }
        let ids = lists[column]?.rows.ids() ?? []
        guard let first = ids.first(where: { visible[column]?.contains($0) == true }) ?? ids.first else { return false }
        marks[column] = first
        noteSight(column)
        return true
    }

    private func step(_ distance: Int) -> Bool {
        if column == .page { part = nil }
        guard let now = current(column), let rows = lists[column]?.rows, let index = rows.ids().firstIndex(of: now) else { return enter(column) }
        let ids = rows.ids(), next = ids[min(max(index + distance, 0), ids.count - 1)]
        marks[column] = next
        outOfSight.remove(column) // it is about to come into view
        rows.show(next)
        return true
    }

    /// After the last part, the whole row is marked again. Before the first one, the list comes.
    private func stepThroughParts(forward: Bool) {
        guard let id = current(.page) else {
            if forward { enter(.page) } else { column = .list }
            return
        }
        let all = (parts[id] ?? [:]).keys.sorted()
        if forward {
            part = if let now = part { all.first { $0 > now } } else { all.first }
        } else if let now = part { part = all.last { $0 < now } } else { column = .list }
    }
}
