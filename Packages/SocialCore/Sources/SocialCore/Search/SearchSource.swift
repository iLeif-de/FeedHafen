import Foundation

/// Asks one account's service (A25).
struct SearchSource: Sendable {
    static let count = 20

    let account: Account
    let session: AccountSession
    let transport: any HTTPTransport

    private var mapping: MastodonMapping { MastodonMapping(host: account.server.host() ?? "") }

    func posts(_ question: MixedPosts.Question, after cursor: String?) async throws -> TimelinePage {
        switch question {
        case .tag(let name): return try await BrowseSource(account: account, session: session).page(.tag(name), after: cursor)
        case .server: return try await BrowseSource(account: account, session: session).page(.server, after: cursor)
        case .foreignServer(let host): return try await PublicTimeline(host: host, transport: transport).page(after: cursor)
        case .link(let url):
            do {
                let post = try await PostFinder(account: account, session: session).find(url)
                return TimelinePage(entries: [TimelineEntry(id: post.id, post: post, date: post.createdAt)], nextCursor: nil, unreadable: 0)
            } catch AccountError.postNotFoundThere { return TimelinePage(entries: [], nextCursor: nil, unreadable: 0) }
        case .text(let text):
            switch account.service.network {
            case .activityPub:
                struct Found: Decodable { let statuses: [Lossy<MastodonStatus>] }
                let found = try await ask(Found.self, "/api/v2/search", ["q": text, "type": "statuses", "limit": "\(Self.count)", "offset": cursor])
                // The service counts pages by offset and does not say whether more follows.
                let next = found.statuses.count < Self.count ? nil : String((cursor.flatMap(Int.init) ?? 0) + found.statuses.count)
                return mapping.timeline(found.statuses, nextCursor: next)
            case .atProto:
                let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.searchPosts", ["q": text, "sort": "latest", "limit": "\(Self.count)", "cursor": cursor].compactMapValues(\.self)))
                try answer.check(refused: .notAllowed)
                guard let page = try? ATProtoMapping().search(from: answer.body) else { throw AccountError.unsupportedServer }
                return page
            }
        }
    }

    /// - Parameter text: words, a handle, or the address of a profile.
    func people(_ text: String) async throws -> [Author] {
        switch account.service.network {
        case .activityPub:
            struct Found: Decodable { let accounts: LossyList<MastodonAccount> }
            // The server looks up complete handles and addresses it does not know yet.
            return try await ask(Found.self, "/api/v2/search", ["q": text, "type": "accounts", "resolve": "true", "limit": "\(Self.count)"]).accounts.values.map(mapping.author)
        case .atProto:
            struct Found: Decodable { let actors: LossyList<ATProtoProfile> }
            var name = String(text.drop { $0 == "@" })
            if let url = URL(string: text), url.scheme != nil {
                let parts = url.path().split(separator: "/")
                guard parts.count == 2, parts[0] == "profile" else { return [] }
                name = String(parts[1])
            }
            return try await ask(Found.self, "/xrpc/app.bsky.actor.searchActors", ["q": name, "limit": "\(Self.count)"]).actors.values.map(ATProtoMapping().author)
        }
    }

    /// Names without "#". Bluesky and Eurosky have no list of hashtags.
    func tags(_ text: String) async throws -> [String] {
        guard account.service.network == .activityPub else { return [] }
        struct Tag: Decodable { let name: String }
        struct Found: Decodable { let hashtags: LossyList<Tag> }
        return try await ask(Found.self, "/api/v2/search", ["q": text, "type": "hashtags", "limit": "\(Self.count)"]).hashtags.values.map { String($0.name.drop { $0 == "#" }) }
    }

    private func ask<Found: Decodable>(_ type: Found.Type, _ path: String, _ query: [String: String?]) async throws -> Found {
        let answer = try await session.send(.get(account.server, path, query.compactMapValues(\.self)))
        try answer.check(refused: .notAllowed)
        guard let found = try? JSONDecoder().decode(type, from: answer.body) else { throw AccountError.unsupportedServer }
        return found
    }
}
