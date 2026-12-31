import Foundation

/// One notification in the form shared by all services (A6).
public struct Notice: Sendable, Hashable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case like, repost, reply, mention, quote, follow, followRequest, pollEnded, newPost, edited
        /// Somebody reacted to a post this account had shared.
        case likeOfShared, repostOfShared
        /// A kind the app does not know.
        case other
    }

    /// Numbers of the services are only unique per account.
    public let id: String
    public let accountID: Account.ID
    public let kind: Kind
    public let person: Author?
    /// The own post that got a reaction, or the post somebody wrote. Nil if there is none or it was deleted.
    public var post: Post?
    public let date: Date

    /// What somebody wrote is shown as a whole; reactions only name the post.
    public var showsWholePost: Bool {
        switch kind {
        case .reply, .mention, .quote, .pollEnded, .newPost, .edited: post != nil
        case .like, .repost, .likeOfShared, .repostOfShared, .follow, .followRequest, .other: false
        }
    }
}

struct NoticePage: Sendable {
    /// Newest first.
    var notices: [Notice]
    /// Where the next older page starts; nil at the end.
    var nextCursor: String?
}

/// Loads notifications of one account. Never tells the service that they were seen.
struct NoticeSource: Sendable {
    let account: Account
    let session: AccountSession

    func page(after cursor: String?) async throws -> NoticePage {
        switch account.service.network {
        case .activityPub: try await activityPub(cursor)
        case .atProto: try await atProto(cursor)
        }
    }

    private func notice(_ id: String, _ kind: Notice.Kind, _ person: Author?, _ post: Post?, _ date: Date) -> Notice {
        Notice(id: "\(account.id)#\(id)", accountID: account.id, kind: kind, person: person, post: post, date: date)
    }

    // MARK: Mastodon and Pixelfed

    private struct MastodonNotice: Decodable {
        let id, type: String
        let date: Date
        let account: MastodonAccount?
        let status: MastodonStatus?
        enum CodingKeys: String, CodingKey { case id, type, account, status, date = "created_at" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.identifier(.id)
            type = c.optional(String.self, .type) ?? ""
            date = try c.date(.date)
            account = c.optional(MastodonAccount.self, .account)
            status = c.optional(MastodonStatus.self, .status)
        }
    }

    private func activityPub(_ cursor: String?) async throws -> NoticePage {
        var query = ["limit": "40"]
        query["max_id"] = cursor
        let answer = try await session.send(.get(account.server, "/api/v1/notifications", query))
        try answer.check(refused: .notAllowed)
        guard let items = try? JSONDecoder().decode([Lossy<MastodonNotice>].self, from: answer.body) else { throw AccountError.unsupportedServer }
        let mapping = MastodonMapping(host: account.server.host() ?? "")
        let ownNumber = account.id.split(separator: "/").last.map(String.init)
        let notices = items.compactMap(\.value).map { item in
            var kind = Self.kind(item.type)
            // The service reports replies as mentions.
            if kind == .mention, let answered = item.status?.inReplyToAccountID, answered == ownNumber { kind = .reply }
            return notice(item.id, kind, item.account.map(mapping.author), item.status.map { mapping.post($0.reblog?.status ?? $0) }, item.date)
        }
        return NoticePage(notices: notices, nextCursor: HomeFeed.nextCursor(answer, account.service))
    }

    /// Pixelfed says "share" and "comment" in places where Mastodon has other names.
    private static func kind(_ type: String) -> Notice.Kind {
        switch type {
        case "favourite": .like
        case "reblog", "share": .repost
        case "mention": .mention
        case "comment": .reply
        case "quote": .quote
        case "follow": .follow
        case "follow_request": .followRequest
        case "poll": .pollEnded
        case "status": .newPost
        case "update", "quoted_update": .edited
        default: .other
        }
    }

    // MARK: Bluesky and Eurosky

    private struct ATProtoNotice: Decodable {
        struct Record: Decodable {
            /// The post that was liked or shared.
            let subject: String?
            private struct Reference: Decodable { let uri: String }
            enum CodingKeys: CodingKey { case subject }
            init(from decoder: Decoder) throws {
                subject = try decoder.container(keyedBy: CodingKeys.self).optional(Reference.self, .subject)?.uri
            }
        }
        let uri, reason: String
        let author: ATProtoProfile
        let record: Record?
        let date: Date
        enum CodingKeys: String, CodingKey { case uri, reason, author, record, date = "indexedAt" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            uri = try c.decode(String.self, forKey: .uri)
            reason = c.optional(String.self, .reason) ?? ""
            author = try c.decode(ATProtoProfile.self, forKey: .author)
            record = c.optional(Record.self, .record)
            date = try c.date(.date)
        }

        /// Address of the post it is about, whether written by the person or by this account.
        var postURI: String? {
            [uri, record?.subject].compactMap(\.self).first { $0.contains("/app.bsky.feed.post/") }
        }
    }

    private func atProto(_ cursor: String?) async throws -> NoticePage {
        struct Answer: Decodable { let notifications: [Lossy<ATProtoNotice>]; let cursor: String? }
        var query = ["limit": "50"]
        query["cursor"] = cursor
        let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.notification.listNotifications", query))
        try answer.check(refused: .notAllowed)
        guard let page = try? JSONDecoder().decode(Answer.self, from: answer.body) else { throw AccountError.unsupportedServer }
        let items = page.notifications.compactMap(\.value)
        let posts = try await posts(Set(items.compactMap(\.postURI)).sorted())
        let notices = items.map { item in
            notice("\(item.reason)#\(item.uri)", Self.kind(atProto: item.reason), ATProtoMapping().author(item.author), item.postURI.flatMap { posts[$0] }, item.date)
        }
        return NoticePage(notices: notices, nextCursor: page.cursor?.nonEmpty)
    }

    /// The service names only addresses; the posts themselves come separately, 25 at a time.
    private func posts(_ uris: [String]) async throws -> [String: Post] {
        struct Found: Decodable { let posts: [Lossy<ATProtoPostView>] }
        var result: [String: Post] = [:]
        for start in stride(from: 0, to: uris.count, by: 25) {
            let part = uris[start..<min(start + 25, uris.count)].map { URLQueryItem(name: "uris", value: $0) }
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getPosts", items: part))
            try answer.check(refused: .notAllowed)
            guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
            for view in found.posts.compactMap(\.value) { result[view.uri] = ATProtoMapping().post(view) }
        }
        return result
    }

    private static func kind(atProto reason: String) -> Notice.Kind {
        switch reason {
        case "like": .like
        case "repost": .repost
        case "like-via-repost": .likeOfShared
        case "repost-via-repost": .repostOfShared
        case "reply": .reply
        case "mention": .mention
        case "quote": .quote
        case "follow": .follow
        case "subscribed-post": .newPost
        default: .other
        }
    }
}
