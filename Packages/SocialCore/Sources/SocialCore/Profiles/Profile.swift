import Foundation

/// A person as seen by one of the accounts (A10).
public struct Profile: Sendable, Equatable {
    public var author: Author
    public var about: AttributedString
    public var posts, followers, following: Int
    /// nil for the account's own profile.
    public var relation: Relation?
    /// How the account's server refers to the person: a number, or the DID.
    let serverID: String
    public var isOwn: Bool { relation == nil }
}

public struct Relation: Sendable, Equatable {
    public var isFollowing = false
    /// The person still has to approve.
    public var isRequested = false
    public var followsMe = false
    /// ATProto needs this address to unfollow.
    var followURI: String?
    public var isMuted = false
    public var isBlocked = false
    /// ATProto needs this address to unblock.
    var blockURI: String?
    /// The service tells about new posts of this person (A29).
    var isNotifying = false
    var whoMayBeNotified = Audience.followers

    enum Audience { case followers, mutuals, nobody, unsupported }

    public enum Bell: Sendable { case on, off, notFollowing, notAllowed, unsupported }

    public var bell: Bell {
        if isNotifying { return .on }
        if whoMayBeNotified == .unsupported { return .unsupported }
        guard isFollowing else { return .notFollowing }
        return whoMayBeNotified == .followers || (whoMayBeNotified == .mutuals && followsMe) ? .off : .notAllowed
    }

    public func has(_ restriction: Restriction) -> Bool { restriction == .mute ? isMuted : isBlocked }
}

/// Keeps somebody out of sight, at the service (A27).
public enum Restriction: Sendable, CaseIterable { case mute, block }

public enum PeopleKind: Sendable, Equatable {
    case likes(Post), reposts(Post), followers(Profile), following(Profile)

    /// Number the service states; its list may be shorter.
    public var total: Int {
        switch self {
        case .likes(let post): post.counts.likes
        case .reposts(let post): post.counts.reposts
        case .followers(let profile): profile.followers
        case .following(let profile): profile.following
        }
    }
}

struct PeoplePage: Sendable {
    var people: [Author]
    var nextCursor: String?
}

/// Loads profiles and lists of people through one account.
struct ProfileSource: Sendable {
    let account: Account
    let session: AccountSession

    private var host: String { account.server.host() ?? "" }
    private var mastodon: MastodonMapping { MastodonMapping(host: host) }

    private func get<Value: Decodable>(_ type: Value.Type, _ path: String, _ query: [String: String]) async throws -> (Value, HTTPAnswer) {
        let answer = try await session.send(.get(account.server, path, query))
        try answer.check(refused: .notAllowed)
        guard let value = try? JSONDecoder().decode(type, from: answer.body) else { throw AccountError.unsupportedServer }
        return (value, answer)
    }

    // MARK: Profile

    func profile(of author: Author) async throws -> Profile {
        switch account.service.network {
        case .activityPub:
            // Numbers differ between servers, so the handle leads the way. Own users are known without the host.
            let suffix = "@\(host)"
            let handle = author.handle.lowercased().hasSuffix(suffix.lowercased()) ? String(author.handle.dropLast(suffix.count)) : author.handle
            let answer = try await session.send(.get(account.server, "/api/v1/accounts/lookup", ["acct": handle]))
            let person: MastodonAccount
            if [400, 404, 410].contains(answer.status) {
                person = try await search(author)
            } else {
                try answer.check(refused: .notAllowed)
                guard let known = try? JSONDecoder().decode(MastodonAccount.self, from: answer.body) else { throw AccountError.unsupportedServer }
                person = known
            }
            var relation: Relation?
            if account.id != "activitypub:\(host)/\(person.id)" { relation = try await self.relation(person.id) }
            return Profile(author: mastodon.author(person), about: HTMLText.parse(person.note, dropQuoteFallback: false),
                           posts: person.posts, followers: person.followers, following: person.following,
                           relation: relation, serverID: person.id)
        case .atProto:
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.actor.getProfile", ["actor": author.id]))
            if answer.status == 400 { throw AccountError.accountNotFound }
            try answer.check(refused: .notAllowed)
            guard let person = try? JSONDecoder().decode(ATProtoDetailedProfile.self, from: answer.body) else { throw AccountError.unsupportedServer }
            var relation: Relation?
            if account.id != "atproto:\(person.basic.did)" {
                relation = Relation(isFollowing: person.follow != nil, followsMe: person.followedBy, followURI: person.follow,
                                    isMuted: person.isMuted, isBlocked: person.block != nil, blockURI: person.block,
                                    isNotifying: person.isNotifying, whoMayBeNotified: person.audience)
            }
            return Profile(author: ATProtoMapping().author(person.basic), about: AttributedString(person.about),
                           posts: person.posts, followers: person.followers, following: person.following,
                           relation: relation, serverID: person.basic.did)
        }
    }

    /// Lets the server fetch somebody it has not heard of yet.
    private func search(_ author: Author) async throws -> MastodonAccount {
        struct Found: Decodable { let accounts: [Lossy<MastodonAccount>] }
        let answer = try await session.send(.get(account.server, "/api/v2/search", ["q": "@\(author.handle)", "resolve": "true", "type": "accounts", "limit": "5"]))
        try answer.check(refused: .accountNotFound)
        guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
        // Never somebody with a similar name.
        guard let same = found.accounts.compactMap(\.value).first(where: { mastodon.author($0).id == author.id || ($0.url != nil && $0.url == author.webURL) })
        else { throw AccountError.accountNotFound }
        return same
    }

    private func relation(_ id: String) async throws -> Relation {
        let (list, _) = try await get([MastodonRelation].self, "/api/v1/accounts/relationships", ["id[]": id])
        guard let first = list.first else { throw AccountError.unsupportedServer }
        return first.shared
    }

    /// Posts of the person; replies only in the own profile.
    func posts(of profile: Profile, after cursor: String?) async throws -> TimelinePage {
        switch account.service.network {
        case .activityPub:
            var query = ["limit": "20"]
            query["max_id"] = cursor
            if !profile.isOwn { query["exclude_replies"] = "true" }
            let answer = try await session.send(.get(account.server, "/api/v1/accounts/\(try ConversationSource.number(profile.serverID))/statuses", query))
            try answer.check(refused: .notAllowed)
            guard let page = try? mastodon.timeline(from: answer.body, nextCursor: HomeFeed.nextCursor(answer, account.service)) else { throw AccountError.unsupportedServer }
            return page
        case .atProto:
            var query = ["actor": profile.serverID, "limit": "30", "filter": profile.isOwn ? "posts_with_replies" : "posts_no_replies"]
            query["cursor"] = cursor
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getAuthorFeed", query))
            try answer.check(refused: .notAllowed)
            guard let page = try? ATProtoMapping().timeline(from: answer.body) else { throw AccountError.unsupportedServer }
            return page
        }
    }

    // MARK: People

    func people(_ kind: PeopleKind, after cursor: String?) async throws -> PeoplePage {
        switch account.service.network {
        case .activityPub:
            let path = switch kind {
            case .likes(let post): "statuses/\(try number(post))/favourited_by"
            case .reposts(let post): "statuses/\(try number(post))/reblogged_by"
            case .followers(let profile): "accounts/\(try ConversationSource.number(profile.serverID))/followers"
            case .following(let profile): "accounts/\(try ConversationSource.number(profile.serverID))/following"
            }
            let isPixelfed = account.service == .pixelfed
            var query = ["limit": "40"]
            query[isPixelfed ? "cursor" : "max_id"] = cursor
            let (list, answer) = try await get([Lossy<MastodonAccount>].self, "/api/v1/\(path)", query)
            // Pixelfed names the older page "prev" and uses another parameter.
            let next = isPixelfed ? HomeFeed.nextCursor(answer.headers["link"], relation: "prev", parameter: "cursor") : HomeFeed.nextCursor(answer.headers["link"])
            return PeoplePage(people: list.compactMap(\.value).map(mastodon.author), nextCursor: next)
        case .atProto:
            var query = ["limit": "50"]
            query["cursor"] = cursor
            let method: String
            switch kind {
            case .likes(let post): (method, query["uri"]) = ("feed.getLikes", try uri(post))
            case .reposts(let post): (method, query["uri"]) = ("feed.getRepostedBy", try uri(post))
            case .followers(let profile): (method, query["actor"]) = ("graph.getFollowers", profile.serverID)
            case .following(let profile): (method, query["actor"]) = ("graph.getFollows", profile.serverID)
            }
            let (page, _) = try await get(ATProtoPeople.self, "/xrpc/app.bsky.\(method)", query)
            return PeoplePage(people: page.people.map(ATProtoMapping().author), nextCursor: page.cursor?.nonEmpty)
        }
    }

    private func number(_ post: Post) throws -> String {
        guard case .mastodon(let id) = post.reference else { throw AccountError.unsupportedServer }
        return try ConversationSource.number(id)
    }

    private func uri(_ post: Post) throws -> String {
        guard case .atProto(let uri, _) = post.reference else { throw AccountError.unsupportedServer }
        return uri
    }

    // MARK: Following (A11)

    func setFollow(_ isOn: Bool, _ profile: Profile) async throws -> Relation {
        var relation = profile.relation ?? Relation()
        switch account.service.network {
        case .activityPub:
            let id = try ConversationSource.number(profile.serverID)
            let answer = try await session.send(.post(account.server, "/api/v1/accounts/\(id)/\(isOn ? "follow" : "unfollow")"))
            if answer.status == 404 || answer.status == 410 { throw AccountError.accountNotFound }
            try answer.check(refused: .notAllowed)
            if let new = try? JSONDecoder().decode(MastodonRelation.self, from: answer.body) { return new.shared }
            return try await self.relation(id)
        case .atProto:
            let records = ATProtoRecords(account: account, session: session), collection = "app.bsky.graph.follow"
            if isOn {
                relation.followURI = try await records.create(collection, subject: profile.serverID)
            } else {
                try await records.delete(relation.followURI, from: collection)
                relation.followURI = nil
                // The bell belongs to following. If it cannot be turned off, the unfollowing still counts.
                if relation.isNotifying, (try? await subscribe(false, profile)) != nil { relation.isNotifying = false }
            }
            relation.isFollowing = isOn
            return relation
        }
    }

    // MARK: New posts of a person (A29)

    /// Only for people this account follows: at Mastodon the same call would follow them.
    func setNotify(_ isOn: Bool, _ profile: Profile) async throws -> Relation {
        guard var relation = profile.relation, relation.bell == (isOn ? .off : .on) else { throw AccountError.notAllowed }
        switch account.service.network {
        case .activityPub:
            let id = try ConversationSource.number(profile.serverID)
            let answer = try await session.send(.post(account.server, "/api/v1/accounts/\(id)/follow", ["notify": isOn]))
            if answer.status == 404 || answer.status == 410 { throw AccountError.accountNotFound }
            try answer.check(refused: .notAllowed)
            if let new = try? JSONDecoder().decode(MastodonRelation.self, from: answer.body) { return new.shared }
            return try await self.relation(id)
        case .atProto:
            try await subscribe(isOn, profile)
            relation.isNotifying = isOn
            return relation
        }
    }

    private func subscribe(_ isOn: Bool, _ profile: Profile) async throws {
        struct Wish: Encodable {
            struct Kinds: Encodable { let post, reply: Bool }
            let subject: String
            let activitySubscription: Kinds
        }
        let wish = Wish(subject: profile.serverID, activitySubscription: .init(post: isOn, reply: false))
        try await session.send(.post(account.server, "/xrpc/app.bsky.notification.putActivitySubscription", wish)).check(refused: .notAllowed)
    }

    // MARK: Muting and blocking (A27)

    func set(_ restriction: Restriction, _ isOn: Bool, _ profile: Profile) async throws -> Relation {
        var relation = profile.relation ?? Relation()
        switch account.service.network {
        case .activityPub:
            let id = try ConversationSource.number(profile.serverID)
            let action = (isOn ? "" : "un") + (restriction == .mute ? "mute" : "block")
            let answer = try await session.send(.post(account.server, "/api/v1/accounts/\(id)/\(action)"))
            if answer.status == 404 || answer.status == 410 { throw AccountError.accountNotFound }
            try answer.check(refused: .notAllowed)
            if let new = try? JSONDecoder().decode(MastodonRelation.self, from: answer.body) { return new.shared }
            return try await self.relation(id)
        case .atProto:
            switch restriction {
            case .mute:
                let answer = try await session.send(.post(account.server, "/xrpc/app.bsky.graph.\(isOn ? "muteActor" : "unmuteActor")", ["actor": profile.serverID]))
                try answer.check(refused: .notAllowed)
                relation.isMuted = isOn
            case .block:
                let records = ATProtoRecords(account: account, session: session), collection = "app.bsky.graph.block"
                if isOn {
                    relation.blockURI = try await records.create(collection, subject: profile.serverID)
                } else {
                    try await records.delete(relation.blockURI, from: collection)
                    relation.blockURI = nil
                }
                relation.isBlocked = isOn
            }
            return relation
        }
    }
}

// MARK: Answers

private struct MastodonRelation: Decodable {
    let shared: Relation
    enum CodingKeys: String, CodingKey { case following, requested, muting, blocking, notifying, followedBy = "followed_by" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shared = Relation(isFollowing: try c.decode(Bool.self, forKey: .following), isRequested: c.optional(Bool.self, .requested) ?? false,
                          followsMe: c.optional(Bool.self, .followedBy) ?? false,
                          isMuted: c.optional(Bool.self, .muting) ?? false, isBlocked: c.optional(Bool.self, .blocking) ?? false,
                          // Pixelfed leaves it out, as it has no such notifications.
                          isNotifying: c.optional(Bool.self, .notifying) ?? false, whoMayBeNotified: c.optional(Bool.self, .notifying) == nil ? .unsupported : .followers)
    }
}

private struct ATProtoDetailedProfile: Decodable {
    let basic: ATProtoProfile
    let about: String
    let posts, followers, following: Int
    let follow: String?
    let followedBy, isMuted: Bool
    let block: String?
    let isNotifying: Bool
    let audience: Relation.Audience
    private struct Viewer: Decodable {
        struct Subscription: Decodable { let post, reply: Bool? }
        let following, followedBy, blocking: String?, muted: Bool?
        let activitySubscription: Subscription?
    }
    private struct Associated: Decodable {
        struct Rule: Decodable { let allowSubscriptions: String? }
        let activitySubscription: Rule?
    }
    enum CodingKeys: CodingKey { case description, postsCount, followersCount, followsCount, viewer, associated }
    init(from decoder: Decoder) throws {
        basic = try ATProtoProfile(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        about = c.optional(String.self, .description) ?? ""
        posts = c.optional(Int.self, .postsCount) ?? 0
        followers = c.optional(Int.self, .followersCount) ?? 0
        following = c.optional(Int.self, .followsCount) ?? 0
        let viewer = c.optional(Viewer.self, .viewer)
        follow = viewer?.following
        followedBy = viewer?.followedBy != nil
        isMuted = viewer?.muted ?? false
        block = viewer?.blocking
        isNotifying = viewer?.activitySubscription?.post == true || viewer?.activitySubscription?.reply == true
        audience = switch c.optional(Associated.self, .associated)?.activitySubscription?.allowSubscriptions {
        case "mutuals": .mutuals
        case "none": .nobody
        default: .followers
        }
    }
}

private struct ATProtoPeople: Decodable {
    let people: [ATProtoProfile]
    let cursor: String?
    private struct Like: Decodable { let actor: ATProtoProfile }
    enum CodingKeys: CodingKey { case cursor, likes, repostedBy, followers, follows }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cursor = c.optional(String.self, .cursor)
        people = c.list(Like.self, .likes).map(\.actor) + c.list(ATProtoProfile.self, .repostedBy)
            + c.list(ATProtoProfile.self, .followers) + c.list(ATProtoProfile.self, .follows)
    }
}
