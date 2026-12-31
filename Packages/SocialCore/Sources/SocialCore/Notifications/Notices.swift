import Foundation
import Observation

/// Notifications of all accounts in one list (A6). Loaded at launch and on request (D-027).
@MainActor @Observable
public final class Notices {
    struct Feed: Codable, Equatable {
        /// Newest first.
        var notices: [Notice] = []
        /// Everything up to here was seen on this Mac.
        var seen: Date
        var cursor: String?
        /// Read from disk; its place in the older pages is unknown, so the next answer replaces it.
        var isStored = false

        enum CodingKeys: CodingKey { case notices, seen }
        init(seen: Date) { self.seen = seen }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            notices = c.list(Notice.self, .notices)
            seen = try c.decode(Date.self, forKey: .seen)
            isStored = true
        }
    }

    public private(set) var items: [Notice] = []
    /// Not yet seen, shown as a number in the sidebar.
    public private(set) var newCount = 0
    /// Marked while the list is open, although they count as seen.
    public private(set) var highlighted: Set<Notice.ID> = []
    /// Accounts that could not be loaded last time, with the reason.
    public private(set) var problems: [Account.ID: AccountError] = [:]
    public private(set) var isLoadingOlder = false
    /// Changes with every refresh on request, so the view returns to the top.
    public private(set) var reloads = 0
    private var refreshing: [Account.ID: Task<Void, Never>] = [:]
    private var feeds: [Account.ID: Feed] = [:]

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var pausedUntil: [Account.ID: Date] = [:]
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var lastSave: Task<Void, Never>?

    /// At most this many pages to reach what was known before.
    static let maximumCatchUpPages = 5

    init(accounts: AccountStore, file: URL?, now: @escaping () -> Date = Date.init) {
        self.accounts = accounts
        self.file = file
        self.now = now
    }

    public var isRefreshing: Bool { !refreshing.isEmpty }

    public var hasOlder: Bool { accounts.accounts.contains { isOpenEnded($0) } }

    // MARK: Loading

    /// Shows what is stored, then fetches once. Further calls do nothing.
    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        if let file, let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode([Account.ID: Feed].self, from: data) {
            let limit = now().addingTimeInterval(-Double(HomeStream.daysKept) * 86_400)
            for (id, var feed) in stored where feeds[id] == nil && isPresent(id) {
                feed.notices.removeAll { $0.date < limit }
                feeds[id] = feed
            }
        }
        rebuild()
        await refresh()
    }

    /// The app came to the front again or stays open (A7): fetches without moving the list or taking its marks away.
    public func refreshAfterReturn(after seconds: Double = HomeStream.secondsBetweenReturns) async {
        guard hasStarted, now().timeIntervalSince(lastRefresh) >= seconds else { return }
        await fetch()
    }

    /// - Parameter id: only this account; nil for all.
    public func refresh(_ id: Account.ID? = nil) async {
        if id == nil {
            highlighted = []
            reloads += 1
        }
        await fetch(id)
    }

    private func fetch(_ id: Account.ID? = nil) async {
        if id == nil { lastRefresh = now() }
        let tasks = accounts.accounts.filter { (id == nil || $0.id == id) && isUsable($0) }.map { account in
            // A second call joins the running one.
            if let running = refreshing[account.id] { return running }
            let task = Task {
                await load(account)
                refreshing[account.id] = nil
            }
            refreshing[account.id] = task
            return task
        }
        for task in tasks { await task.value }
    }

    /// Loads until at least one more appears, or everything is loaded.
    public func loadOlder() async {
        guard !isLoadingOlder else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        let count = items.count
        for _ in 0..<5 {
            // The accounts that end first decide how far the list reaches.
            let open = accounts.accounts.filter(isOpenEnded)
            guard let newest = open.compactMap({ feeds[$0.id]?.notices.last?.date }).max() else { break }
            await withTaskGroup { group in
                for account in open where feeds[account.id]?.notices.last?.date == newest { group.addTask { await self.loadOlder(account) } }
            }
            rebuild()
            if items.count > count || Task.isCancelled { break }
        }
        save()
    }

    private func load(_ account: Account) async {
        let source = NoticeSource(account: account, session: accounts.session(for: account))
        let before = feeds[account.id]
        // Unseen ones that are only on disk must not get lost.
        let goal = before.map { $0.isStored ? $0.seen : $0.notices.first?.date ?? $0.seen }
        do {
            var fresh: [Notice] = [], cursor: String?, isConnected = false
            for _ in 0..<Self.maximumCatchUpPages {
                let page = try await source.page(after: cursor)
                let known = Set(fresh.map(\.id))
                fresh += page.notices.filter { !known.contains($0.id) }
                let isStuck = page.nextCursor == cursor
                cursor = isStuck || page.notices.isEmpty ? nil : page.nextCursor
                guard let goal, let last = fresh.last?.date else { break }
                isConnected = last <= goal
                if isConnected || cursor == nil { break }
            }
            guard isPresent(account.id) else { return }
            // The first filling counts nothing as new. An empty list may only be late (Pixelfed), so then the present counts.
            var feed = Feed(seen: feeds[account.id]?.seen ?? fresh.first?.date ?? now())
            feed.notices = fresh
            feed.cursor = cursor
            // What lies below the answer stays; within its range the answer is right, taken back reactions disappear.
            if isConnected, cursor != nil, let old = feeds[account.id], !old.isStored, let last = fresh.last?.date {
                let known = Set(fresh.map(\.id)), rest = old.notices.filter { $0.date <= last && !known.contains($0.id) }
                if !rest.isEmpty {
                    feed.notices += rest
                    feed.cursor = old.cursor
                }
            }
            feeds[account.id] = feed
            problems[account.id] = nil
        } catch { note(error, account) }
        rebuild()
        save()
    }

    private func loadOlder(_ account: Account) async {
        guard let cursor = feeds[account.id]?.cursor else { return }
        do {
            let page = try await NoticeSource(account: account, session: accounts.session(for: account)).page(after: cursor)
            // A refresh in between may have started over; then this page no longer fits.
            guard isPresent(account.id), var feed = feeds[account.id], feed.cursor == cursor else { return }
            let known = Set(feed.notices.map(\.id)), new = page.notices.filter { !known.contains($0.id) }
            feed.notices += new
            // The same place or nothing new again would load forever.
            feed.cursor = new.isEmpty || page.nextCursor == cursor ? nil : page.nextCursor
            feeds[account.id] = feed
        } catch { note(error, account) }
    }

    private func note(_ error: any Error, _ account: Account) {
        guard !(error is CancellationError), isPresent(account.id) else { return }
        let problem = error as? AccountError ?? .noConnection
        problems[account.id] = problem
        if problem == .rateLimited { pausedUntil[account.id] = now().addingTimeInterval(5 * 60) }
    }

    private func isPresent(_ id: Account.ID) -> Bool { accounts.accounts.contains { $0.id == id } }
    private func isUsable(_ account: Account) -> Bool { !account.needsLogin && (pausedUntil[account.id] ?? .distantPast) <= now() }
    private func isOpenEnded(_ account: Account) -> Bool { !account.needsLogin && problems[account.id] == nil && feeds[account.id]?.cursor != nil }

    // MARK: Seen

    /// The list is on screen: everything in it counts as seen, what was new stays marked.
    public func open() {
        isOpen = true
        rebuild()
        save()
    }

    public func close() {
        isOpen = false
        highlighted = []
    }

    // MARK: Changes from outside

    func accountsChanged() {
        let ids = Set(accounts.accounts.map(\.id))
        guard !Set(feeds.keys).union(problems.keys).isSubset(of: ids) else { return }
        feeds = feeds.filter { ids.contains($0.key) }
        problems = problems.filter { ids.contains($0.key) }
        pausedUntil = pausedUntil.filter { ids.contains($0.key) }
        rebuild()
        save()
    }

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        guard var feed = feeds[accountID] else { return }
        for index in feed.notices.indices where feed.notices[index].post?.id == id { change(&feed.notices[index].post!) }
        guard feed != feeds[accountID] else { return }
        feeds[accountID] = feed
        rebuild()
        save()
    }

    func postDeleted(_ id: Post.ID) {
        guard feeds.values.contains(where: { $0.notices.contains { $0.post?.id == id } }) else { return }
        for key in feeds.keys { feeds[key]?.notices.removeAll { $0.post?.id == id } }
        rebuild()
        save()
    }

    /// Somebody was muted or blocked (A27).
    func hide(_ person: Author.ID, from accountID: Account.ID) {
        guard feeds[accountID]?.notices.contains(where: { $0.person?.id == person }) == true else { return }
        feeds[accountID]?.notices.removeAll { $0.person?.id == person }
        rebuild()
        save()
    }

    // MARK: Details

    private func rebuild() {
        // Not further back than every account that can still load more, so nothing slips in between later.
        let horizon = accounts.accounts.filter(isOpenEnded).compactMap { feeds[$0.id]?.notices.last?.date }.max() ?? .distantPast
        let new = feeds.values.flatMap(\.notices).filter { $0.date >= horizon }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        if new != items { items = new }
        let unseen = items.filter { $0.date > feeds[$0.accountID]?.seen ?? .distantFuture }
        guard isOpen else {
            if newCount != unseen.count { newCount = unseen.count }
            return
        }
        highlighted.formUnion(unseen.map(\.id))
        newCount = 0
        // Newest first, so the last one written per account is the oldest; go the other way round.
        for notice in unseen.reversed() { feeds[notice.accountID]?.seen = notice.date }
    }

    /// Writing happens in order, away from the screen. A failure costs only offline reading.
    private func save() {
        guard let file, hasStarted else { return }
        let stored = feeds, previous = lastSave
        lastSave = Task.detached(priority: .utility) {
            await previous?.value
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(stored).write(to: file, options: .atomic)
        }
    }

    /// Finishes storing, before the app quits.
    public func flush() async { await lastSave?.value }
}
