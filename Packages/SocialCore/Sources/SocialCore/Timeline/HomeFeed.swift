import Foundation

/// Loads pages of the home timeline of one account.
struct HomeFeed: Sendable {
    let account: Account
    let session: AccountSession

    /// - Parameter cursor: from the page before; nil loads the newest page.
    func page(after cursor: String?) async throws -> TimelinePage {
        switch account.service.network {
        case .activityPub:
            var query = ["limit": "40"]
            query["max_id"] = cursor
            let answer = try await session.send(.get(account.server, "/api/v1/timelines/home", query))
            try answer.check(refused: .unsupportedServer)
            guard let page = try? MastodonMapping(host: account.server.host() ?? "").timeline(from: answer.body, nextCursor: Self.nextCursor(answer.headers["link"]))
            else { throw AccountError.unsupportedServer }
            return page
        case .atProto:
            var query = ["limit": "50"]
            query["cursor"] = cursor
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getTimeline", query))
            try answer.check(refused: .unsupportedServer)
            guard let page = try? ATProtoMapping().timeline(from: answer.body) else { throw AccountError.unsupportedServer }
            return page
        }
    }

    /// Pixelfed may leave out the address of the next page; then it continues below the last post.
    static func nextCursor(_ answer: HTTPAnswer, _ service: Service) -> String? {
        struct Numbered: Decodable {
            let id: String
            enum CodingKeys: CodingKey { case id }
            init(from decoder: Decoder) throws { id = try decoder.container(keyedBy: CodingKeys.self).identifier(.id) }
        }
        if let next = nextCursor(answer.headers["link"]) { return next }
        guard service == .pixelfed else { return nil }
        return (try? JSONDecoder().decode([Lossy<Numbered>].self, from: answer.body))?.last?.value?.id
    }

    /// `<https://…?max_id=42>; rel="next", <…>; rel="prev"` → "42". Only the number is used, never the address.
    static func nextCursor(_ header: String?, relation: String = "next", parameter: String = "max_id") -> String? {
        for part in (header ?? "").split(separator: ",") where part.replacing("\"", with: "").contains("rel=\(relation)") {
            guard let start = part.firstIndex(of: "<"), let end = part.firstIndex(of: ">"), start < end else { continue }
            let items = URLComponents(string: String(part[part.index(after: start)..<end]))?.queryItems
            if let value = items?.first(where: { $0.name == parameter })?.value { return value }
        }
        return nil
    }
}
