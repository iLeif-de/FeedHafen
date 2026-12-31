import Foundation

/// The server a post was written on. It knows everyone who shared or liked it; other servers only those they heard of (A9).
/// Asked in public, without credentials.
struct OriginServer: Sendable {
    let server: URL
    let number: String
    /// Completes the handles of the server's own users; may differ from its address.
    let handleHost: String
    let transport: any HTTPTransport

    /// - Returns: nil if there is nothing more to learn: own server, not public, or no recognizable address.
    init?(of post: Post, askedBy account: Account, transport: any HTTPTransport) {
        if case .atProto = post.reference { return nil }
        guard post.canRepost else { return nil }
        // The addresses come from strangers: only plain https host names and a number are used.
        let addresses = [safeWebURL(post.id), post.webURL].compactMap(\.self)
        for url in addresses {
            guard url.scheme == "https", url.port == nil, let host = url.host()?.lowercased(), isHostName(host), host != account.server.host()?.lowercased(),
                  url.lastPathComponent.wholeMatch(of: #/[0-9]+/#) != nil, let server = URL(string: "https://\(host)") else { continue }
            self.server = server
            number = url.lastPathComponent
            handleHost = post.author.handle.split(separator: "@").last.map(String.init) ?? host
            self.transport = transport
            return
        }
        return nil
    }

    /// Posts above and below.
    func context() async throws -> Data { try await get("context", [:]).body }

    private func get(_ part: String, _ query: [String: String]) async throws -> HTTPAnswer {
        var request = try URLRequest.get(server, "/api/v1/statuses/\(number)/\(part)", query)
        // Only an addition; nobody should wait long for it.
        request.timeoutInterval = 10
        let answer = try await transport.send(request)
        try answer.check(refused: .notAllowed)
        return answer
    }

    func people(_ reaction: Reaction, after cursor: String?) async throws -> PeoplePage {
        var query = ["limit": "80"]
        query["max_id"] = cursor
        let answer = try await get(reaction == .like ? "favourited_by" : "reblogged_by", query)
        guard let list = try? JSONDecoder().decode([Lossy<MastodonAccount>].self, from: answer.body) else { throw AccountError.unsupportedServer }
        return PeoplePage(people: list.compactMap(\.value).map(MastodonMapping(host: handleHost).author), nextCursor: HomeFeed.nextCursor(answer.headers["link"]))
    }
}
