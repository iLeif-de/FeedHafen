import Foundation

/// Turns ATProto answers into the shared model.
struct ATProtoMapping: Sendable {
    func timeline(from data: Data) throws -> TimelinePage {
        let feed = try JSONDecoder().decode(ATProtoFeed.self, from: data)
        let entries = feed.items.compactMap { $0.value.map(entry) }
        return TimelinePage(entries: entries, nextCursor: feed.cursor?.nonEmpty, unreadable: feed.items.count - entries.count)
    }

    /// Results of a search: posts without the reason why they are shown.
    func search(from data: Data) throws -> TimelinePage {
        struct Found: Decodable { let posts: [Lossy<ATProtoPostView>]; let cursor: String? }
        let found = try JSONDecoder().decode(Found.self, from: data)
        let entries = found.posts.compactMap(\.value).map { view in
            let post = post(view)
            return TimelineEntry(id: post.id, post: post, date: min(post.createdAt, view.indexedAt))
        }
        return TimelinePage(entries: entries, nextCursor: found.cursor?.nonEmpty, unreadable: found.posts.count - entries.count)
    }

    func entry(_ item: ATProtoFeedItem) -> TimelineEntry {
        let post = post(item.post)
        if let reason = item.reason, reason.type == "app.bsky.feed.defs#reasonRepost", let by = reason.by {
            let date = reason.indexedAt.flatMap(parseTimestamp) ?? item.post.indexedAt
            // The address of the repost itself is newer and may be missing.
            return TimelineEntry(id: reason.uri ?? "\(post.id)#repost-\(by.did)", post: post, repostedBy: author(by), date: date)
        }
        // A creation time in the future must not pin a post to the top.
        return TimelineEntry(id: post.id, post: post, date: min(post.createdAt, item.post.indexedAt))
    }

    func post(_ view: ATProtoPostView) -> Post {
        var post = Post(
            id: view.uri,
            reference: .atProto(uri: view.uri, cid: view.cid),
            author: author(view.author),
            createdAt: view.record.createdAt ?? view.indexedAt,
            text: Self.text(view.record),
            visibility: .everyone
        )
        post.warningLabels = Self.warnings(view.labels)
        post.isSensitive = post.warningLabels != nil
        post.counts = Counts(replies: view.replyCount, reposts: view.repostCount, likes: view.likeCount)
        post.viewer = ViewerState(isLiked: view.viewer?.like != nil, isReposted: view.viewer?.repost != nil,
                                  likeURI: view.viewer?.like, repostURI: view.viewer?.repost,
                                  canReply: view.viewer?.replyDisabled != true, canQuote: view.viewer?.embeddingDisabled == true ? false : nil)
        post.isReply = view.record.isReply
        post.language = view.record.language
        post.webURL = Self.webURL(uri: view.uri)
        if let embed = view.embed { add(embed, to: &post) }
        return post
    }

    private func add(_ embed: ATProtoEmbed, to post: inout Post) {
        post.media += Self.media(embed)
        switch embed {
        case .images, .video: break
        case .external(let link):
            if let card = Self.card(link) { post.card = card } else { post.unsupported.insert(.embed) }
        case .record(let record): add(record, to: &post)
        case .recordWithMedia(let record, let media):
            add(record, to: &post)
            switch media {
            case .images, .video: break // already added above
            default: add(media, to: &post)
            }
        case .unknown: post.unsupported.insert(.embed)
        }
    }

    private func add(_ record: ATProtoEmbed.QuotedRecord, to post: inout Post) {
        switch record {
        case .unavailable: post.quote = .unavailable
        case .other: post.unsupported.insert(.embed)
        case .post(let view):
            post.quote = .post(QuotedPost(
                id: view.uri, author: author(view.author),
                createdAt: view.value.createdAt ?? view.indexedAt.flatMap(parseTimestamp) ?? post.createdAt,
                text: Self.text(view.value), isSensitive: Self.warnings(view.labels?.values ?? []) != nil, warningLabels: Self.warnings(view.labels?.values ?? []),
                media: (view.embeds?.values ?? []).flatMap(Self.media), card: (view.embeds?.values ?? []).lazy.compactMap(Self.card).first, webURL: Self.webURL(uri: view.uri), language: view.value.language
            ))
        }
    }

    private static func card(_ link: ATProtoEmbed.External) -> LinkCard? {
        safeWebURL(link.uri).map { LinkCard(url: $0, title: link.title ?? "", summary: link.description ?? "", imageURL: link.thumb.flatMap(safeWebURL)) }
    }

    private static func card(_ embed: ATProtoEmbed) -> LinkCard? {
        switch embed {
        case .external(let link): card(link)
        case .recordWithMedia(_, let inner): card(inner)
        case .images, .video, .record, .unknown: nil
        }
    }

    private static func media(_ embed: ATProtoEmbed) -> [Media] {
        switch embed {
        case .images(let images):
            images.map { Media(kind: .image, url: safeWebURL($0.fullsize), previewURL: safeWebURL($0.thumb), altText: $0.alt?.nonEmpty, aspectRatio: $0.aspectRatio?.value) }
        case .video(let video):
            [Media(kind: .video, url: safeWebURL(video.playlist), previewURL: video.thumbnail.flatMap(safeWebURL), altText: video.alt?.nonEmpty, aspectRatio: video.aspectRatio?.value)]
        case .recordWithMedia(_, let inner): media(inner)
        case .external, .record, .unknown: []
        }
    }

    func author(_ profile: ATProtoProfile) -> Author {
        Author(id: profile.did, name: profile.displayName?.nonEmpty ?? profile.handle, handle: profile.handle,
               avatarURL: profile.avatar.flatMap(safeWebURL), webURL: safeWebURL("https://bsky.app/profile/\(profile.did)"))
    }

    /// Labels that keep the media collapsed; nil if there are none.
    private static func warnings(_ labels: [ATProtoLabel]) -> [String]? {
        let hiding: Set = ["porn", "sexual", "nudity", "graphic-media", "gore", "!warn", "!hide"]
        let found = labels.filter { $0.neg != true && hiding.contains($0.val) }.map(\.val)
        return found.isEmpty ? nil : found
    }

    /// at://did/app.bsky.feed.post/key → page on bsky.app, which also shows posts from other hosts.
    static func webURL(uri: String) -> URL? {
        let parts = uri.split(separator: "/")
        guard parts.count == 4, parts[0] == "at:", parts[2] == "app.bsky.feed.post" else { return nil }
        return safeWebURL("https://bsky.app/profile/\(parts[1])/post/\(parts[3])")
    }

    /// Facets are ignored where they overlap, exceed the text or cut a character in half.
    static func text(_ record: ATProtoRecord) -> AttributedString {
        let bytes = Array(record.text.utf8)
        var result = AttributedString(), position = 0
        for facet in record.facets.sorted(by: { $0.index.byteStart < $1.index.byteStart }) {
            let start = facet.index.byteStart, end = facet.index.byteEnd
            guard start >= position, end > start, end <= bytes.count,
                  let link = facet.features.lazy.compactMap(link).first,
                  let before = String(validating: bytes[position..<start], as: UTF8.self),
                  let marked = String(validating: bytes[start..<end], as: UTF8.self) else { continue }
            var piece = AttributedString(marked)
            piece.link = link
            result += AttributedString(before) + piece
            position = end
        }
        return result + AttributedString(String(decoding: bytes[position...], as: UTF8.self))
    }

    private static func link(_ feature: ATProtoFacet.Feature) -> URL? {
        switch feature.type {
        case "app.bsky.richtext.facet#link": return feature.uri.flatMap(safeWebURL)
        case "app.bsky.richtext.facet#mention": return feature.did.flatMap { safeWebURL("https://bsky.app/profile/\($0)") }
        case "app.bsky.richtext.facet#tag":
            let tag = feature.tag?.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
            return tag.flatMap { safeWebURL("https://bsky.app/hashtag/\($0)") }
        default: return nil
        }
    }
}
