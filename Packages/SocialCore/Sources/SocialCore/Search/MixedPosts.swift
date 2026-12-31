import Foundation
import Observation

/// Posts that several accounts find for the same question (A25), or a folder with several questions (A31), as one list.
///
/// The same post counts once, like in the stream. Nothing here enters the stream or has a reading position.
@MainActor @Observable
public final class MixedPosts {
    public enum Question: Hashable, Sendable {
        case text(String)
        /// Named without "#".
        case tag(String)
        /// One post behind a web address.
        case link(URL)
        /// What people write on the server of the account.
        case server
        /// The same on a server without an own account; the account finds its posts when they are needed.
        case foreignServer(String)
    }

    public struct Source: Hashable, Sendable {
        public let accountID: Account.ID, question: Question
    }

    /// nil in a folder.
    public nonisolated let question: Question?
    public private(set) var sources: [Source]
    /// The rest waits behind `shown` until every source has loaded that far back.
    private var all: [StreamItem] = []
    private var shown = 0
    public private(set) var isLoading = false
    public private(set) var failures: [Source: AccountError] = [:]
    /// Accounts that answered, but found nothing.
    public private(set) var emptyHanded: Set<Account.ID> = []
    /// Changes when a new list replaces the old one, so the view returns to the top.
    public private(set) var reloads = 0
    private var cursors: [Source: String] = [:]
    /// How far back each source has loaded.
    @ObservationIgnored private var oldest: [Source: Date] = [:]
    @ObservationIgnored private var seen: [Source: Set<Post.ID>] = [:]
    /// The old list stays until the first answer.
    @ObservationIgnored private var startsOver = false

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(_ question: Question, accountIDs: [Account.ID], accounts: AccountStore) {
        (self.question, sources, self.accounts) = (question, accountIDs.map { Source(accountID: $0, question: question) }, accounts)
    }

    /// A folder. It keeps the order of time across all sources, while search results only follow it page by page.
    init(sources: [Source], accounts: AccountStore) { (question, self.sources, self.accounts) = (nil, sources, accounts) }

    public var items: [StreamItem] { shown == all.count ? all : Array(all[..<shown]) }
    public var accountIDs: [Account.ID] {
        var known: Set<Account.ID> = []
        return sources.map(\.accountID).filter { known.insert($0).inserted }
    }
    public var problems: [Account.ID: AccountError] { Dictionary(failures.map { ($0.key.accountID, $0.value) }) { a, _ in a } }
    /// Sources that failed wait for `retry`.
    public var hasMore: Bool { cursors.contains { failures[$0.key] == nil } }

    public func reload() {
        cancel()
        (startsOver, failures, emptyHanded, cursors) = (true, [:], [], [:])
        load(sources.map { ($0, nil) })
    }

    public func loadMore() {
        guard !isLoading, hasMore else { return }
        let ready = sources.compactMap { source in failures[source] == nil ? cursors[source].map { (source, $0) } : nil }
        // Only who holds the others back; the rest has already loaded further.
        let limit = horizon
        load(question == nil ? ready.filter { oldest[$0.0] ?? .distantFuture >= limit } : ready)
    }

    /// Asks those again that did not answer.
    public func retry() {
        guard !isLoading else { return }
        load(sources.filter { failures[$0] != nil }.map { ($0, cursors[$0]) })
    }

    /// Older posts may still get company from a source that has not loaded that far.
    private var horizon: Date {
        guard question == nil else { return .distantPast }
        return cursors.keys.filter { failures[$0] == nil }.compactMap { oldest[$0] }.max() ?? .distantPast
    }

    private func load(_ requests: [(source: Source, cursor: String?)]) {
        let requests = requests.compactMap { request in
            accounts.accounts.first { $0.id == request.source.accountID }.map { (source: request.source, asked: SearchSource(account: $0, session: accounts.session(for: $0), transport: accounts.transport), cursor: request.cursor) }
        }
        guard !requests.isEmpty else { return }
        isLoading = true
        for request in requests { failures[request.source] = nil }
        // What was there before keeps its place; only the new part is sorted.
        let fixed = startsOver ? 0 : shown
        loading = Task {
            // Every child enters its own result. Collecting them with `for await` crashed in optimized builds (Swift 6.4).
            await withTaskGroup { group in
                // A slow account does not hold back the others.
                for (source, asked, cursor) in requests { group.addTask { await self.ask(asked, source, after: cursor, fixed: fixed) } }
            }
            if !Task.isCancelled { isLoading = false }
        }
    }

    private func ask(_ asked: SearchSource, _ source: Source, after cursor: String?, fixed: Int) async {
        let result: Result<TimelinePage, any Error>
        do { result = .success(try await asked.posts(source.question, after: cursor)) } catch { result = .failure(error) }
        if !Task.isCancelled { receive(result, from: source, after: cursor, fixed: fixed) }
    }

    private func receive(_ result: Result<TimelinePage, any Error>, from source: Source, after start: String?, fixed: Int) {
        guard sources.contains(source) else { return }
        // From `fixed` on, removals in the meantime only make the sorted part smaller.
        var fixed = min(fixed, shown)
        switch result {
        case .success(let page):
            if startsOver {
                (startsOver, all, shown, seen, oldest, fixed) = (false, [], 0, [:], [:], 0)
                reloads += 1
            }
            if start == nil, page.entries.isEmpty { emptyHanded.insert(source.accountID) } else { emptyHanded.remove(source.accountID) }
            var isNew = false
            for entry in page.entries {
                if seen[source, default: []].insert(entry.post.id).inserted { isNew = true }
                add(entry, from: source.accountID)
            }
            if let last = page.entries.last?.date { oldest[source] = min(last, oldest[source] ?? last) }
            // The same place or the same posts again would load forever.
            cursors[source] = page.nextCursor == start || (!isNew && page.unreadable == 0) ? nil : page.nextCursor
        case .failure(let error): failures[source] = error as? AccountError ?? .noConnection
        }
        guard !startsOver else { return }
        all = all[..<fixed] + all[fixed...].sorted { $0.date > $1.date }
        let limit = horizon
        shown = fixed + all[fixed...].prefix { $0.date >= limit }.count
    }

    private func add(_ entry: TimelineEntry, from id: Account.ID) {
        let copy = StreamItem.Copy(accountID: id, post: entry.post)
        guard let index = all.firstIndex(where: { $0.id == entry.post.id }) else {
            all.append(StreamItem(entry: entry, date: entry.date, copies: [copy]))
            return
        }
        // What an own server sent is better than what a foreign one did: it can be used right away.
        let isForeign = entry.post.reference == .remote
        if !isForeign, all[index].copies.contains(where: { $0.post.reference == .remote }) {
            all[index].copies.removeAll { $0.post.reference == .remote }
            all[index].entry.post = entry.post
        }
        guard !isForeign || all[index].copies.isEmpty, !all[index].copies.contains(where: { $0.accountID == id }) else { return }
        // In the order of the sidebar, whoever answers first.
        all[index].copies = (all[index].copies + [copy]).sorted { place($0.accountID) < place($1.accountID) }
    }

    private func remove(where isGone: (StreamItem) -> Bool) {
        shown -= all[..<shown].count(where: isGone)
        all.removeAll(where: isGone)
    }

    private func place(_ id: Account.ID) -> Int { sources.firstIndex { $0.accountID == id } ?? .max }

    func cancel() {
        loading?.cancel()
        isLoading = false
    }

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }), let copy = all[index].copies.firstIndex(where: { $0.accountID == accountID }) else { return }
        change(&all[index].copies[copy].post)
        change(&all[index].entry.post)
    }

    func postDeleted(_ id: Post.ID) { remove { $0.id == id } }

    func hide(_ person: Author.ID, from accountID: Account.ID) {
        for index in all.indices { all[index].copies.removeAll { $0.accountID == accountID && $0.post.author.id == person } }
        remove { $0.copies.isEmpty }
    }

    /// - Returns: false if no account is left.
    func keepOnly(_ ids: Set<Account.ID>) -> Bool {
        guard !sources.allSatisfy({ ids.contains($0.accountID) }) else { return true }
        sources.removeAll { !ids.contains($0.accountID) }
        for index in all.indices { all[index].copies.removeAll { !ids.contains($0.accountID) } }
        remove { $0.copies.isEmpty }
        cursors = cursors.filter { ids.contains($0.key.accountID) }
        failures = failures.filter { ids.contains($0.key.accountID) }
        emptyHanded.formIntersection(ids)
        return !sources.isEmpty
    }

    func finishLoading() async { await loading?.value }
}
