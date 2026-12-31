import Foundation

/// Shares sign-ins between devices (D-019).
/// Mastodon and Pixelfed: the access itself, which works on several devices.
/// Bluesky and Eurosky: only the app password. A renewal token works once, so every device keeps a session of its own.
public struct SyncedCredentialStore: CredentialStore {
    let shared: any CredentialStore
    let local: any CredentialStore

    public init(shared: any CredentialStore, local: any CredentialStore) {
        self.shared = shared
        self.local = local
    }

    private func hasOwnSessions(_ id: Account.ID) -> Bool { id.hasPrefix("atproto:") }

    public func read(_ id: Account.ID) throws -> Credentials? {
        guard let common = try shared.read(id) else { return try local.read(id) }
        guard hasOwnSessions(id), var own = try local.read(id) else { return common }
        own.appPassword = common.appPassword
        return own
    }

    public func save(_ credentials: Credentials, for id: Account.ID) throws {
        guard hasOwnSessions(id) else { return try shared.save(credentials, for: id) }
        try saveRenewed(credentials, for: id)
        if let password = credentials.appPassword { try shared.save(Credentials(accessToken: "", appPassword: password), for: id) }
    }

    /// Leaves the shared app password alone: another device may have replaced it meanwhile.
    public func saveRenewed(_ credentials: Credentials, for id: Account.ID) throws {
        guard hasOwnSessions(id) else { return try shared.save(credentials, for: id) }
        var own = credentials
        own.appPassword = nil
        try local.save(own, for: id)
    }

    public func delete(_ id: Account.ID) throws {
        try shared.delete(id)
        try local.delete(id)
    }

    public func deleteLocal(_ id: Account.ID) throws { try local.delete(id) }

    public func share(_ id: Account.ID) throws -> Sharing {
        let common = try shared.read(id)
        if hasOwnSessions(id) { return common?.appPassword == nil ? .impossible : .shared(unused: nil) }
        guard let own = try local.read(id) else { return common == nil ? .impossible : .shared(unused: nil) }
        if common == nil { try shared.save(own, for: id) }
        try local.delete(id)
        return .shared(unused: common == nil || common == own ? nil : own)
    }
}
