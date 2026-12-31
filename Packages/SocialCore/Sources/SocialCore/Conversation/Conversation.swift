import Foundation

/// A post with everything above and below it, in reading order (A4).
public struct Conversation: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public enum Content: Sendable, Equatable {
            case post(Post)
            /// Deleted, blocked or not visible for this account.
            case missing
        }
        public let id: String
        public var content: Content
        /// 0 for the opened post and those above it, 1 for direct replies, and so on.
        public var depth: Int
    }

    public let focusID: Post.ID
    public var rows: [Row]

    static func row(_ post: Post, _ depth: Int) -> Row { Row(id: post.id, content: .post(post), depth: depth) }
}

/// Loads the conversation of a post through the account that received it.
struct ConversationSource: Sendable {
    let account: Account
    let session: AccountSession

    let transport: any HTTPTransport

    struct Loaded: Sendable {
        let conversation: Conversation
        /// What `complete` needs to add replies from the origin server.
        fileprivate var own: (focus: Post, id: String, data: Data)?
    }

    /// - Throws: `AccountError.postDeleted` if the post itself is gone.
    /// - Parameter isPartial: known only from a quote, so the post itself is needed too.
    func load(_ original: Post, isPartial: Bool = false) async throws -> Loaded {
        let post = switch original.reference {
        case .remote: try await PostFinder(account: account, session: session).find(original)
        case .mastodon(let id) where isPartial: try await status(id)
        case .mastodon, .atProto: original // ATProto answers with the post in the conversation
        }
        switch post.reference {
        case .remote: throw AccountError.postNotFoundThere
        case .mastodon(let id):
            let answer = try await session.send(.get(account.server, "/api/v1/statuses/\(try Self.number(id))/context"))
            if answer.status == 404 || answer.status == 410 { throw AccountError.postDeleted }
            try answer.check(refused: .unsupportedServer)
            return Loaded(conversation: try mapping.conversation(around: post, id: id, from: answer.body), own: (post, id, answer.body))
        case .atProto(let uri, _):
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getPostThread", ["uri": uri, "depth": "6", "parentHeight": "80"]))
            if answer.status == 400, answer.errorCode == "NotFound" { throw AccountError.postDeleted }
            try answer.check(refused: .unsupportedServer)
            return Loaded(conversation: try ATProtoMapping().conversation(around: post, from: answer.body))
        }
    }

    private func status(_ id: String) async throws -> Post {
        let answer = try await session.send(.get(account.server, "/api/v1/statuses/\(try Self.number(id))"))
        if answer.status == 404 || answer.status == 410 { throw AccountError.postDeleted }
        try answer.check(refused: .unsupportedServer)
        guard let status = try? JSONDecoder().decode(MastodonStatus.self, from: answer.body) else { throw AccountError.unsupportedServer }
        return mapping.post(status)
    }

    private var mapping: MastodonMapping { MastodonMapping(host: account.server.host() ?? "") }

    /// Adds what only the origin server knows (D-010). nil if it does not answer or is not needed.
    func complete(_ loaded: Loaded) async -> Conversation? {
        guard let own = loaded.own, let origin = OriginServer(of: own.focus, askedBy: account, transport: transport),
              let data = try? await origin.context() else { return nil }
        return try? mapping.conversation(around: own.focus, id: own.id, from: own.data, origin: (MastodonMapping(host: origin.handleHost), origin.number, data))
    }

    /// The number comes from a server and becomes part of an address.
    static func number(_ id: String) throws -> String {
        guard id.wholeMatch(of: #/[A-Za-z0-9_-]+/#) != nil else { throw AccountError.unsupportedServer }
        return id
    }
}

// MARK: Mastodon and Pixelfed

private struct MastodonContext: Decodable {
    let ancestors, descendants: [Lossy<MastodonStatus>]
    var above: [MastodonStatus] { ancestors.compactMap(\.value) }
    var below: [MastodonStatus] { descendants.compactMap(\.value) }
}

extension MastodonMapping {
    /// The server sends two flat lists; the order comes from the reply numbers.
    /// - Parameter origin: the same from the server where the post was written. Numbers differ there, addresses do not.
    func conversation(around focus: Post, id: String, from data: Data, origin: (mapping: MastodonMapping, id: String, data: Data)? = nil) throws -> Conversation {
        guard let own = try? JSONDecoder().decode(MastodonContext.self, from: data) else { throw AccountError.unsupportedServer }
        var known: [Post.ID: Post] = [focus.id: focus]
        for status in own.above + own.below { let post = post(status); known[post.id] = post }

        let ownPost: (MastodonStatus) -> Post? = { post($0) }
        var above = Self.above(own, focus, id, ownPost)
        var replies = Self.replies(own, focus, id, ownPost)

        if let origin, let foreign = try? JSONDecoder().decode(MastodonContext.self, from: origin.data) {
            // The own version is preferred: its number is valid and it knows the account's reactions.
            let anyPost: (MastodonStatus) -> Post? = { status in
                var post = origin.mapping.post(status)
                if let own = known[post.id] { return own }
                guard safeWebURL(post.id)?.scheme == "https", post.canRepost else { return nil }
                post.reference = .remote
                post.viewer = ViewerState()
                return post
            }
            let otherAbove = Self.above(foreign, focus, origin.id, anyPost)
            func gaps(_ rows: [Conversation.Row]) -> Int { rows.count { $0.content == .missing } }
            if (gaps(otherAbove), -otherAbove.count) < (gaps(above), -above.count) { above = otherAbove }

            var places = Dictionary(uniqueKeysWithValues: replies.indices.map { (replies[$0].post.id, $0) })
            for reply in Self.replies(foreign, focus, origin.id, anyPost) {
                if let place = places[reply.post.id] {
                    if replies[place].parent == nil { replies[place].parent = reply.parent }
                } else {
                    places[reply.post.id] = replies.count
                    replies.append(reply)
                }
            }
            replies.sort { ($0.post.createdAt, $0.post.id) < ($1.post.createdAt, $1.post.id) }
        }

        var rows = above + [Conversation.row(focus, 0)]
        let children = Dictionary(grouping: replies) { $0.parent ?? "" }
        var placed: Set<Post.ID> = [focus.id]
        func add(_ parent: Post.ID, _ depth: Int) {
            for reply in children[parent] ?? [] where placed.insert(reply.post.id).inserted {
                rows.append(Conversation.row(reply.post, depth))
                add(reply.post.id, depth + 1)
            }
        }
        add(focus.id, 1)
        // Replies to a post that is gone still belong here.
        for reply in replies where reply.parent == nil && placed.insert(reply.post.id).inserted {
            rows.append(Self.missing(before: reply.post.id, 1))
            rows.append(Conversation.row(reply.post, 2))
            add(reply.post.id, 3)
        }
        return Conversation(focusID: focus.id, rows: rows)
    }

    private static func missing(before id: Post.ID, _ depth: Int) -> Conversation.Row { .init(id: "missing-before-\(id)", content: .missing, depth: depth) }

    /// Going up, every post must answer the one before it; otherwise something is missing.
    private static func above(_ context: MastodonContext, _ focus: Post, _ id: String, _ convert: (MastodonStatus) -> Post?) -> [Conversation.Row] {
        var rows: [Conversation.Row] = [], previous: String?, endsWell = false
        for status in context.above {
            endsWell = false
            guard let post = convert(status) else { continue }
            if status.inReplyToID != previous { rows.append(missing(before: post.id, 0)) }
            rows.append(Conversation.row(post, 0))
            previous = status.id
            endsWell = true
        }
        if context.ancestors.last.map({ $0.value == nil }) == true { endsWell = false }
        if focus.isReply && !endsWell { rows.append(missing(before: focus.id, 0)) }
        return rows
    }

    /// Every reply with the address of the post it answers; nil if that one is not there.
    private static func replies(_ context: MastodonContext, _ focus: Post, _ id: String, _ convert: (MastodonStatus) -> Post?) -> [(post: Post, parent: Post.ID?)] {
        var seen: Set<Post.ID> = [focus.id]
        let list = context.below.compactMap { status in convert(status).map { (status: status, post: $0) } }.filter { seen.insert($0.post.id).inserted }
        var addresses = Dictionary(list.map { ($0.status.id, $0.post.id) }) { first, _ in first }
        addresses[id] = focus.id
        return list.map { ($0.post, $0.status.inReplyToID.flatMap { addresses[$0] }) }
    }
}

// MARK: Bluesky and Eurosky

/// A post with its neighbors, or a placeholder for one that cannot be shown.
private indirect enum ATProtoThread: Decodable {
    case post(ATProtoPostView, parent: ATProtoThread?, replies: [ATProtoThread])
    case missing(uri: String)

    enum CodingKeys: String, CodingKey { case type = "$type", post, parent, replies, uri }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let post = c.optional(ATProtoPostView.self, .post) {
            self = .post(post, parent: c.optional(ATProtoThread.self, .parent), replies: c.list(ATProtoThread.self, .replies))
        } else {
            self = .missing(uri: c.optional(String.self, .uri) ?? UUID().uuidString)
        }
    }
}

extension ATProtoMapping {
    func conversation(around focus: Post, from data: Data) throws -> Conversation {
        struct Answer: Decodable { let thread: ATProtoThread }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw AccountError.unsupportedServer }
        guard case .post(let view, let parent, let replies) = answer.thread else { throw AccountError.postDeleted }

        var above: [Conversation.Row] = [], next = parent, topIsReply = view.record.isReply
        while let current = next {
            switch current {
            case .post(let view, let parent, _):
                above.append(Conversation.row(post(view), 0))
                topIsReply = view.record.isReply
                next = parent
            case .missing(let uri):
                above.append(.init(id: uri, content: .missing, depth: 0))
                topIsReply = false
                next = nil
            }
        }
        if topIsReply { above.append(.init(id: "missing-above", content: .missing, depth: 0)) }

        // Fresher than the stream, for example the counters.
        let fresh = post(view)
        var rows = above.reversed() + [Conversation.row(fresh, 0)]
        func add(_ list: [ATProtoThread], _ depth: Int) {
            for item in list {
                switch item {
                case .post(let view, _, let replies):
                    rows.append(Conversation.row(post(view), depth))
                    add(replies, depth + 1)
                case .missing(let uri): rows.append(.init(id: uri, content: .missing, depth: depth))
                }
            }
        }
        add(replies, 1)
        return Conversation(focusID: fresh.id, rows: rows)
    }
}
