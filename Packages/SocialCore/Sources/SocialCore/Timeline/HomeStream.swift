import Foundation
import Observation

/// Loads and holds the timelines: the common stream and the posts of each account (A2, A7, D-027).
@MainActor @Observable
public final class HomeStream {
    private var lists: [TimelineID: [StreamItem]] = [:]
    private var readings: [TimelineID: Reading] = [:]
    /// Accounts that could not be loaded last time, with the reason.
    public private(set) var problems: [Account.ID: AccountError] = [:]
    /// Stored posts are not read yet.
    public private(set) var isRestoring = true
    private var refreshing: [Account.ID: Task<Void, Never>] = [:]
    private var loadingOlder: Set<TimelineID> = []
    /// Changes when a timeline should show its reading position: after it was filled for the first time, or when another device read on.
    private var topRequests: [TimelineID: Int] = [:]

    @ObservationIgnored private let store: AccountStore
    @ObservationIgnored private let cache: (any StreamCaching)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var feeds: [Account.ID: LoadedFeed] = [:]
    @ObservationIgnored private var mergers: [TimelineID: StreamMerger] = [:]
    @ObservationIgnored private var pausedUntil: [Account.ID: Date] = [:]
    @ObservationIgnored private var batch = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var readingSave: Task<Void, Never>?
    /// Storing happens in order, one after the other.
    @ObservationIgnored private var lastSave: Task<Void, Never>?

    @ObservationIgnored private let shared: SharedReadings?
    /// Reading positions of another device that still have to be found in the lists (A20).
    @ObservationIgnored private var targets: [TimelineID: Reading] = [:]
    @ObservationIgnored private var moved: Set<TimelineID> = []
    /// Whoever scrolled here just now is reading; other devices have to wait.
    @ObservationIgnored private var lastMove = Date.distantPast
    static let quietSeconds = 10.0
    @ObservationIgnored private var nextLook: Task<Void, Never>?
    /// After a jump the list reports where it came to rest. That is not a reader, and must not go back to the other device.
    @ObservationIgnored private var settling: [TimelineID: Date] = [:]
    static let secondsToSettle = 1.0
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var moving: Set<TimelineID> = []
    /// Coming back sooner than this fetches nothing, so switching between apps spares the services.
    public static let secondsBetweenReturns = 60.0
    /// While the app stays open (D-035).
    public static let secondsBetweenLooks = 120.0
    /// Services may show a new post a little later; asked again after each of these.
    static let waitsForSent = [0, 2, 4, 8]

    /// At most this many pages to close the gap since the last refresh.
    static let maximumCatchUpPages = 20
    static let daysKept = 7

    /// - Parameters:
    ///   - cacheFile: stored posts and reading positions.
    ///   - shared: where the devices leave their reading positions; nil keeps this device on its own.
    ///   - device: tells this device from the others.
    public convenience init(store: AccountStore, cacheFile: URL, shared: (any SharedStorage)? = nil, device: String = "") {
        self.init(store: store, cache: SwiftDataStreamCache.open(at: cacheFile), shared: shared.map { SharedReadings(storage: $0, device: device) })
    }

    init(store: AccountStore, cache: (any StreamCaching)?, shared: SharedReadings? = nil, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.cache = cache
        self.now = now
        self.shared = shared
        shared?.storage.onChange { [weak self] in self?.catchUp() }
    }

    // MARK: Reading

    public func items(in timeline: TimelineID) -> [StreamItem] { lists[timeline] ?? [] }

    /// Post to show at the upper edge; nil means the top.
    public func position(in timeline: TimelineID) -> StreamItem.ID? {
        let items = items(in: timeline)
        return readings[timeline]?.index(in: items).map { items[$0].id }
    }

    /// New posts above the reading position that were not reached yet.
    public func newCount(in timeline: TimelineID) -> Int { readings[timeline]?.unseen.count ?? 0 }

    /// All posts above the reading position, read or not.
    public func aboveCount(in timeline: TimelineID) -> Int { readings[timeline]?.index(in: items(in: timeline)) ?? 0 }

    public func topRequest(in timeline: TimelineID) -> Int { topRequests[timeline] ?? 0 }

    /// Shows the newest post.
    public func goToTop(of timeline: TimelineID) {
        let items = items(in: timeline)
        guard let first = items.first else { return }
        var reading = readings[timeline]
        reading?.moveToTop(in: items)
        read(first.id, in: timeline)
        readings[timeline]?.newFrom = reading?.newFrom
        readings[timeline]?.hasSkipped = reading?.hasSkipped
        topRequests[timeline, default: 0] += 1
    }

    /// The oldest new post, with the line below it. Nil if there is nothing older to separate it from.
    public func newStart(in timeline: TimelineID) -> StreamItem.ID? {
        let items = items(in: timeline)
        return readings[timeline]?.mark(in: items).flatMap { $0 < items.count - 1 ? items[$0].id : nil }
    }

    /// The jump to the top passed new posts by, and the reader has not been back.
    public func hasSkipped(in timeline: TimelineID) -> Bool { readings[timeline]?.hasSkipped == true && newStart(in: timeline) != nil }

    /// Whether the next click leads to the new posts rather than to the top (D-036).
    public func stopsAtNew(in timeline: TimelineID) -> Bool { readings[timeline]?.stop(in: items(in: timeline)) != nil }

    /// First to where the new posts begin, then to the top.
    public func goUp(in timeline: TimelineID) {
        if stopsAtNew(in: timeline) { goToNew(in: timeline) } else { goToTop(of: timeline) }
    }

    /// Whether there is a beginning of the new posts, and the reader is not there.
    public func canGoToNew(in timeline: TimelineID) -> Bool {
        guard let start = newStart(in: timeline) else { return false }
        return start != position(in: timeline)
    }

    /// Shows the oldest post not reached yet; if there is none, the post at the line.
    public func goToNew(in timeline: TimelineID) {
        let items = items(in: timeline)
        guard let reading = readings[timeline], let index = reading.stop(in: items) ?? reading.mark(in: items) else { return }
        read(items[index].id, in: timeline)
        topRequests[timeline, default: 0] += 1
    }

    /// The reader scrolled; the post is now at the upper edge.
    public func read(_ id: StreamItem.ID, in timeline: TimelineID) {
        let items = items(in: timeline)
        guard var reading = readings[timeline], let index = items.firstIndex(where: { $0.id == id }) else { return }
        reading.move(to: index, in: items)
        guard reading != readings[timeline] else { return }
        if let end = settling[timeline], now() < end, !moving.contains(timeline) {
            readings[timeline] = reading
            return
        }
        reading.readAt = now()
        readings[timeline] = reading
        moved.insert(timeline)
        lastMove = now()
        // Whoever scrolls is reading: do not move the list any more.
        targets[timeline] = nil
        readingSave?.cancel()
        readingSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            saveReadings()
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { publishReadings() }
        }
    }

    // MARK: Loading

    /// Shows what is stored, then fetches once. Further calls do nothing.
    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        if let stored = try? await cache?.load() {
            let ids = Set(store.accounts.map(\.id))
            let limit = now().addingTimeInterval(-Double(Self.daysKept) * 86_400)
            for (id, var feed) in stored.feeds {
                guard ids.contains(id) else { persist { try await $0.remove(id) }; continue }
                let before = feed
                feed.trim(olderThan: limit)
                if feed != before { save(feed, id) }
                feeds[id] = feed
                batch = max(batch, feed.entries.map(\.batch).max() ?? 0)
            }
            for timeline in timelines { readings[timeline] = stored.readings[timeline.key] }
        }
        findTargets()
        rebuild(countingNew: false)
        goToTargets()
        isRestoring = false
        await refresh(.home)
    }

    public func isRefreshing(_ timeline: TimelineID) -> Bool { accounts(in: timeline).contains { refreshing[$0.id] != nil } }

    /// The app came to the front again or stays open (A7). Nothing moves on the screen, unless another device read on (A20).
    /// - Parameter seconds: does nothing if the last refresh is more recent.
    public func refreshAfterReturn(after seconds: Double = secondsBetweenReturns) async {
        shared?.storage.synchronize()
        catchUp()
        guard hasStarted, !isRestoring, now().timeIntervalSince(lastRefresh) >= seconds else { return }
        await refresh(.home)
    }

    /// Fetches until a post that was just sent is there (A13). It is never put in by hand: a known post on top of
    /// unknown ones would hide the gap below it.
    func showSent(_ id: Post.ID?, by accountID: Account.ID, delay: Duration) async {
        guard hasStarted, !isRestoring else { return }
        let atTop = timelines.filter { aboveCount(in: $0) == 0 }
        for wait in Self.waitsForSent {
            if wait > 0 { try? await Task.sleep(for: delay * wait) }
            await refresh(.account(accountID))
            guard let id, !Task.isCancelled else { return }
            guard feeds[accountID]?.entries.contains(where: { $0.entry.post.id == id }) == true else { continue }
            // Whoever was at the top sees it right away, unless that would skip something else.
            for timeline in atTop where !moving.contains(timeline) && aboveCount(in: timeline) == 1 && items(in: timeline).first?.id == id { goToTop(of: timeline) }
            return
        }
    }

    /// While the reader moves a list, fetched posts wait: arriving then, they would lose the place.
    public func setMoving(_ isMoving: Bool, _ timeline: TimelineID) {
        if isMoving { moving.insert(timeline) } else { moving.remove(timeline) }
    }

    /// The limit is for a movement whose end was never reported.
    private func standstill() async {
        for _ in 0..<200 where !moving.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Fetches what is new in this timeline. Every account shows up as soon as it answers; a slow one holds nobody back.
    public func refresh(_ timeline: TimelineID) async {
        if timeline == .home { lastRefresh = now() }
        let tasks = accounts(in: timeline).filter(isUsable).map { account in
            // A second call joins the running one.
            if let running = refreshing[account.id] { return running }
            let task = Task {
                await refresh(account)
                refreshing[account.id] = nil
            }
            refreshing[account.id] = task
            return task
        }
        for task in tasks { await task.value }
        beginReading()
        await follow()
    }

    /// Accounts were added, renewed or removed.
    public func accountsChanged() {
        let ids = Set(store.accounts.map(\.id))
        for id in Set(feeds.keys).union(refreshing.keys).subtracting(ids) {
            feeds[id] = nil
            problems[id] = nil
            pausedUntil[id] = nil
            persist { try await $0.remove(id) }
        }
        let valid = Set(timelines)
        targets = targets.filter { valid.contains($0.key) }
        for timeline in readings.keys where !valid.contains(timeline) { shared?.remove(timeline) }
        readings = readings.filter { valid.contains($0.key) }
        if ids.isEmpty { readings = [:] }
        lists = lists.filter { valid.contains($0.key) }
        mergers = mergers.filter { valid.contains($0.key) }
        rebuild(countingNew: false)
        saveReadings()
    }

    /// Shows a reaction of one account.
    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        guard var feed = feeds[accountID] else { return }
        let before = feed
        feed.update(id, change)
        guard feed != before else { return }
        feeds[accountID] = feed
        save(feed, accountID)
        rebuild(countingNew: false)
    }

    /// The service said that this post no longer exists (A8).
    func postDeleted(_ id: Post.ID) {
        for (accountID, var feed) in feeds {
            let before = feed
            feed.removePost(id)
            guard feed != before else { continue }
            feeds[accountID] = feed
            save(feed, accountID)
        }
        rebuild(countingNew: false)
        saveReadings()
    }

    /// Takes the posts of a person, and what they shared, out of the timeline of one account (A27).
    func hide(_ person: Author.ID, from accountID: Account.ID) {
        guard var feed = feeds[accountID] else { return }
        let before = feed
        feed.removePerson(person)
        guard feed != before else { return }
        feeds[accountID] = feed
        save(feed, accountID)
        rebuild(countingNew: false)
        saveReadings()
    }

    public func isLoadingOlder(_ timeline: TimelineID) -> Bool { loadingOlder.contains(timeline) }

    /// Whether scrolling down can bring more.
    public func hasOlder(in timeline: TimelineID) -> Bool {
        _ = lists
        return accounts(in: timeline).contains { problems[$0.id] == nil && !$0.needsLogin && feeds[$0.id]?.horizon != nil }
    }

    /// Loads until at least one more post appears, or everything is loaded.
    public func loadOlder(_ timeline: TimelineID) async {
        guard loadingOlder.insert(timeline).inserted else { return }
        defer { loadingOlder.remove(timeline) }
        let count = items(in: timeline).count
        for _ in 0..<5 {
            // The accounts that end first decide how far the stream reaches.
            let open = accounts(in: timeline).filter { isUsable($0) && problems[$0.id] == nil && feeds[$0.id]?.horizon != nil }
            guard let newest = open.compactMap({ feeds[$0.id]?.horizon }).max() else { break }
            await withTaskGroup { group in
                for account in open where feeds[account.id]?.horizon == newest { group.addTask { await self.loadOlder(account) } }
            }
            rebuild(countingNew: false)
            if items(in: timeline).count > count || Task.isCancelled { break }
        }
    }

    /// Finishes storing, before the app quits.
    public func flush() async {
        readingSave?.cancel()
        saveReadings()
        publishReadings()
        await lastSave?.value
    }

    // MARK: Details

    private var timelines: [TimelineID] { [.home] + store.accounts.map { .account($0.id) } }

    private func accounts(in timeline: TimelineID) -> [Account] {
        switch timeline {
        case .home: store.accounts
        case .account(let id): store.accounts.filter { $0.id == id }
        }
    }

    private func isUsable(_ account: Account) -> Bool {
        !account.needsLogin && (pausedUntil[account.id] ?? .distantPast) <= now()
    }

    private func isPresent(_ account: Account) -> Bool { store.accounts.contains { $0.id == account.id } }

    private func refresh(_ account: Account) async {
        let source = HomeFeed(account: account, session: store.session(for: account))
        do {
            var pages: [TimelinePage] = [], cursor: String?, connected = false
            repeat {
                let page = try await source.page(after: cursor)
                pages.append(page)
                let feed = feeds[account.id] ?? LoadedFeed()
                connected = feed.knowsAny(of: page)
                if feed.entries.isEmpty || page.entries.isEmpty || page.nextCursor == cursor { break }
                cursor = page.nextCursor
            } while !connected && cursor != nil && pages.count < Self.maximumCatchUpPages
            await standstill()
            guard isPresent(account) else { return }
            var feed = feeds[account.id] ?? LoadedFeed()
            batch += 1
            feed.prepend(pages, connected: connected, batch: batch)
            feeds[account.id] = feed
            problems[account.id] = nil
            save(feed, account.id)
        } catch {
            await standstill()
            note(error, account)
        }
        rebuild(countingNew: true)
        goToTargets()
        saveReadings()
    }

    private func loadOlder(_ account: Account) async {
        guard let cursor = feeds[account.id]?.cursor else { return }
        do {
            let page = try await HomeFeed(account: account, session: store.session(for: account)).page(after: cursor)
            // A refresh in between may have started over; then this page no longer fits.
            guard isPresent(account), var feed = feeds[account.id], feed.cursor == cursor else { return }
            batch += 1
            feed.appendOlder(page, batch: batch)
            feeds[account.id] = feed
            save(feed, account.id)
        } catch { note(error, account) }
    }

    private func note(_ error: any Error, _ account: Account) {
        guard !(error is CancellationError), isPresent(account) else { return }
        let problem = error as? AccountError ?? .noConnection
        problems[account.id] = problem
        if problem == .rateLimited { pausedUntil[account.id] = now().addingTimeInterval(5 * 60) }
    }

    /// Mixes all timelines anew. Readers stay where they are.
    private func rebuild(countingNew: Bool) {
        for timeline in timelines {
            let list = accounts(in: timeline).compactMap { account in
                feeds[account.id].map { (accountID: account.id, feed: $0, isReachable: problems[account.id] == nil && !account.needsLogin) }
            }
            let old = items(in: timeline)
            let new = mergers[timeline, default: StreamMerger()].merge(list)
            guard new != old else { continue }
            if var reading = readings[timeline] {
                reading.update(from: old, to: new, countingNew: countingNew)
                readings[timeline] = reading
            }
            lists[timeline] = new
        }
    }

    /// The first filling of a timeline starts at its top, with nothing counted as new.
    private func beginReading() {
        for timeline in timelines where readings[timeline] == nil {
            guard !isRefreshing(timeline), let first = items(in: timeline).first else { continue }
            readings[timeline] = Reading(at: first)
            topRequests[timeline, default: 0] += 1
            // New on this device: continue where another one stopped.
            if targets[timeline] == nil { targets[timeline] = shared?.other(timeline) }
        }
        saveReadings()
    }

    // MARK: Continuing from another device (A20)

    /// Looks for positions of other devices that are newer than the ones here.
    private func findTargets() {
        guard let shared else { return }
        for timeline in timelines {
            guard let other = shared.other(timeline), let time = other.readAt else { continue }
            if let own = readings[timeline]?.readAt, own > time {
                // An older position replaced ours, say from a device that was offline: put it right.
                moved.insert(timeline)
            } else if other.postID != readings[timeline]?.postID {
                targets[timeline] = other
            } else {
                readings[timeline]?.readAt = time
            }
        }
        if !isRestoring { publishReadings() }
    }

    /// Follows another device while the app is open, but never pulls the list away from a reader.
    private func catchUp() {
        guard hasStarted, !isRestoring, shared != nil else { return }
        nextLook?.cancel()
        guard moving.isEmpty, now().timeIntervalSince(lastMove) >= Self.quietSeconds else {
            nextLook = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.catchUp() }
            }
            return
        }
        findTargets()
        goToTargets()
        guard !targets.isEmpty else { return }
        Task {
            // A running refresh follows by itself when it is done.
            guard !timelines.contains(where: isRefreshing) else { return }
            let isNewer = targets.contains { timeline, target in items(in: timeline).first.map { $0.date < target.date } ?? true }
            if isNewer, now().timeIntervalSince(lastRefresh) >= Self.secondsBetweenReturns { await refresh(.home) } else { await follow() }
        }
    }

    /// Shows the positions whose posts are loaded.
    private func goToTargets(orNearest: Bool = false) {
        for (timeline, target) in targets where !moving.contains(timeline) {
            let items = items(in: timeline)
            guard var reading = readings[timeline],
                  let index = orNearest ? target.index(in: items) : items.firstIndex(where: { $0.id == target.postID }) else { continue }
            targets[timeline] = nil
            let isElsewhere = items[index].id != reading.postID
            reading.move(to: index, in: items)
            reading.readAt = target.readAt
            readings[timeline] = reading
            guard isElsewhere else { continue }
            settling[timeline] = now().addingTimeInterval(Self.secondsToSettle)
            topRequests[timeline, default: 0] += 1
        }
    }

    /// Loads back to where the other device stopped; if that post is gone, the next older one is shown.
    private func follow() async {
        for _ in 0..<10 {
            guard let target = targets[.home], let last = items(in: .home).last, last.date > target.date, hasOlder(in: .home) else { break }
            await loadOlder(.home)
            goToTargets()
        }
        goToTargets(orNearest: true)
        saveReadings()
    }

    private func publishReadings() {
        // Emptied first: publishing makes other devices answer, in tests even at once.
        let changed = moved
        moved = []
        for timeline in changed {
            guard let shared, let reading = readings[timeline] else { continue }
            // Someone read on elsewhere before this was sent.
            if let other = shared.other(timeline)?.readAt, other > reading.readAt ?? .distantPast { continue }
            shared.publish(reading, timeline)
        }
    }

    // MARK: Storing

    private func save(_ feed: LoadedFeed, _ id: Account.ID) { persist { try await $0.save(feed, for: id) } }

    private func saveReadings() {
        guard !isRestoring else { return }
        let all = Dictionary(uniqueKeysWithValues: readings.map { ($0.key.key, $0.value) })
        persist { try await $0.save(all) }
    }

    /// A failure costs only offline reading; the next change tries again.
    private func persist(_ work: @escaping @Sendable (any StreamCaching) async throws -> Void) {
        guard let cache else { return }
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            try? await work(cache)
        }
    }
}
