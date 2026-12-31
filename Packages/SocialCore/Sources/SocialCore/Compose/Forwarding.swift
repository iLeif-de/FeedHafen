import Foundation

/// Passes a post on to another account, where it becomes a new post (A14, D-014, D-015):
/// posts of others as a card with a link, own posts with text and pictures.
struct Forwarding: Sendable {
    let post: Post
    let isOwn: Bool

    /// What the new post cannot carry over.
    enum Loss: Sendable, Hashable { case content, warning, picture }

    static let pictureLimit = 20_000_000, cardImageLimit = 8_000_000

    /// Hidden content stays hidden: a warning takes the place of text and picture.
    func card() -> LinkPreview? {
        guard let url = post.webURL else { return nil }
        let text = String(post.text.characters).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return LinkPreview(link: url.absoluteString, card: LinkCard(
            url: url, title: "\(post.author.name) (@\(post.author.handle))",
            summary: post.contentWarning ?? (text.count > 280 ? text.prefix(279) + "…" : text)
        ))
    }

    func cardImage(_ transport: any HTTPTransport) async -> Data? {
        guard post.contentWarning == nil, !post.isSensitive, let first = post.media.first(where: { $0.previewURL != nil || $0.kind == .image }) else { return nil }
        return await Self.picture(first.previewURL ?? first.url, transport, limit: Self.cardImageLimit)
    }

    /// The whole text. Services show links shortened, so the full address is put back.
    func text(offersWarning: Bool) -> String {
        var result = post.fullText
        if let card = post.card?.url.absoluteString, !result.contains(card) { result += (result.isEmpty ? "" : "\n\n") + card }
        if let warning = post.contentWarning, !offersWarning { result = "\(warning)\n\n\(result)" }
        return result
    }

    func losses(offersWarning: Bool) -> Set<Loss> {
        var losses: Set<Loss> = []
        if post.media.contains(where: { $0.kind != .image }) || post.quote != nil || post.poll != nil || !post.unsupported.isEmpty { losses.insert(.content) }
        if (post.isSensitive || post.contentWarning != nil) && !offersWarning && !post.media.isEmpty { losses.insert(.warning) }
        return losses
    }

    static func picture(_ url: URL?, _ transport: any HTTPTransport, limit: Int) async -> Data? {
        guard let url, let source = LinkPreview.reachable(url),
              let answer = try? await transport.send(URLRequest(url: source, timeoutInterval: 30), limit: limit + 1),
              answer.isSuccess, answer.body.count <= limit, ImagePreparation.aspectRatio(answer.body) != nil else { return nil }
        return answer.body
    }
}

extension Post {
    /// The text with whole addresses and full names, readable without the app.
    public var fullText: String {
        var result = ""
        for run in text.runs {
            let shown = String(text[run.range].characters)
            if run.link != nil, shown.hasPrefix("@") { result += mention(shown) }
            else if let link = run.link, !shown.hasPrefix("#") { result += link.absoluteString }
            else { result += shown }
        }
        return result
    }

    /// Mastodon shows "@name" only. On another server that could be somebody else, so the server is added.
    private func mention(_ shown: String) -> String {
        let people = Set((mentionedHandles ?? []).map { $0.lowercased() }).filter { "@" + $0.prefix { $0 != "@" } == shown.lowercased() }
        return people.count == 1 ? "@" + people.first! : shown
    }
}

extension AccountStore {
    /// The full picture for copying and saving, loaded without credentials.
    public func picture(_ media: Media) async throws -> Data {
        guard media.kind == .image, let data = await Forwarding.picture(media.url ?? media.previewURL, transport, limit: 100_000_000) else { throw AccountError.pictureUnavailable }
        return data
    }

    /// The own account that wrote the post.
    public func owner(of post: Post) -> Account? {
        accounts.first { account in
            switch account.service.network {
            case .activityPub: post.reference.isActivityPub && account.handle.lowercased() == post.author.handle.lowercased()
            case .atProto: !post.reference.isActivityPub && account.id == "atproto:\(post.author.id)"
            }
        }
    }
}
