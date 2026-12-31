import Foundation
import Observation

/// A profile page in the right column (A10).
@MainActor @Observable
public final class ProfileModel {
    /// The account that looks and acts.
    public let accountID: Account.ID
    public private(set) var author: Author
    public private(set) var profile: Profile?
    public private(set) var entries: [TimelineEntry] = []
    public private(set) var isLoading = false
    public private(set) var hasMore = false
    public private(set) var problem: AccountError?
    public internal(set) var isChangingFollow = false

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var generation = 0

    init(author: Author, accountID: Account.ID, accounts: AccountStore) {
        self.author = author
        self.accountID = accountID
        self.accounts = accounts
    }

    var source: ProfileSource? {
        accounts.accounts.first { $0.id == accountID }.map { ProfileSource(account: $0, session: accounts.session(for: $0)) }
    }

    /// Only the person, without posts and without a page.
    func loadPerson() async throws {
        guard let source else { throw AccountError.loginExpired }
        let new = try await source.profile(of: author)
        (profile, author) = (new, new.author)
    }

    func load() {
        run { [self] source, isCurrent in
            let new = try await source.profile(of: author)
            guard isCurrent() else { return }
            profile = new
            author = new.author
            let page = try await source.posts(of: new, after: nil)
            guard isCurrent() else { return }
            entries = []
            add(page)
        }
    }

    public func loadMore() {
        guard hasMore, !isLoading, let profile else { return }
        run { [self] source, isCurrent in
            let page = try await source.posts(of: profile, after: cursor)
            guard isCurrent() else { return }
            add(page)
        }
    }

    private func add(_ page: TimelinePage) {
        var known = Set(entries.map(\.id))
        let new = page.entries.filter { known.insert($0.id).inserted }
        entries += new
        // The same place again would load forever.
        hasMore = page.nextCursor != nil && page.nextCursor != cursor && !(new.isEmpty && page.unreadable == 0)
        cursor = page.nextCursor
    }

    private func run(_ work: @escaping @MainActor (ProfileSource, () -> Bool) async throws -> Void) {
        guard let source else { return }
        loading?.cancel()
        generation += 1
        let current = generation
        isLoading = true
        problem = nil
        loading = Task {
            var failure: AccountError?
            do { try await work(source) { self.generation == current } } catch { failure = error as? AccountError ?? .noConnection }
            guard generation == current else { return }
            isLoading = false
            problem = failure
        }
    }

    func cancel() {
        loading?.cancel()
        generation += 1
        isLoading = false
    }

    func apply(_ relation: Relation) {
        guard var new = profile, let old = new.relation else { return }
        if old.isFollowing != relation.isFollowing { new.followers = max(0, new.followers + (relation.isFollowing ? 1 : -1)) }
        new.relation = relation
        profile = new
    }

    func update(_ id: Post.ID, _ change: (inout Post) -> Void) {
        for index in entries.indices where entries[index].post.id == id { change(&entries[index].post) }
    }

    func postDeleted(_ id: Post.ID) { entries.removeAll { $0.post.id == id } }

    func finishLoading() async { await loading?.value }
}

/// Who shared, liked or follows (A9, A10).
@MainActor @Observable
public final class PeopleModel {
    public let accountID: Account.ID
    public let kind: PeopleKind
    public private(set) var people: [Author] = []
    public private(set) var isLoading = false
    public private(set) var hasMore = true
    public private(set) var problem: AccountError?

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private var loading: Task<Void, Never>?
    private enum Place { case own(String?), origin(String?) }
    @ObservationIgnored private var place = Place.own(nil)

    init(kind: PeopleKind, accountID: Account.ID, accounts: AccountStore) {
        self.kind = kind
        self.accountID = accountID
        self.accounts = accounts
        place = start
    }

    /// The own server knows nothing about a post seen elsewhere only.
    private var start: Place {
        switch kind {
        case .likes(let post), .reposts(let post): post.reference == .remote ? .origin(nil) : .own(nil)
        case .followers, .following: .own(nil)
        }
    }

    /// Services often know only some of the people.
    public var isIncomplete: Bool { !hasMore && !isLoading && problem == nil && people.count < kind.total }

    func reload() {
        cancel()
        (people, place, hasMore) = ([], start, true)
        loadMore()
    }

    public func loadMore() {
        guard hasMore, !isLoading, let account = accounts.accounts.first(where: { $0.id == accountID }) else { return }
        let source = ProfileSource(account: account, session: accounts.session(for: account))
        isLoading = true
        problem = nil
        loading = Task {
            var failure: AccountError?
            do {
                if case .own(let cursor) = place {
                    let page = try await source.people(kind, after: cursor)
                    guard !Task.isCancelled else { return }
                    let isNew = add(page.people)
                    if let next = page.nextCursor, next != cursor, isNew { place = .own(next) } else { place = .origin(nil) }
                }
                if case .origin(let cursor) = place { try await askOrigin(account, after: cursor) }
            } catch { failure = error as? AccountError ?? .noConnection }
            guard !Task.isCancelled else { return }
            isLoading = false
            problem = failure
        }
    }

    /// Completes the list. If the server does not answer, the note about missing people remains.
    private func askOrigin(_ account: Account, after cursor: String?) async throws {
        let (post, reaction): (Post, Reaction)
        switch kind {
        case .likes(let liked): (post, reaction) = (liked, .like)
        case .reposts(let shared): (post, reaction) = (shared, .repost)
        case .followers, .following: hasMore = false; return
        }
        guard let origin = OriginServer(of: post, askedBy: account, transport: accounts.transport) else { hasMore = false; return }
        let page = try? await origin.people(reaction, after: cursor)
        guard !Task.isCancelled else { return }
        add(page?.people ?? [])
        if let next = page?.nextCursor, next != cursor, page?.people.isEmpty == false { place = .origin(next) } else { hasMore = false }
    }

    /// The same person may have a different handle host on another server, but not another page.
    @discardableResult
    private func add(_ list: [Author]) -> Bool {
        var ids = Set(people.map(\.id)), pages = Set(people.compactMap(\.webURL))
        let new = list.filter { person in
            let isKnownPage = person.webURL.map { !pages.insert($0).inserted } ?? false
            return ids.insert(person.id).inserted && !isKnownPage
        }
        people += new
        return !new.isEmpty
    }

    func cancel() {
        loading?.cancel()
        isLoading = false
    }

    func finishLoading() async { await loading?.value }
}
