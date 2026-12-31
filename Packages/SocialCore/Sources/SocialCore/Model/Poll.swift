import Foundation

/// A poll as the receiving account sees it (A3, A5).
public struct Poll: Sendable, Hashable, Codable {
    public struct Option: Sendable, Hashable, Codable {
        public var title: String
        /// Nil while the author keeps the result secret.
        public var votes: Int?
    }
    /// Valid only on the server of the receiving account.
    let id: String
    public var options: [Option]
    public var allowsSeveral: Bool
    public var endsAt: Date?
    var hasEnded: Bool
    public var hasVoted: Bool
    public var ownVotes: Set<Int>
    var votes: Int
    /// People; differs from the votes if several answers are allowed.
    var voters: Int?

    public var isOver: Bool { hasEnded || endsAt.map { $0 <= .now } == true }
    public var participants: Int { voters ?? votes }

    /// Share of the people who chose this answer, from 0 to 1.
    public func share(_ index: Int) -> Double? {
        guard options.indices.contains(index), let count = options[index].votes else { return nil }
        let all = allowsSeveral ? voters ?? votes : votes
        return all > 0 ? min(1, Double(count) / Double(all)) : 0
    }
}

struct MastodonPoll: Decodable {
    let poll: Poll

    private struct Option: Decodable { let title: String, votes_count: Int? }
    enum CodingKeys: String, CodingKey { case id, expired, multiple, options, voted
        case expiresAt = "expires_at", votes = "votes_count", voters = "voters_count", ownVotes = "own_votes" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        poll = Poll(
            id: try c.identifier(.id),
            options: try c.decode([Option].self, forKey: .options).map { .init(title: $0.title, votes: $0.votes_count) },
            allowsSeveral: c.optional(Bool.self, .multiple) ?? false,
            endsAt: try? c.date(.expiresAt),
            hasEnded: c.optional(Bool.self, .expired) ?? false,
            hasVoted: c.optional(Bool.self, .voted) ?? false,
            ownVotes: Set(c.optional([Int].self, .ownVotes) ?? []),
            votes: c.optional(Int.self, .votes) ?? 0,
            voters: c.optional(Int.self, .voters)
        )
    }
}
