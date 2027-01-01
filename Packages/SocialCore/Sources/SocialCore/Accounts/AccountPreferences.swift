import Foundation
import Observation

/// Who may answer a post; only Bluesky and Eurosky know this.
public struct ReplyRule: Sendable, Hashable, Codable {
    public enum Group: String, Sendable, Hashable, Codable, CaseIterable { case mentioned, followers, following }

    public var isEveryone = false
    public var groups: Set<Group> = []
    /// Lists chosen at the service. The app keeps them, but offers no choice of its own.
    var lists: [String] = []

    public static let everyone = ReplyRule(isEveryone: true)
    public static let nobody = ReplyRule()
    public static func only(_ groups: Set<Group>) -> ReplyRule { ReplyRule(groups: groups) }
    public var hasLists: Bool { !lists.isEmpty }
}

/// Who may quote a post.
public enum QuoteRule: String, Sendable, Hashable, Codable, CaseIterable { case everyone = "public", followers, nobody }

/// What is set at the service for one account. The app reads it and never changes it (A33, D-057).
public struct AccountPreferences: Sendable, Equatable, Codable {
    public var visibility: Visibility?
    /// Own pictures always get a content warning. Nil: the service did not say, so it decides by itself.
    public var hidesPictures: Bool?
    public var language: String?
    public var replies = ReplyRule.everyone
    /// Nil: the service knows no such choice.
    public var quotes: QuoteRule?
    /// Mastodon: show the media of others in spite of a warning.
    var showsSensitiveMedia = false
    /// Bluesky and Eurosky: what was chosen for each label, such as "ignore" or "warn".
    var labels: [String: String] = [:]
    var allowsAdultContent = false
    /// Bluesky and Eurosky: pinned feeds and lists, in the chosen order.
    var pinned: [PinnedFeed] = []

    struct PinnedFeed: Sendable, Hashable, Codable { let uri: String, isList: Bool }

    /// Whether media that carry a content warning stay covered. Whatever is not clearly allowed does.
    public func covers(_ labels: [String]?) -> Bool {
        if showsSensitiveMedia { return false }
        guard let labels, !labels.isEmpty else { return true }
        return labels.contains { label in
            if Self.adultLabels.contains(label), !allowsAdultContent { return true }
            // Labels starting with "!" come from the service itself and cannot be switched off.
            return label.hasPrefix("!") || !["ignore", "show"].contains(self.labels[label == "gore" ? "graphic-media" : label] ?? "")
        }
    }

    private static let adultLabels: Set = ["porn", "sexual", "graphic-media", "gore"]

    // MARK: Loading

    static func load(_ account: Account, _ session: AccountSession) async throws -> AccountPreferences {
        switch account.service.network {
        case .activityPub:
            let answer = try await session.send(.get(account.server, "/api/v1/preferences"))
            // A server that does not know the address has nothing to say; that must not prevent posting.
            if [404, 405, 501].contains(answer.status) { return AccountPreferences() }
            try answer.check(refused: .notAllowed)
            guard let result = mastodon(answer.body) else { throw AccountError.unsupportedServer }
            return result
        case .atProto:
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.actor.getPreferences"))
            try answer.check(refused: .notAllowed)
            guard let result = atProto(answer.body) else { throw AccountError.unsupportedServer }
            return result
        }
    }

    static func mastodon(_ data: Data) -> AccountPreferences? {
        struct Answer: Decodable {
            let visibility, language, quotes, media: String?, sensitive: Bool?
            enum CodingKeys: String, CodingKey {
                case visibility = "posting:default:visibility", sensitive = "posting:default:sensitive", language = "posting:default:language"
                case quotes = "posting:default:quote_policy", media = "reading:expand:media"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                visibility = c.optional(String.self, .visibility)
                sensitive = c.optional(Bool.self, .sensitive)
                language = c.optional(String.self, .language)
                quotes = c.optional(String.self, .quotes)
                media = c.optional(String.self, .media)
            }
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        var result = AccountPreferences()
        result.visibility = [.everyone, .unlisted, .followers, .mentioned].first { $0.mastodonName == answer.visibility }
        result.hidesPictures = answer.sensitive
        result.language = answer.language?.nonEmpty
        result.quotes = answer.quotes.flatMap(QuoteRule.init)
        result.showsSensitiveMedia = answer.media == "show_all"
        return result
    }

    static func atProto(_ data: Data) -> AccountPreferences? {
        struct Rule: Decodable {
            let type: String, list: String?
            enum CodingKeys: String, CodingKey { case type = "$type", list }
        }
        struct Feed: Decodable { let type, value: String, pinned: Bool }
        struct Item: Decodable {
            let feeds: [Feed]
            let type: String?, label, visibility, labeler: String?, enabled: Bool?
            /// Missing means everyone, an empty list nobody.
            let replies: [Lossy<Rule>]?, quotes: [Lossy<Rule>]?
            enum CodingKeys: String, CodingKey {
                case type = "$type", label, visibility, enabled, feeds = "items", labeler = "labelerDid", replies = "threadgateAllowRules", quotes = "postgateEmbeddingRules"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.optional(String.self, .type)
                feeds = c.list(Feed.self, .feeds)
                label = c.optional(String.self, .label)
                visibility = c.optional(String.self, .visibility)
                labeler = c.optional(String.self, .labeler)
                enabled = c.optional(Bool.self, .enabled)
                replies = c.optional([Lossy<Rule>].self, .replies)
                quotes = c.optional([Lossy<Rule>].self, .quotes)
            }
        }
        struct Answer: Decodable { let preferences: [Item] }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        var result = AccountPreferences()
        result.quotes = .everyone
        for item in answer.preferences {
            switch item.type?.split(separator: "#").last {
            case "adultContentPref": result.allowsAdultContent = item.enabled == true
            case "savedFeedsPrefV2":
                result.pinned = item.feeds.filter { $0.pinned && ["feed", "list"].contains($0.type) }.map { PinnedFeed(uri: $0.value, isList: $0.type == "list") }
            case "contentLabelPref":
                // Choices for the labels of a single labeler say nothing about all others.
                if item.labeler == nil, let label = item.label, let choice = item.visibility { result.labels[label] = choice }
            case "postInteractionSettingsPref":
                if let rules = item.replies {
                    // A rule this version does not know lets in fewer people, never more.
                    result.replies = .nobody
                    for rule in rules.compactMap(\.value) {
                        switch rule.type.split(separator: "#").last {
                        case "mentionRule": result.replies.groups.insert(.mentioned)
                        case "followerRule": result.replies.groups.insert(.followers)
                        case "followingRule": result.replies.groups.insert(.following)
                        case "listRule": if let list = rule.list { result.replies.lists.append(list) }
                        default: break
                        }
                    }
                }
                if item.quotes?.isEmpty == false { result.quotes = .nobody }
            default: break
            }
        }
        return result
    }
}

/// The settings of all accounts, as last read. Each device keeps its own copy, so they also hold without a network.
@MainActor @Observable
public final class KnownPreferences {
    public private(set) var all: [Account.ID: AccountPreferences] = [:]
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var readAt: [Account.ID: Date] = [:]
    @ObservationIgnored private var loading: [Account.ID: Task<AccountPreferences, any Error>] = [:]
    @ObservationIgnored var now: () -> Date = Date.init
    static let pause = 15.0 * 60

    init(file: URL?) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode([Account.ID: AccountPreferences].self, from: data) else { return }
        all = stored
    }

    public subscript(id: Account.ID) -> AccountPreferences? { all[id] }

    /// What holds for this account. Asks the service if it is not known yet.
    func need(_ account: Account, _ session: AccountSession) async throws -> AccountPreferences {
        if let known = all[account.id] { return known }
        return try await read(account, session)
    }

    /// As it is now: read within the last minutes, or asked for.
    func current(_ account: Account, _ session: AccountSession, again: Bool) async throws -> AccountPreferences {
        if !again, let known = all[account.id], isFresh(account.id) { return known }
        return try await read(account, session)
    }

    /// Asks again, but not more often than every 15 minutes. Without an answer the old ones stay.
    func refresh(_ account: Account, _ session: AccountSession) async {
        if !isFresh(account.id) { _ = try? await read(account, session) }
    }

    private func isFresh(_ id: Account.ID) -> Bool { readAt[id].map { now().timeIntervalSince($0) < Self.pause } ?? false }

    private func read(_ account: Account, _ session: AccountSession) async throws -> AccountPreferences {
        if let running = loading[account.id] { return try await running.value }
        let task = Task { try await AccountPreferences.load(account, session) }
        loading[account.id] = task
        defer { if loading[account.id] == task { loading[account.id] = nil } }
        let new = try await task.value
        // The account may have been removed meanwhile.
        guard loading[account.id] == task else { return new }
        readAt[account.id] = now()
        if all[account.id] != new {
            all[account.id] = new
            save()
        }
        return new
    }

    func keepOnly(_ ids: Set<Account.ID>) {
        for id in Set(loading.keys).union(readAt.keys).subtracting(ids) { (loading[id], readAt[id]) = (nil, nil) }
        guard !Set(all.keys).isSubset(of: ids) else { return }
        all = all.filter { ids.contains($0.key) }
        save()
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: file, options: .atomic)
    }
}

extension Account {
    /// Where people change what holds for this account. Every ActivityPub server leads on from this address.
    public var settingsURL: URL? {
        service.network == .activityPub ? safeWebURL("https://\(server.host() ?? "")/settings") : safeWebURL("https://bsky.app/settings")
    }
}

extension AccountStore {
    /// Whether the accounts that received a post want its media covered. If they disagree, caution wins.
    public func coversMedia(of post: Post, for ids: [Account.ID]) -> Bool { post.isSensitive && covers(post.warningLabels, ids) }
    public func coversMedia(of post: QuotedPost, for ids: [Account.ID]) -> Bool { post.isSensitive && covers(post.warningLabels, ids) }

    private func covers(_ labels: [String]?, _ ids: [Account.ID]) -> Bool {
        ids.isEmpty || ids.contains { preferences[$0]?.covers(labels) ?? true }
    }

    /// At the start and on the return to the app.
    public func refreshPreferences() async {
        await withTaskGroup { group in
            for account in accounts where !account.needsLogin {
                let session = session(for: account)
                group.addTask { await self.preferences.refresh(account, session) }
            }
        }
    }
}
