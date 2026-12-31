import Foundation
import Observation

/// Searches people, hashtags and posts through all accounts or one (A25, D-031).
///
/// Nothing is sent while typing, only on request. The results stay while the app runs.
@MainActor @Observable
public final class SearchModel {
    public enum Kind: CaseIterable, Sendable { case posts, people, tags }

    public struct Person: Identifiable, Sendable {
        public let person: Author
        /// Accounts that found the person, in the order of the sidebar.
        public internal(set) var accountIDs: [Account.ID]
        public var id: Author.ID { person.id }
    }

    /// What is in the field.
    public var text = ""
    public var kind = Kind.posts
    /// nil asks all accounts.
    public private(set) var accountID: Account.ID?
    /// What the results belong to; nil before the first search.
    public private(set) var searched: String?
    public private(set) var posts: MixedPosts?
    public private(set) var people: [Person] = []
    public private(set) var tags: [String] = []
    public private(set) var isLoadingOthers = false
    public private(set) var problems: [Account.ID: AccountError] = [:]

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var foundPeople: [Account.ID: [Author]] = [:]
    @ObservationIgnored private var foundTags: [Account.ID: [String]] = [:]

    init(accounts: AccountStore) { self.accounts = accounts }

    /// The accounts that are asked.
    public var accountIDs: [Account.ID] { accountID.map { [$0] } ?? accounts.accounts.map(\.id) }
    public var isLoading: Bool { isLoadingOthers || posts?.isLoading == true }

    /// The post behind an address, once it is found.
    public var linked: StreamItem? { if case .link? = posts?.question { posts?.items.first } else { nil } }

    public func choose(_ accountID: Account.ID?) {
        guard accountID != self.accountID else { return }
        self.accountID = accountID
        if let searched { search(searched) }
    }

    /// Searches for what is in the field.
    public func start() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if query.hasPrefix("#") { kind = .tags } else if query.hasPrefix("@") { kind = .people } else if Self.link(query) != nil { kind = .posts }
        search(query)
    }

    public func reload() { if let searched { search(searched) } }

    public func clear() {
        cancel()
        (text, searched, posts, people, tags, problems) = ("", nil, nil, [], [], [:])
    }

    private func search(_ query: String) {
        cancel()
        let link = Self.link(query), ids = accountIDs
        (searched, people, problems) = (query, [], [:])
        (foundPeople, foundTags) = ([:], [:])
        // The word itself always works as a hashtag, even where the service has no list of them.
        tags = link == nil ? Self.tag(query).map { [$0] } ?? [] : []
        let found = MixedPosts(link.map(MixedPosts.Question.link) ?? .text(query), accountIDs: ids, accounts: accounts)
        posts = found
        found.reload()

        let sources = accounts.accounts.filter { ids.contains($0.id) }.map { SearchSource(account: $0, session: accounts.session(for: $0), transport: accounts.transport) }
        guard !sources.isEmpty else { return }
        isLoadingOthers = true
        loading = Task {
            // Every child enters its own result, see `MixedPosts`.
            await withTaskGroup { group in
                for source in sources {
                    group.addTask { await self.findPeople(query, source) }
                    if link == nil { group.addTask { await self.findTags(query, source) } }
                }
            }
            guard !Task.isCancelled else { return }
            isLoadingOthers = false
            // The address of a profile leads to a person.
            guard link != nil else { return }
            await found.finishLoading()
            if !Task.isCancelled, found.items.isEmpty, !people.isEmpty { kind = .people }
        }
    }

    private func findPeople(_ query: String, _ source: SearchSource) async {
        do {
            let found = try await source.people(query)
            guard !Task.isCancelled else { return }
            foundPeople[source.account.id] = found
            people = Self.mixed(foundPeople, accountIDs)
        } catch { if !Task.isCancelled { problems[source.account.id] = error as? AccountError ?? .noConnection } }
    }

    private func findTags(_ query: String, _ source: SearchSource) async {
        do {
            let found = try await source.tags(query)
            guard !Task.isCancelled else { return }
            foundTags[source.account.id] = found
            tags = Self.mixed(foundTags, accountIDs, first: Self.tag(query))
        } catch { if !Task.isCancelled { problems[source.account.id] = error as? AccountError ?? .noConnection } }
    }

    // MARK: Reading the question

    static func link(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace), let url = safeWebURL(text), url.scheme?.lowercased() == "https", url.path().count > 1 else { return nil }
        return url
    }

    nonisolated static func tag(_ text: String) -> String? {
        let name = String(text.drop { $0 == "#" || $0 == "＃" })
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), name.contains(where: { !$0.isNumber }) else { return nil }
        return name
    }

    // MARK: Mixing

    /// Every service puts its best results first, so the lists take turns.
    private static func turns<Value>(_ found: [Account.ID: [Value]], _ ids: [Account.ID]) -> [(id: Account.ID, value: Value)] {
        let lists = ids.compactMap { id in found[id].map { (id, $0) } }
        return (0..<(lists.map(\.1.count).max() ?? 0)).flatMap { row in lists.compactMap { id, list in row < list.count ? (id, list[row]) : nil } }
    }

    static func mixed(_ found: [Account.ID: [Author]], _ ids: [Account.ID]) -> [Person] {
        var people: [Person] = [], places: [Author.ID: Int] = [:]
        for (id, person) in turns(found, ids) {
            if let place = places[person.id] {
                if !people[place].accountIDs.contains(id) { people[place].accountIDs.append(id) }
            } else {
                places[person.id] = people.count
                people.append(Person(person: person, accountIDs: [id]))
            }
        }
        for index in people.indices { people[index].accountIDs.sort { ids.firstIndex(of: $0)! < ids.firstIndex(of: $1)! } }
        return people
    }

    static func mixed(_ found: [Account.ID: [String]], _ ids: [Account.ID], first: String?) -> [String] {
        var known: Set<String> = []
        return ((first.map { [$0] } ?? []) + turns(found, ids).map(\.value)).filter { !$0.isEmpty && known.insert($0.lowercased()).inserted }
    }

    // MARK: Changes from outside

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) { posts?.update(id, for: accountID, change) }
    func postDeleted(_ id: Post.ID) { posts?.postDeleted(id) }
    func hide(_ person: Author.ID, from accountID: Account.ID) { posts?.hide(person, from: accountID) }

    func accountsChanged() {
        let ids = Set(accounts.accounts.map(\.id))
        if let accountID, !ids.contains(accountID) {
            clear()
            self.accountID = nil
            return
        }
        if posts?.keepOnly(ids) == false { return clear() }
        for index in people.indices { people[index].accountIDs.removeAll { !ids.contains($0) } }
        people.removeAll { $0.accountIDs.isEmpty }
        problems = problems.filter { ids.contains($0.key) }
    }

    private func cancel() {
        loading?.cancel()
        posts?.cancel()
        isLoadingOthers = false
    }

    func finishLoading() async {
        await posts?.finishLoading()
        await loading?.value
    }
}
