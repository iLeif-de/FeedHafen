import Foundation

/// Finds people to mention (A13).
enum PeopleSearch {
    static func find(_ text: String, _ account: Account, _ session: AccountSession) async throws -> [Author] {
        let query = String(text.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "@" }.prefix(30))
        guard !query.isEmpty else { return [] }
        switch account.service.network {
        case .activityPub:
            let answer = try await session.send(.get(account.server, "/api/v1/accounts/search", ["q": query, "limit": "8"]))
            try answer.check(refused: .notAllowed)
            guard let found = try? JSONDecoder().decode(LossyList<MastodonAccount>.self, from: answer.body) else { throw AccountError.unsupportedServer }
            return found.values.map(MastodonMapping(host: account.server.host() ?? "").author)
        case .atProto:
            struct Found: Decodable { let actors: LossyList<ATProtoProfile> }
            let answer = try await session.send(.get(account.server, "/xrpc/app.bsky.actor.searchActorsTypeahead", ["q": query, "limit": "8"]))
            try answer.check(refused: .notAllowed)
            guard let found = try? JSONDecoder().decode(Found.self, from: answer.body) else { throw AccountError.unsupportedServer }
            return found.actors.values.map(ATProtoMapping().author)
        }
    }
}
