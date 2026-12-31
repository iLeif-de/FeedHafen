import Foundation

/// Turns Mastodon and Pixelfed answers into the shared model.
struct MastodonMapping: Sendable {
    /// Server of the receiving account; completes the handles of its own users.
    let host: String

    /// - Parameter nextCursor: from the Link header. A short page does not mean the end (Pixelfed).
    func timeline(from data: Data, nextCursor: String? = nil) throws -> TimelinePage {
        timeline(try JSONDecoder().decode([Lossy<MastodonStatus>].self, from: data), nextCursor: nextCursor)
    }

    func timeline(_ items: [Lossy<MastodonStatus>], nextCursor: String?) -> TimelinePage {
        let entries = items.compactMap { $0.value.flatMap(entry) }
        return TimelinePage(entries: entries, nextCursor: nextCursor, unreadable: items.count - entries.count)
    }

    func entry(_ status: MastodonStatus) -> TimelineEntry? {
        if status.reblogUnreadable { return nil }
        let id = canonicalID(status)
        guard let original = status.reblog?.status else {
            return TimelineEntry(id: id, post: post(status), date: status.createdAt)
        }
        return TimelineEntry(id: id, post: post(original), repostedBy: author(status.account), date: status.createdAt)
    }

    func post(_ status: MastodonStatus) -> Post {
        var post = Post(
            id: canonicalID(status),
            reference: .mastodon(id: status.id),
            author: author(status.account),
            createdAt: status.createdAt,
            text: HTMLText.parse(status.content, dropQuoteFallback: status.quote != nil),
            visibility: visibility(status.visibility)
        )
        post.contentWarning = status.spoilerText
        post.isSensitive = status.sensitive
        post.media = status.media.map(media)
        post.card = card(status)
        post.quote = status.quote.map(quote)
        post.counts = Counts(replies: status.replies, reposts: status.reblogs, likes: status.favourites)
        post.viewer.isLiked = status.favourited
        post.viewer.isReposted = status.reblogged
        post.isReply = status.inReplyToID != nil
        post.webURL = webURL(status)
        post.mentionedHandles = status.mentions.map(fullHandle)
        post.poll = status.poll
        post.language = status.language
        post.viewer.canQuote = status.canQuote
        if status.pollUnreadable { post.unsupported.insert(.poll) }
        if post.media.contains(where: { $0.kind == .unknown }) { post.unsupported.insert(.media) }
        return post
    }

    private func quote(_ quote: MastodonQuote) -> Quote {
        if quote.state == "pending" { return .pending }
        guard quote.state == "accepted", let status = quote.status?.status else { return .unavailable }
        return .post(QuotedPost(
            id: canonicalID(status), author: author(status.account), createdAt: status.createdAt,
            text: HTMLText.parse(status.content, dropQuoteFallback: status.quote != nil),
            contentWarning: status.spoilerText, isSensitive: status.sensitive,
            media: status.media.map(media), card: card(status), webURL: webURL(status), number: status.id, language: status.language
        ))
    }

    private func card(_ status: MastodonStatus) -> LinkCard? {
        guard let card = status.card, let url = card.url else { return nil }
        return LinkCard(url: url, title: card.title, summary: card.summary, imageURL: card.image)
    }

    /// Without a canonical address the number is made unique by its server, never merged by accident.
    private func canonicalID(_ status: MastodonStatus) -> String {
        status.uri ?? "\(host)#\(status.id)"
    }

    private func webURL(_ status: MastodonStatus) -> URL? {
        status.url ?? status.uri.flatMap(safeWebURL)
    }

    private func fullHandle(_ acct: String) -> String { acct.contains("@") ? acct : "\(acct)@\(host)" }

    func author(_ account: MastodonAccount) -> Author {
        let handle = fullHandle(account.acct)
        return Author(id: handle.lowercased(), name: account.displayName.nonEmpty ?? account.username,
                      handle: handle, avatarURL: account.avatar, webURL: account.url)
    }

    private func media(_ item: MastodonMedia) -> Media {
        let kind: Media.Kind = switch item.type {
        case "image": .image
        case "video": .video
        case "gifv": .animation
        case "audio": .audio
        default: .unknown
        }
        return Media(kind: kind, url: item.url, previewURL: item.previewURL, altText: item.description, aspectRatio: item.aspect)
    }

    /// Unknown values count as the least public one, so a reply never becomes too public (A5).
    private func visibility(_ value: String?) -> Visibility {
        switch value {
        case "public": .everyone
        case "unlisted": .unlisted
        case "private": .followers
        default: .mentioned
        }
    }
}
