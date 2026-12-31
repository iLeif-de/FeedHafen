import Foundation

/// Writes and deletes records in the account's own repository: likes, shares, follows.
struct ATProtoRecords: Sendable {
    let account: Account
    let session: AccountSession

    private var did: String { String(account.id.dropFirst("atproto:".count)) }

    struct PostSubject: Encodable { let uri, cid: String }

    /// - Returns: address of the new record, needed to delete it.
    func create(_ collection: String, subject: some Encodable) async throws -> String {
        let time = Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        let body = Body(repo: did, collection: collection, record: .init(type: collection, subject: subject, createdAt: time))
        let answer = try await session.send(.post(account.server, "/xrpc/com.atproto.repo.createRecord", body))
        try answer.check(refused: .notAllowed)
        guard let created = try? JSONDecoder().decode(Created.self, from: answer.body) else { throw AccountError.unsupportedServer }
        return created.uri
    }

    /// Refuses addresses that are not an own record of this kind.
    func delete(_ uri: String?, from collection: String) async throws {
        // at://did/collection/key
        let parts = (uri ?? "").split(separator: "/").map(String.init)
        guard parts.count == 4, parts[1] == did, parts[2] == collection else { throw AccountError.notAllowed }
        let answer = try await session.send(.post(account.server, "/xrpc/com.atproto.repo.deleteRecord", ["repo": did, "collection": collection, "rkey": parts[3]]))
        try answer.check(refused: .notAllowed)
    }

    private struct Created: Decodable { let uri: String }

    private struct Body<Subject: Encodable>: Encodable {
        struct Record: Encodable {
            let type: String, subject: Subject, createdAt: String
            enum CodingKeys: String, CodingKey { case type = "$type", subject, createdAt }
        }
        let repo, collection: String, record: Record
    }
}
