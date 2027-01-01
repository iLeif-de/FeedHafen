import Foundation
import Observation

/// Timelines beside the home timeline (A12). They never enter the common stream.
public enum BrowseTimeline: Hashable, Sendable {
    /// Mastodon and Pixelfed: posts that are popular right now.
    case explore
    /// Mastodon and Pixelfed: posts written on the own server.
    case server
    /// Mastodon and Pixelfed: posts from all servers the own one knows.
    case world
    /// Bluesky and Eurosky: a pinned feed, or a list that is pinned or one's own.
    case feed(uri: String, name: String)
    case list(uri: String, name: String)
    /// Mastodon and its relatives: a list of one's own.
    case ownList(id: String, name: String)
    /// Newest posts with a hashtag, named without "#" (A23).
    case tag(String)

    /// A list of people, not a feed or a timeline of the server.
    var isList: Bool {
        switch self {
        case .list, .ownList: true
        default: false
        }
    }

    /// The same one, whatever its name is now.
    func isSame(as other: Self) -> Bool {
        switch (self, other) {
        case (.feed(let a, _), .feed(let b, _)), (.list(let a, _), .list(let b, _)), (.ownList(let a, _), .ownList(let b, _)): a == b
        default: self == other
        }
    }
}

struct BrowseSource: Sendable {
    let account: Account
    let session: AccountSession

    func page(_ timeline: BrowseTimeline, after cursor: String?) async throws -> TimelinePage {
        switch timeline {
        case .server, .world:
            var query = ["limit": "40"]
            query["max_id"] = cursor
            if timeline == .server { query["local"] = "true" } else if account.service == .pixelfed { query["remote"] = "true" }
            let answer = try await session.send(.get(account.server, "/api/v1/timelines/public", query))
            try answer.check(refused: .timelineUnavailable)
            guard let page = try? MastodonMapping(host: account.server.host() ?? "").timeline(from: answer.body, nextCursor: HomeFeed.nextCursor(answer, account.service))
            else { throw AccountError.unsupportedServer }
            // A timeline that is switched off looks like an empty one.
            if cursor == nil, page.entries.isEmpty, page.unreadable == 0, await isSwitchedOff(timeline) { throw AccountError.timelineUnavailable }
            return page
        case .explore:
            // Pixelfed offers one short selection, Mastodon pages counted by offset.
            let isPixelfed = account.service == .pixelfed
            var query = ["limit": isPixelfed ? "40" : "20"]
            if !isPixelfed { query["offset"] = cursor }
            let answer = try await session.send(.get(account.server, isPixelfed ? "/api/v1/discover/posts" : "/api/v1/trends/statuses", query))
            try answer.check(refused: .timelineUnavailable)
            struct Selection: Decodable { let posts: [Lossy<MastodonStatus>] }
            let list = isPixelfed ? (try? JSONDecoder().decode(Selection.self, from: answer.body))?.posts : try? JSONDecoder().decode([Lossy<MastodonStatus>].self, from: answer.body)
            guard let list else { throw AccountError.unsupportedServer }
            return MastodonMapping(host: account.server.host() ?? "").timeline(list, nextCursor: isPixelfed ? nil : HomeFeed.nextCursor(answer.headers["link"], parameter: "offset"))
        case .tag(let name):
            if account.service.network == .atProto {
                let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.searchPosts", ["q": "#\(name)", "sort": "latest", "limit": "50", "cursor": cursor].compactMapValues(\.self)))
                try answer.check(refused: .timelineUnavailable)
                guard let page = try? ATProtoMapping().search(from: answer.body) else { throw AccountError.unsupportedServer }
                return page
            }
            // The name comes from a stranger's post and must not change the address.
            guard !name.contains("/"), name != "..", name != "." else { throw AccountError.timelineUnavailable }
            let answer = try await session.send(.get(account.server, "/api/v1/timelines/tag/\(name)", ["limit": "40", "max_id": cursor].compactMapValues(\.self)))
            try answer.check(refused: .timelineUnavailable)
            guard let page = try? MastodonMapping(host: account.server.host() ?? "").timeline(from: answer.body, nextCursor: HomeFeed.nextCursor(answer, account.service))
            else { throw AccountError.unsupportedServer }
            return page
        case .ownList(let id, _):
            guard !id.contains("/"), id != "..", id != "." else { throw AccountError.timelineUnavailable }
            let answer = try await session.send(.get(account.server, "/api/v1/timelines/list/\(id)", ["limit": "40", "max_id": cursor].compactMapValues(\.self)))
            try answer.check(refused: .timelineUnavailable)
            guard let page = try? MastodonMapping(host: account.server.host() ?? "").timeline(from: answer.body, nextCursor: HomeFeed.nextCursor(answer, account.service))
            else { throw AccountError.unsupportedServer }
            return page
        case .feed(let uri, _): return try await atProto("app.bsky.feed.getFeed", ["feed": uri], cursor)
        case .list(let uri, _): return try await atProto("app.bsky.feed.getListFeed", ["list": uri], cursor)
        }
    }

    private func atProto(_ method: String, _ query: [String: String], _ cursor: String?) async throws -> TimelinePage {
        var query = query
        query["limit"] = "50"
        query["cursor"] = cursor
        let answer = try await session.send(.get(account.server, "/xrpc/\(method)", query))
        try answer.check(refused: .timelineUnavailable)
        guard let page = try? ATProtoMapping().timeline(from: answer.body) else { throw AccountError.unsupportedServer }
        return page
    }

    private func isSwitchedOff(_ timeline: BrowseTimeline) async -> Bool {
        struct Instance: Decodable {
            struct Configuration: Decodable {
                struct Access: Decodable { let live_feeds: [String: String]? }
                let timelines_access: Access?
            }
            let configuration: Configuration?
        }
        guard let answer = try? await session.send(.get(account.server, "/api/v2/instance")), answer.isSuccess,
              let instance = try? JSONDecoder().decode(Instance.self, from: answer.body) else { return false }
        return instance.configuration?.timelines_access?.live_feeds?[timeline == .server ? "local" : "remote"] == "disabled"
    }

    // MARK: Lists and pinned feeds

    /// In the order of the server. Without lists on offer there are none.
    func lists() async throws -> [BrowseTimeline] {
        struct List: Decodable {
            let id, title: String
            enum CodingKeys: String, CodingKey { case id, title }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                (id, title) = (try c.identifier(.id), try c.decode(String.self, forKey: .title))
            }
        }
        let answer = try await session.send(.get(account.server, "/api/v1/lists"))
        if [403, 404, 405, 501].contains(answer.status) { return [] }
        try answer.check(refused: .timelineUnavailable)
        guard let found = try? JSONDecoder().decode([Lossy<List>].self, from: answer.body) else { throw AccountError.unsupportedServer }
        return await ownOnes(found.compactMap(\.value).map { ($0.id, $0.title) }).map { .ownList(id: $0.id, name: $0.title) }
    }

    /// Friendica also answers with its built-in channels ("channel:foryou"), all groups ("group:12") and the circles it made itself,
    /// which stay empty. Channels made by the person have a number. Elsewhere an empty list stays: someone has just made it.
    private func ownOnes(_ lists: [(id: String, title: String)]) async -> [(id: String, title: String)] {
        guard lists.contains(where: { $0.id.hasPrefix("channel:") || $0.id.hasPrefix("group:") }) else { return lists }
        let own = lists.filter { list in list.id.allSatisfy(\.isNumber) || list.id.hasPrefix("channel:") && Int(list.id.dropFirst("channel:".count)) != nil }
        let empty = await withTaskGroup { group in
            for id in own.map(\.id) where id.allSatisfy(\.isNumber) { group.addTask { await isEmpty(id) ? id : nil } }
            return await group.reduce(into: Set<String>()) { if let id = $1 { $0.insert(id) } }
        }
        return own.filter { !empty.contains($0.id) }
    }

    private func isEmpty(_ list: String) async -> Bool {
        guard let answer = try? await session.send(.get(account.server, "/api/v1/lists/\(list)/accounts", ["limit": "1"])), answer.isSuccess,
              let people = try? JSONDecoder().decode([Lossy<MastodonAccountID>].self, from: answer.body) else { return false }
        return people.isEmpty
    }

    private struct MastodonAccountID: Decodable {}

    /// Bluesky and Eurosky: the lists of people this account made, pinned or not. Lists for muting and blocking are none to read.
    func ownPeopleLists() async throws -> [BrowseTimeline] {
        struct Answer: Decodable {
            struct List: Decodable { let uri, name, purpose: String }
            let lists: LossyList<List>, cursor: String?
        }
        var found: [BrowseTimeline] = [], cursor: String?
        // Nobody has that many; the limit only ends a service that never does.
        for _ in 0..<10 {
            let query = ["actor": String(account.id.dropFirst("atproto:".count)), "limit": "100", "cursor": cursor].compactMapValues(\.self)
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.graph.getLists", query))
            try answer.check(refused: .timelineUnavailable)
            guard let page = try? JSONDecoder().decode(Answer.self, from: answer.body) else { throw AccountError.unsupportedServer }
            found += page.lists.values.filter { $0.purpose == "app.bsky.graph.defs#curatelist" }.map { .list(uri: $0.uri, name: $0.name) }
            guard let next = page.cursor, next != cursor else { break }
            cursor = next
        }
        return found
    }

    /// In the order chosen at Bluesky. Feeds that no longer exist are left out.
    func named(_ items: [AccountPreferences.PinnedFeed]) async throws -> [BrowseTimeline] {
        let feeds = items.filter { !$0.isList }.map(\.uri), lists = items.filter(\.isList).map(\.uri)

        var names: [String: String] = [:]
        if !feeds.isEmpty {
            struct Generators: Decodable {
                struct Generator: Decodable { let uri, displayName: String }
                let feeds: LossyList<Generator>
            }
            // The service accepts a limited number per request.
            for start in stride(from: 0, to: feeds.count, by: 25) {
                let part = feeds[start..<min(start + 25, feeds.count)].map { URLQueryItem(name: "feeds", value: $0) }
                let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getFeedGenerators", items: part))
                try answer.check(refused: .timelineUnavailable)
                guard let found = try? JSONDecoder().decode(Generators.self, from: answer.body) else { throw AccountError.unsupportedServer }
                for feed in found.feeds.values { names[feed.uri] = feed.displayName }
            }
        }
        for uri in lists {
            struct Answer: Decodable { struct List: Decodable { let name: String }; let list: List }
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.graph.getList", ["list": uri, "limit": "1"]))
            if answer.isSuccess, let found = try? JSONDecoder().decode(Answer.self, from: answer.body) { names[uri] = found.list.name }
        }
        return items.compactMap { item in
            guard let name = names[item.uri] else { return nil }
            return item.isList ? .list(uri: item.uri, name: name) : .feed(uri: item.uri, name: name)
        }
    }
}

/// One such timeline while the app runs. It starts at the top and has no remembered position.
@MainActor @Observable
public final class BrowseModel {
    public let accountID: Account.ID
    public nonisolated let timeline: BrowseTimeline
    public private(set) var entries: [TimelineEntry] = []
    public private(set) var isLoading = false
    public private(set) var hasMore = false
    public private(set) var problem: AccountError?
    /// Changes with every reload, so the view returns to the top.
    public private(set) var reloads = 0

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(_ timeline: BrowseTimeline, accountID: Account.ID, accounts: AccountStore) {
        self.timeline = timeline
        self.accountID = accountID
        self.accounts = accounts
    }

    public func reload() { load(after: nil) }

    public func loadMore() {
        guard hasMore, let cursor else { return }
        load(after: cursor)
    }

    private func load(after start: String?) {
        guard !isLoading, let account = accounts.accounts.first(where: { $0.id == accountID }) else { return }
        let source = BrowseSource(account: account, session: accounts.session(for: account))
        isLoading = true
        problem = nil
        loading = Task {
            let result: Result<TimelinePage, any Error>
            do { result = .success(try await source.page(timeline, after: start)) } catch { result = .failure(error) }
            guard !Task.isCancelled else { return }
            isLoading = false
            switch result {
            case .success(let page):
                if start == nil {
                    entries = []
                    reloads += 1
                }
                var known = Set(entries.map(\.id))
                let new = page.entries.filter { known.insert($0.id).inserted }
                entries += new
                // The same place or the same posts again would load forever.
                hasMore = page.nextCursor != nil && page.nextCursor != start && !(new.isEmpty && page.unreadable == 0)
                cursor = page.nextCursor
            case .failure(let error): problem = error as? AccountError ?? .noConnection
            }
        }
    }

    func cancel() {
        loading?.cancel()
        isLoading = false
    }

    func update(_ id: Post.ID, _ change: (inout Post) -> Void) {
        for index in entries.indices where entries[index].post.id == id { change(&entries[index].post) }
    }

    func postDeleted(_ id: Post.ID) { entries.removeAll { $0.post.id == id } }
    func hide(_ person: Author.ID) { entries.removeAll { $0.isBy(person) } }

    func finishLoading() async { await loading?.value }
}

/// A list and the account it belongs to, as the sidebar shows it.
public struct OwnList: Hashable, Identifiable, Sendable {
    public let timeline: BrowseTimeline, accountID: Account.ID
    public var id: Self { self }

    public init(timeline: BrowseTimeline, accountID: Account.ID) { (self.timeline, self.accountID) = (timeline, accountID) }
}

/// What each account offers beside its home timeline.
@MainActor @Observable
public final class Browser {
    private struct Key: Hashable { let accountID: Account.ID, timeline: BrowseTimeline }
    /// Pinned feeds and own lists.
    private var pinned: [Account.ID: [BrowseTimeline]] = [:]
    /// Accounts whose pinned feeds could not be loaded.
    private var failed: Set<Account.ID> = []
    @ObservationIgnored private var models: [Key: BrowseModel] = [:]
    @ObservationIgnored private var asking: Set<Account.ID> = []
    @ObservationIgnored private var loadedAt: [Account.ID: Date] = [:]
    @ObservationIgnored var now: () -> Date = Date.init
    private static let pause: TimeInterval = 60
    @ObservationIgnored private let accounts: AccountStore

    init(accounts: AccountStore) { self.accounts = accounts }

    public func timelines(of account: Account) -> [BrowseTimeline] {
        (account.service.network == .activityPub ? [.explore, .server, .world] : []) + (pinned[account.id] ?? [])
    }

    /// The lists of all accounts, in the order of the accounts.
    public var lists: [OwnList] {
        accounts.accounts.flatMap { account in (pinned[account.id] ?? []).filter(\.isList).map { OwnList(timeline: $0, accountID: account.id) } }
    }

    public func couldNotLoad(_ account: Account) -> Bool { failed.contains(account.id) }

    /// Asks at most once a minute, or on request. Without an answer the known ones stay.
    public func loadPinned(of account: Account, again: Bool = false) async {
        let isFresh = loadedAt[account.id].map { now().timeIntervalSince($0) < Self.pause } ?? false
        // Pixelfed has lists, but no timelines of them.
        guard account.service != .pixelfed, again || !isFresh, asking.insert(account.id).inserted else { return }
        defer { asking.remove(account.id) }
        let isKnown = pinned[account.id] != nil
        do {
            let session = accounts.session(for: account)
            let source = BrowseSource(account: account, session: session)
            var new: [BrowseTimeline], isComplete = true
            if account.service.network == .activityPub { new = try await source.lists() } else {
                new = try await source.named(accounts.preferences.current(account, session, again: again || isKnown).pinned)
                do {
                    let own = try await source.ownPeopleLists()
                    new += own.filter { list in !new.contains { $0.isSame(as: list) } }
                } catch {
                    // The pinned ones are better than nothing, but not than what is already there.
                    if isKnown { return }
                    isComplete = false
                }
            }
            guard accounts.accounts.contains(where: { $0.id == account.id }) else { return }
            if pinned[account.id] != new { pinned[account.id] = new }
            if isComplete { loadedAt[account.id] = now() }
            failed.remove(account.id)
        } catch {
            if !isKnown, !(error is CancellationError) { failed.insert(account.id) }
        }
    }

    /// At the start, and on the return to the app: someone may have just made a list in the browser.
    public func refreshPinned() async {
        let asked = accounts.accounts.filter { !$0.needsLogin }
        await withTaskGroup { group in
            for account in asked { group.addTask { await self.loadPinned(of: account) } }
        }
    }

    /// The chosen list under its present name; nil if it or its account is gone.
    public func present(_ list: OwnList) -> OwnList? {
        guard let account = accounts.accounts.first(where: { $0.id == list.accountID }) else { return nil }
        return present(list.timeline, of: account).map { OwnList(timeline: $0, accountID: account.id) }
    }

    /// The chosen timeline under its present name; nil if it is gone.
    public func present(_ choice: BrowseTimeline, of account: Account) -> BrowseTimeline? {
        pinned[account.id] == nil ? choice : timelines(of: account).first { $0.isSame(as: choice) }
    }

    /// Kept while the app runs, so changing back and forth does not load again.
    public func model(_ timeline: BrowseTimeline, of accountID: Account.ID) -> BrowseModel {
        let key = Key(accountID: accountID, timeline: timeline)
        if let model = models[key] { return model }
        let model = BrowseModel(timeline, accountID: accountID, accounts: accounts)
        models[key] = model
        model.reload()
        return model
    }

    func accountsChanged() {
        let ids = Set(accounts.accounts.map(\.id))
        for (key, model) in models where !ids.contains(key.accountID) {
            model.cancel()
            models[key] = nil
        }
        pinned = pinned.filter { ids.contains($0.key) }
        loadedAt = loadedAt.filter { ids.contains($0.key) }
        failed.formIntersection(ids)
    }

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        for model in models.values where model.accountID == accountID { model.update(id, change) }
    }

    func postDeleted(_ id: Post.ID) { models.values.forEach { $0.postDeleted(id) } }
    func hide(_ person: Author.ID, from accountID: Account.ID) { for model in models.values where model.accountID == accountID { model.hide(person) } }
}
