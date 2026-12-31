import Foundation

/// What people write on a server without an own account, read without signing in (A31, D-046).
struct PublicTimeline: Sendable {
    let server: URL
    let transport: any HTTPTransport

    init(host: String, transport: any HTTPTransport) throws {
        (server, self.transport) = (try MastodonLogin.server(from: host), transport)
    }

    /// - Returns: posts that an own account has to find by their address before it can react.
    func page(after cursor: String?) async throws -> TimelinePage { try await ask(after: cursor).page }

    /// Whether the server shows its posts to everybody.
    /// - Returns: its host; example.org may only point to social.example.org.
    func check() async throws -> String {
        let (_, answer) = try await ask(after: nil)
        guard let host = answer.url?.host() ?? server.host() else { throw AccountError.unsupportedServer }
        return host
    }

    private func ask(after cursor: String?) async throws -> (page: TimelinePage, answer: HTTPAnswer) {
        let answer = try await transport.send(.get(server, "/api/v1/timelines/public", ["local": "true", "limit": "40", "max_id": cursor].compactMapValues(\.self)))
        // Mastodon answers 422 if only members may look, Pixelfed 401. Anything else has no such timeline.
        try answer.check(refused: [401, 403, 422].contains(answer.status) ? .postsNotPublic : .unsupportedServer)
        guard var page = try? MastodonMapping(host: server.host() ?? "").timeline(from: answer.body, nextCursor: HomeFeed.nextCursor(answer, .mastodon)) else { throw AccountError.unsupportedServer }
        page.entries = page.entries.map { entry in
            var post = entry.post
            post.reference = .remote
            post.viewer = ViewerState()
            // Its number is valid there only.
            if case .post(var quoted)? = post.quote {
                quoted.number = nil
                post.quote = .post(quoted)
            }
            return TimelineEntry(id: entry.id, post: post, repostedBy: entry.repostedBy, date: entry.date)
        }
        return (page, answer)
    }
}
