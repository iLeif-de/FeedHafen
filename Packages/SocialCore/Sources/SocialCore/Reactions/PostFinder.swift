import Foundation

/// Finds a post through an account it did not arrive through.
struct PostFinder: Sendable {
    let account: Account
    let session: AccountSession

    /// The post behind a link from a browser or another app.
    func find(_ link: URL) async throws -> Post {
        switch account.service.network {
        case .activityPub:
            guard link.scheme == "https" else { throw AccountError.postNotFoundThere }
            let answer = try await session.send(.get(account.server, "/api/v2/search", ["q": link.absoluteString, "resolve": "true", "type": "statuses", "limit": "5"]))
            try answer.check(refused: .postNotFoundThere)
            struct Found: Decodable { let statuses: [Lossy<MastodonStatus>] }
            guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
            let posts = found.statuses.compactMap(\.value).map(MastodonMapping(host: account.server.host() ?? "").post)
            // A link to a copy on another server leads to the original, whose address differs. More than one is a text search.
            guard let post = posts.first(where: { $0.id == link.absoluteString || $0.webURL == link }) ?? (posts.count == 1 ? posts.first : nil) else { throw AccountError.postNotFoundThere }
            return post
        case .atProto:
            let parts = link.path().split(separator: "/").map(String.init)
            guard parts.count == 4, parts[0] == "profile", parts[2] == "post" else { throw AccountError.postNotFoundThere }
            var person = parts[1]
            if !person.hasPrefix("did:") {
                struct Identity: Decodable { let did: String }
                let answer = try await session.send(.get(account.server, "/xrpc/com.atproto.identity.resolveHandle", ["handle": person]))
                try answer.check(refused: .postNotFoundThere)
                guard let identity = try? JSONDecoder().decode(Identity.self, from: answer.body) else { throw AccountError.unsupportedServer }
                person = identity.did
            }
            let uri = "at://\(person)/app.bsky.feed.post/\(parts[3])"
            return try await find(Post(id: uri, reference: .atProto(uri: uri, cid: ""), author: Author(id: person, name: "", handle: ""), createdAt: .distantPast, text: "", visibility: .everyone))
        }
    }

    func find(_ post: Post) async throws -> Post {
        switch post.reference {
        case .mastodon, .remote:
            // The number is valid on one server only, the address everywhere.
            guard safeWebURL(post.id)?.scheme == "https" else { throw AccountError.postNotFoundThere }
            let answer = try await session.send(.get(account.server, "/api/v2/search", ["q": post.id, "resolve": "true", "type": "statuses", "limit": "5"]))
            try answer.check(refused: .postNotFoundThere)
            struct Found: Decodable { let statuses: [Lossy<MastodonStatus>] }
            guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
            let mapping = MastodonMapping(host: account.server.host() ?? "")
            // Only the very same post, never a similar one.
            guard let same = found.statuses.compactMap(\.value).map(mapping.post).first(where: { $0.id == post.id }) else { throw AccountError.postNotFoundThere }
            return same
        case .atProto(let uri, _):
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getPosts", ["uris": uri]))
            try answer.check(refused: .postNotFoundThere)
            struct Found: Decodable { let posts: [Lossy<ATProtoPostView>] }
            guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
            guard let same = found.posts.compactMap(\.value).map(ATProtoMapping().post).first(where: { $0.id == post.id }) else { throw AccountError.postNotFoundThere }
            return same
        }
    }
}
