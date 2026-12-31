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
    /// Bluesky and Eurosky: a pinned feed or list.
    case feed(uri: String, name: String)
    case list(uri: String, name: String)
    /// Newest posts with a hashtag, named without "#" (A23).
    case tag(String)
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

    // MARK: Pinned feeds

    /// In the order chosen at Bluesky. Feeds that no longer exist are left out.
    func pinned() async throws -> [BrowseTimeline] {
        let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.actor.getPreferences"))
        try answer.check(refused: .timelineUnavailable)
        guard let preferences = try? JSONDecoder().decode(Preferences.self, from: answer.body) else { throw AccountError.unsupportedServer }
        let items = preferences.preferences.flatMap(\.items).filter(\.pinned)
        let feeds = items.filter { $0.type == "feed" }.map(\.value), lists = items.filter { $0.type == "list" }.map(\.value)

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
            guard let name = names[item.value] else { return nil }
            return item.type == "list" ? .list(uri: item.value, name: name) : .feed(uri: item.value, name: name)
        }
    }

    private struct Preferences: Decodable {
        struct Item: Decodable { let type, value: String; let pinned: Bool }
        struct Preference: Decodable {
            /// Only filled for the saved feeds; other preferences are ignored.
            let items: [Item]
            enum CodingKeys: String, CodingKey { case type = "$type", items }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                items = c.optional(String.self, .type) == "app.bsky.actor.defs#savedFeedsPrefV2" ? c.list(Item.self, .items) : []
            }
        }
        let preferences: [Preference]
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

/// What each account offers beside its home timeline.
@MainActor @Observable
public final class Browser {
    private struct Key: Hashable { let accountID: Account.ID, timeline: BrowseTimeline }
    private var pinned: [Account.ID: [BrowseTimeline]] = [:]
    /// Accounts whose pinned feeds could not be loaded.
    private var failed: Set<Account.ID> = []
    @ObservationIgnored private var models: [Key: BrowseModel] = [:]
    @ObservationIgnored private var asking: Set<Account.ID> = []
    @ObservationIgnored private let accounts: AccountStore

    init(accounts: AccountStore) { self.accounts = accounts }

    public func timelines(of account: Account) -> [BrowseTimeline] {
        account.service.network == .activityPub ? [.explore, .server, .world] : pinned[account.id] ?? []
    }

    public func couldNotLoad(_ account: Account) -> Bool { failed.contains(account.id) }

    /// Asks once while the app runs, again on request.
    public func loadPinned(of account: Account, again: Bool = false) async {
        guard account.service.network == .atProto, again || pinned[account.id] == nil, asking.insert(account.id).inserted else { return }
        defer { asking.remove(account.id) }
        do {
            let new = try await BrowseSource(account: account, session: accounts.session(for: account)).pinned()
            guard accounts.accounts.contains(where: { $0.id == account.id }) else { return }
            pinned[account.id] = new
            failed.remove(account.id)
        } catch {
            if !(error is CancellationError) { failed.insert(account.id) }
        }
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
        failed.formIntersection(ids)
    }

    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        for model in models.values where model.accountID == accountID { model.update(id, change) }
    }

    func postDeleted(_ id: Post.ID) { models.values.forEach { $0.postDeleted(id) } }
    func hide(_ person: Author.ID, from accountID: Account.ID) { for model in models.values where model.accountID == accountID { model.hide(person) } }
}
