import Foundation

/// Answers of the Mastodon interface, also spoken by Pixelfed.
/// Only id, time and author are required; everything else may be missing.
struct MastodonStatus: Decodable {
    let id: String
    let uri: String?
    let url: URL?
    let createdAt: Date
    let account: MastodonAccount
    let content: String
    let spoilerText: String?
    let sensitive: Bool
    let visibility: String?
    let language: String?
    let inReplyToID: String?
    /// Number of the person answered.
    let inReplyToAccountID: String?
    let media: [MastodonMedia]
    let card: MastodonCard?
    let poll: Poll?
    let pollUnreadable: Bool
    /// Nil before Mastodon 4.5 and on Pixelfed.
    let canQuote: Bool?
    private struct Approval: Decodable { let current_user: String? }
    let quote: MastodonQuote?
    let reblog: Box?
    let reblogUnreadable: Bool
    let replies, reblogs, favourites: Int
    let favourited, reblogged: Bool

    /// Handles of the people addressed.
    let mentions: [String]
    private struct Mention: Decodable { let acct: String }

    /// A struct cannot contain itself directly.
    final class Box: Decodable {
        let status: MastodonStatus
        init(from decoder: Decoder) throws { status = try MastodonStatus(from: decoder) }
    }

    enum CodingKeys: String, CodingKey {
        case id, uri, url, account, content, sensitive, visibility, language, card, poll, quote, reblog, favourited, reblogged, mentions
        case quoteApproval = "quote_approval"
        case createdAt = "created_at", spoilerText = "spoiler_text", inReplyToID = "in_reply_to_id", inReplyToAccountID = "in_reply_to_account_id"
        case media = "media_attachments"
        case replies = "replies_count", reblogs = "reblogs_count", favourites = "favourites_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.identifier(.id)
        uri = c.optional(String.self, .uri)?.nonEmpty
        url = c.webURL(.url)
        createdAt = try c.date(.createdAt)
        account = try c.decode(MastodonAccount.self, forKey: .account)
        content = c.optional(String.self, .content) ?? ""
        spoilerText = c.optional(String.self, .spoilerText)?.nonEmpty
        sensitive = c.optional(Bool.self, .sensitive) ?? false
        visibility = c.optional(String.self, .visibility)
        language = c.optional(String.self, .language)?.nonEmpty
        inReplyToID = try? c.identifier(.inReplyToID)
        inReplyToAccountID = try? c.identifier(.inReplyToAccountID)
        mentions = c.list(Mention.self, .mentions).map(\.acct)
        media = c.list(MastodonMedia.self, .media)
        card = c.optional(MastodonCard.self, .card)
        poll = c.optional(MastodonPoll.self, .poll)?.poll
        pollUnreadable = poll == nil && c.contains(.poll) && (try? c.decodeNil(forKey: .poll)) == false
        canQuote = c.optional(Approval.self, .quoteApproval).map { ["automatic", "manual"].contains($0.current_user) }
        quote = c.optional(MastodonQuote.self, .quote)
        reblog = c.optional(Box.self, .reblog)
        reblogUnreadable = reblog == nil && c.contains(.reblog) && (try? c.decodeNil(forKey: .reblog)) == false
        replies = c.optional(Int.self, .replies) ?? 0
        reblogs = c.optional(Int.self, .reblogs) ?? 0
        favourites = c.optional(Int.self, .favourites) ?? 0
        favourited = c.optional(Bool.self, .favourited) ?? false
        reblogged = c.optional(Bool.self, .reblogged) ?? false
    }
}

struct MastodonAccount: Decodable {
    let id, username, acct, displayName: String
    let avatar, url: URL?
    /// Description as HTML.
    let note: String
    let posts, followers, following: Int

    enum CodingKeys: String, CodingKey {
        case id, username, acct, avatar, url, note, displayName = "display_name"
        case posts = "statuses_count", followers = "followers_count", following = "following_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.identifier(.id)
        acct = try c.decode(String.self, forKey: .acct)
        username = c.optional(String.self, .username) ?? acct
        displayName = c.optional(String.self, .displayName) ?? ""
        avatar = c.webURL(.avatar)
        note = c.optional(String.self, .note) ?? ""
        posts = c.optional(Int.self, .posts) ?? 0
        followers = c.optional(Int.self, .followers) ?? 0
        following = c.optional(Int.self, .following) ?? 0
        url = c.webURL(.url)
    }
}

struct MastodonMedia: Decodable {
    let type: String
    let url, previewURL: URL?
    let description: String?
    let aspect: Double?

    enum CodingKeys: String, CodingKey { case type, url, description, meta, previewURL = "preview_url" }
    struct Meta: Decodable {
        struct Size: Decodable { let width, height: Double? }
        let original: Size?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.optional(String.self, .type) ?? "unknown"
        url = c.webURL(.url)
        previewURL = c.webURL(.previewURL)
        description = c.optional(String.self, .description)?.nonEmpty
        let size = c.optional(Meta.self, .meta)?.original
        if let width = size?.width, let height = size?.height, width > 0, height > 0 { aspect = width / height } else { aspect = nil }
    }
}

struct MastodonCard: Decodable {
    let url: URL?
    let title, summary: String
    let image: URL?

    enum CodingKeys: String, CodingKey { case url, title, image, summary = "description" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.webURL(.url)
        title = c.optional(String.self, .title) ?? ""
        summary = c.optional(String.self, .summary) ?? ""
        image = c.webURL(.image)
    }
}

struct MastodonQuote: Decodable {
    let state: String?
    let status: MastodonStatus.Box?

    enum CodingKeys: String, CodingKey { case state, status = "quoted_status" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = c.optional(String.self, .state)
        status = c.optional(MastodonStatus.Box.self, .status)
    }
}
