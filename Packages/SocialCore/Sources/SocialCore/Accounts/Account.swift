import Foundation

/// A signed-in account. Holds nothing secret.
public struct Account: Sendable, Hashable, Codable, Identifiable {
    /// Stays the same when signing in again.
    public let id: String
    public let service: Service
    /// Server that answers for this account.
    public var server: URL
    public var handle: String
    public var name: String
    public var avatarURL: URL?
    /// The server no longer accepts the stored credentials.
    public var needsLogin = false
    /// Rights granted at sign-in; missing for accounts from before they were recorded.
    var scopes: String?

    /// Signed in before following and posting were added, so those rights are missing (D-009).
    public var lacksRights: Bool { service.network == .activityPub && !wasGranted(service == .pixelfed ? ["write", "follow"] : ["write:follows", "write:media"]) }

    /// Mastodon accounts from before muting and blocking were added may do everything else (D-040).
    public var canRestrict: Bool { service.network == .atProto || wasGranted(service == .pixelfed ? ["follow"] : ["write:mutes", "write:blocks"]) }

    private func wasGranted(_ rights: Set<String>) -> Bool { rights.isSubset(of: (scopes ?? "").split(separator: " ").map(String.init)) }

    /// Without what is true for one device only.
    var withoutState: Account {
        var copy = self
        copy.needsLogin = false
        return copy
    }

    /// The public profile page.
    public var webURL: URL? {
        switch service.network {
        case .activityPub: handle.split(separator: "@").first.flatMap { safeWebURL("https://\(server.host() ?? "")/@\($0)") }
        case .atProto: safeWebURL("https://bsky.app/profile/\(id.dropFirst("atproto:".count))")
        }
    }

    public init(id: String, service: Service, server: URL, handle: String, name: String, avatarURL: URL? = nil) {
        self.id = id
        self.service = service
        self.server = server
        self.handle = handle
        self.name = name
        self.avatarURL = avatarURL
    }
}

/// Secrets of one account. Only ever stored in the keychain (A1).
public struct Credentials: Sendable, Equatable, Codable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var accessToken: String
    var refreshToken: String?
    /// Mastodon and Pixelfed: needed to renew and to sign out.
    var clientID: String?
    var clientSecret: String?
    /// Bluesky and Eurosky: lets the other devices open a session of their own (D-019).
    var appPassword: String?

    // Keeps secrets out of logs and test output.
    public var description: String { "Credentials(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

public enum AccountError: Error, Equatable, Sendable {
    /// Not a valid server name or handle.
    case invalidInput
    case notAnAppPassword
    case noConnection
    /// Something answered, but not a supported server.
    case unsupportedServer
    case accountNotFound
    /// Handle and identity do not confirm each other, so no password was sent.
    case identityNotConfirmed
    /// The service refused the sign-in.
    case rejected
    /// The reply does not belong to the sign-in that was started.
    case invalidReply
    /// Signed in with another account than the one to renew.
    case differentAccount
    case loginExpired
    case postDeleted
    /// Switched off by the server, or a feed that no longer exists.
    case timelineUnavailable
    /// The server shows its posts only to people signed in there.
    case postsNotPublic
    /// The server of another account cannot find the post.
    case postNotFoundThere
    /// Signed in before muting and blocking were added.
    case newRightsNeeded
    /// The service refused an action, for example because a right is missing.
    case notAllowed
    case rateLimited
    /// A picture could not be loaded for copying or saving.
    case pictureUnavailable
    case serverProblem(status: Int)
    case storage
}

public enum SignOutResult: Equatable, Sendable {
    case signedOut
    /// The service offers no way or did not answer; access has to be withdrawn on this page.
    case withdrawManually(URL?)
}

extension Account {
    /// Where there is little room: only the service, with the name if several accounts of it exist (A3).
    public func shortLabel(among all: [Account]) -> String {
        guard all.contains(where: { $0.id != id && $0.service == service }) else { return service.name }
        // Mastodon handles are "name@server", those at Bluesky "name.domain".
        let name = handle.prefix { $0 != (service.network == .activityPub ? "@" : ".") }
        return "\(service.name) · \(name)"
    }
}
