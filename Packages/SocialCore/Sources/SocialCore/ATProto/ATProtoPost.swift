import Foundation

/// Answers of the ATProto interface (Bluesky, Eurosky).
struct ATProtoFeed: Decodable {
    let items: [Lossy<ATProtoFeedItem>]
    let cursor: String?
    enum CodingKeys: String, CodingKey { case items = "feed", cursor }
}

struct ATProtoFeedItem: Decodable {
    let post: ATProtoPostView
    let reason: Reason?

    struct Reason: Decodable {
        let type: String
        let by: ATProtoProfile?
        let indexedAt: String?
        let uri: String?
        enum CodingKeys: String, CodingKey { case type = "$type", by, indexedAt, uri }
    }
}

struct ATProtoProfile: Decodable {
    let did, handle: String
    let displayName, avatar: String?
}

struct ATProtoLabel: Decodable {
    let val: String
    let neg: Bool?
}

struct ATProtoPostView: Decodable {
    let uri, cid: String
    let author: ATProtoProfile
    let record: ATProtoRecord
    let embed: ATProtoEmbed?
    let labels: [ATProtoLabel]
    let indexedAt: Date
    let replyCount, repostCount, likeCount: Int
    let viewer: Viewer?

    struct Viewer: Decodable {
        let like, repost: String?
        let replyDisabled, embeddingDisabled: Bool?
    }

    enum CodingKeys: String, CodingKey { case uri, cid, author, record, embed, labels, indexedAt, replyCount, repostCount, likeCount, viewer }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uri = try c.decode(String.self, forKey: .uri)
        cid = try c.decode(String.self, forKey: .cid)
        author = try c.decode(ATProtoProfile.self, forKey: .author)
        record = try c.decode(ATProtoRecord.self, forKey: .record)
        embed = try c.decodeIfPresent(ATProtoEmbed.self, forKey: .embed)
        labels = c.list(ATProtoLabel.self, .labels)
        indexedAt = try c.date(.indexedAt)
        replyCount = c.optional(Int.self, .replyCount) ?? 0
        repostCount = c.optional(Int.self, .repostCount) ?? 0
        likeCount = c.optional(Int.self, .likeCount) ?? 0
        viewer = c.optional(Viewer.self, .viewer)
    }
}

/// What the author wrote. Any app may write anything here, so only the text is required.
struct ATProtoRecord: Decodable {
    let text: String
    /// Set by the author's app, can be wrong or in the future.
    let createdAt: Date?
    let facets: [ATProtoFacet]
    let isReply: Bool
    /// Several only if the text mixes them.
    let language: String?

    enum CodingKeys: String, CodingKey { case text, createdAt, facets, reply, langs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        createdAt = try? c.date(.createdAt)
        facets = c.list(ATProtoFacet.self, .facets)
        let languages = c.list(String.self, .langs)
        language = languages.count == 1 ? languages[0].nonEmpty : nil
        isReply = c.contains(.reply) && (try? c.decodeNil(forKey: .reply)) == false
    }
}

/// Marks a part of the text as link, mention or tag. Positions count UTF-8 bytes.
struct ATProtoFacet: Decodable {
    struct Index: Decodable { let byteStart, byteEnd: Int }
    struct Feature: Decodable {
        let type: String
        let uri, did, tag: String?
        enum CodingKeys: String, CodingKey { case type = "$type", uri, did, tag }
    }
    let index: Index
    let features: [Feature]
}

indirect enum ATProtoEmbed: Decodable {
    case images([Image])
    case video(Video)
    case external(External)
    case record(QuotedRecord)
    case recordWithMedia(QuotedRecord, ATProtoEmbed)
    case unknown

    struct Ratio: Decodable {
        let width, height: Double
        var value: Double? { width > 0 && height > 0 ? width / height : nil }
    }
    struct Image: Decodable {
        let thumb, fullsize: String
        let alt: String?
        let aspectRatio: Ratio?
    }
    struct Video: Decodable {
        let playlist: String
        let thumbnail, alt: String?
        let aspectRatio: Ratio?
    }
    struct External: Decodable {
        let uri: String
        let title, description, thumb: String?
    }
    enum QuotedRecord: Decodable {
        case post(View)
        case unavailable
        /// Lists, feeds and other things that are not posts.
        case other

        struct View: Decodable {
            let uri: String
            let author: ATProtoProfile
            let value: ATProtoRecord
            let indexedAt: String?
            let labels: LossyList<ATProtoLabel>?
            let embeds: LossyList<ATProtoEmbed>?
        }
        enum CodingKeys: String, CodingKey { case type = "$type" }

        init(from decoder: Decoder) throws {
            let type = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .type)
            switch type {
            case "app.bsky.embed.record#viewRecord": self = (try? View(from: decoder)).map(Self.post) ?? .other
            case "app.bsky.embed.record#viewNotFound", "app.bsky.embed.record#viewBlocked", "app.bsky.embed.record#viewDetached": self = .unavailable
            default: self = .other
            }
        }
    }

    enum CodingKeys: String, CodingKey { case type = "$type", images, external, record, media }
    private struct Wrapper: Decodable { let record: QuotedRecord }

    init(from decoder: Decoder) throws {
        self = (try? Self.known(decoder)) ?? .unknown
    }

    private static func known(_ decoder: Decoder) throws -> Self {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "app.bsky.embed.images#view": return .images(try c.decode([Image].self, forKey: .images))
        case "app.bsky.embed.video#view": return .video(try Video(from: decoder))
        case "app.bsky.embed.external#view": return .external(try c.decode(External.self, forKey: .external))
        case "app.bsky.embed.record#view": return .record(try c.decode(QuotedRecord.self, forKey: .record))
        case "app.bsky.embed.recordWithMedia#view":
            return .recordWithMedia(try c.decode(Wrapper.self, forKey: .record).record, try c.decode(ATProtoEmbed.self, forKey: .media))
        default: return .unknown
        }
    }
}
