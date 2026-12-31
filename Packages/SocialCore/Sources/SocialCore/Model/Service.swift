/// The two protocol families the app talks to (D-002).
public enum Network: String, Sendable, Codable {
    case activityPub
    case atProto
}

/// A service on which the user can have an account.
/// The raw values are stored on disk, so they must not change.
public enum Service: String, Sendable, Codable, CaseIterable, Identifiable {
    case mastodon
    case pixelfed
    case bluesky
    case eurosky

    public var id: String { rawValue }

    public var network: Network {
        switch self {
        case .mastodon, .pixelfed: .activityPub
        case .bluesky, .eurosky: .atProto
        }
    }

    /// Product name, not translated.
    public var name: String {
        switch self {
        case .mastodon: "Mastodon"
        case .pixelfed: "Pixelfed"
        case .bluesky: "Bluesky"
        case .eurosky: "Eurosky"
        }
    }
}
