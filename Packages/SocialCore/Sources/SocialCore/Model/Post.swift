import Foundation

/// A post in the form shared by all services (A3, D-002).
public struct Post: Sendable, Hashable, Codable, Identifiable {
    /// Address that is the same on every server, so equal posts can be recognized across accounts (A2).
    public let id: String
    /// How the receiving account's server refers to the post.
    public var reference: PostReference
    public var author: Author
    public var createdAt: Date
    public var text: AttributedString
    /// Author's warning; text and media stay collapsed.
    public var contentWarning: String?
    /// Media stay collapsed, even without a warning text.
    public var isSensitive = false
    /// Bluesky and Eurosky: why they stay collapsed, such as "nudity". Nil also for posts stored earlier.
    var warningLabels: [String]?
    public var media: [Media] = []
    public var card: LinkCard?
    public var quote: Quote?
    public var counts = Counts()
    public var viewer = ViewerState()
    public var visibility: Visibility
    public var isReply = false
    /// Original on the web.
    public var webURL: URL?
    /// Content the app cannot show; the view points to the original.
    public var unsupported: Set<UnsupportedContent> = []
    /// ActivityPub: people the post addresses. Optional, so posts stored earlier stay readable.
    var mentionedHandles: [String]?
    public var poll: Poll?
    /// Stated by the author's app, often wrong. Nil also for posts stored earlier.
    var language: String?

    /// Only the people mentioned see it; Mastodon calls that a private mention.
    public var isPrivate: Bool { visibility == .mentioned }

    /// ATProto allows quoting unless the author forbids it; Mastodon says so for every post, Pixelfed never does.
    public var canQuote: Bool {
        switch reference {
        case .atProto: viewer.canQuote != false
        case .mastodon: viewer.canQuote == true && visibility <= .followers
        case .remote: false
        }
    }

    /// The form in which it appears inside another post.
    public var quoted: QuotedPost {
        QuotedPost(id: id, author: author, createdAt: createdAt, text: text, contentWarning: contentWarning, isSensitive: isSensitive, warningLabels: warningLabels, media: media, card: card, webURL: webURL, language: language)
    }
}

public enum PostReference: Sendable, Hashable, Codable {
    /// The number is valid only on the server that issued it.
    case mastodon(id: String)
    /// Replying and liking need both address and content hash.
    case atProto(uri: String, cid: String)
    /// Seen on another ActivityPub server only. The account's own server has to find it by its address first.
    case remote
}

public struct Author: Sendable, Hashable, Codable, Identifiable {
    public let id: String
    public var name: String
    /// Full handle without a leading @.
    public var handle: String
    public var avatarURL: URL?
    public var webURL: URL?
}

public struct Media: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable { case image, video, animation, audio, unknown }
    public var kind: Kind
    public var url: URL?
    public var previewURL: URL?
    public var altText: String?
    /// Width divided by height.
    public var aspectRatio: Double?
}

public struct LinkCard: Sendable, Hashable, Codable {
    public var url: URL
    public var title: String
    public var summary: String
    public var imageURL: URL?
}

public enum Quote: Sendable, Hashable, Codable {
    case post(QuotedPost)
    /// Deleted, blocked or not approved.
    case unavailable
    /// The quoted author still has to agree.
    case pending
}

public struct QuotedPost: Sendable, Hashable, Codable, Identifiable {
    public let id: String
    public var author: Author
    public var createdAt: Date
    public var text: AttributedString
    public var contentWarning: String?
    public var isSensitive = false
    var warningLabels: [String]?
    public var media: [Media] = []
    /// Optional like the number below, so posts stored earlier stay readable.
    public var card: LinkCard?
    public var webURL: URL?
    /// Mastodon and Pixelfed: valid only on the server of the receiving account.
    var number: String?
    var language: String?

    /// Enough to ask for the whole post. Counters and reactions are unknown, so it must not be shown as it is.
    var partial: Post {
        let reference: PostReference = id.hasPrefix("at://") ? .atProto(uri: id, cid: "") : number.map { .mastodon(id: $0) } ?? .remote
        return Post(id: id, reference: reference, author: author, createdAt: createdAt, text: text, visibility: .everyone)
    }
}

public struct Counts: Sendable, Hashable, Codable {
    public var replies = 0
    public var reposts = 0
    public var likes = 0
    public init(replies: Int = 0, reposts: Int = 0, likes: Int = 0) {
        self.replies = replies
        self.reposts = reposts
        self.likes = likes
    }
}

/// What the receiving account has already done with the post.
public struct ViewerState: Sendable, Hashable, Codable {
    public var isLiked = false
    public var isReposted = false
    /// ATProto needs these addresses to take the reaction back.
    public var likeURI: String?
    public var repostURI: String?
    public var canReply = true
    /// Nil: the service did not say.
    var canQuote: Bool?
}

/// Ordered from most to least public.
public enum Visibility: Int, Sendable, Codable, Comparable {
    case everyone, unlisted, followers, mentioned
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum UnsupportedContent: String, Sendable, Codable { case poll, embed, media }

/// One line of a home timeline: a post, or somebody sharing it.
public struct TimelineEntry: Sendable, Hashable, Codable, Identifiable {
    /// Same on every server, different for a post and each time it is shared.
    public let id: String
    public var post: Post
    public var repostedBy: Author?
    /// When it arrived in the timeline; for shares the time of sharing (A2).
    public var date: Date

    /// Written or shared by this person.
    func isBy(_ person: Author.ID) -> Bool { post.author.id == person || repostedBy?.id == person }
}

/// One loaded page, in the order the server delivered it.
public struct TimelinePage: Sendable {
    public var entries: [TimelineEntry]
    /// Where the next older page starts; nil at the end.
    public var nextCursor: String?
    /// Entries that could not be read. They must not cost the rest of the page.
    public var unreadable: Int
}
