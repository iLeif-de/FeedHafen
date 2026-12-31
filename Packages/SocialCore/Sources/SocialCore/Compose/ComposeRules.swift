import Foundation

/// What a service accepts in a post (A13).
public struct ComposeRules: Sendable, Equatable {
    public var maxCharacters = 500
    /// Bluesky also limits the size in bytes.
    var maxBytes: Int?
    public var maxImages = 4
    var maxImageBytes = 8_000_000
    var maxImagePixels = 16_000_000
    var maxAltText = 1500
    /// Empty: the service knows no choice.
    public var visibilities: [Visibility] = []
    public var offersWarning = false
    var maxWarning: Int?
    var defaultVisibility = Visibility.everyone
    /// 0: the service has no polls.
    public var maxPollOptions = 0
    var maxPollOption = 50
    /// In seconds.
    public var pollDurations = PollDraft.durations
    var service: Service

    /// Careful values until the server has answered.
    init(_ service: Service) {
        self.service = service
        switch service {
        case .mastodon:
            (visibilities, offersWarning) = ([.everyone, .unlisted, .followers, .mentioned], true)
            maxPollOptions = 4
        case .pixelfed:
            (visibilities, offersWarning, maxWarning) = ([.everyone, .unlisted, .followers], true, 140)
            (maxAltText, maxImagePixels) = (1000, 2_073_600)
        case .bluesky, .eurosky:
            (maxCharacters, maxBytes, maxImageBytes, maxAltText) = (300, 3000, 1_000_000, 2000)
        }
    }

    /// Counts the way the service does.
    func length(_ text: String, warning: String) -> Int {
        switch service {
        case .mastodon:
            // Links count 23 characters, mentions without their server.
            text.replacing(#/https?:\/\/\S+/#) { _ in String(repeating: "x", count: 23) }
                .replacing(#/(@[A-Za-z0-9_]+(?:[.-][A-Za-z0-9_]+)*)@[A-Za-z0-9.-]*[A-Za-z0-9]/#) { String($0.1) }.count + warning.count
        case .pixelfed: text.unicodeScalars.count
        case .bluesky, .eurosky: text.count
        }
    }

    // MARK: Loading

    static func load(_ account: Account, _ session: AccountSession) async -> ComposeRules? {
        var rules = ComposeRules(account.service)
        guard account.service.network == .activityPub else { return rules }
        struct Instance: Decodable {
            struct Configuration: Decodable {
                struct Statuses: Decodable { let max_characters, max_media_attachments: Int? }
                struct Media: Decodable { let image_size_limit, image_matrix_limit: Int? }
                struct Polls: Decodable { let max_options, max_characters_per_option, min_expiration, max_expiration: Int? }
                let statuses: Statuses?, media_attachments: Media?, polls: Polls?
            }
            let configuration: Configuration?
        }
        guard let answer = try? await session.send(.get(account.server, "/api/v1/instance")), answer.isSuccess,
              let instance = try? JSONDecoder().decode(Instance.self, from: answer.body) else { return nil }
        if let value = instance.configuration?.statuses?.max_characters, value > 0 { rules.maxCharacters = value }
        if let value = instance.configuration?.statuses?.max_media_attachments, value > 0 { rules.maxImages = value }
        if let value = instance.configuration?.media_attachments?.image_size_limit, value > 0 { rules.maxImageBytes = value }
        if let value = instance.configuration?.media_attachments?.image_matrix_limit, value > 0 { rules.maxImagePixels = value }

        if account.service == .mastodon, let polls = instance.configuration?.polls {
            if let value = polls.max_options, value > 1 { rules.maxPollOptions = value }
            if let value = polls.max_characters_per_option, value > 0 { rules.maxPollOption = value }
            let allowed = PollDraft.durations.filter { $0 >= polls.min_expiration ?? 0 && $0 <= polls.max_expiration ?? .max }
            if !allowed.isEmpty { rules.pollDurations = allowed }
        }

        struct Preferences: Decodable {
            let visibility: String?
            enum CodingKeys: String, CodingKey { case visibility = "posting:default:visibility" }
        }
        if let answer = try? await session.send(.get(account.server, "/api/v1/preferences")), answer.isSuccess,
           let name = (try? JSONDecoder().decode(Preferences.self, from: answer.body))?.visibility,
           let value = rules.visibilities.first(where: { $0.mastodonName == name }) { rules.defaultVisibility = value }
        return rules
    }
}

extension Visibility {
    var mastodonName: String {
        switch self {
        case .everyone: "public"
        case .unlisted: "unlisted"
        case .followers: "private"
        case .mentioned: "direct"
        }
    }
}

/// Marks links, mentions and hashtags; ATProto does not find them by itself.
struct TextMark: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case link(String), mention(handle: String), tag(String) }
    /// Counted in bytes.
    var start, end: Int
    var kind: Kind

    static func find(in text: String) -> [TextMark] {
        func mark(_ range: Range<String.Index>, _ kind: Kind) -> TextMark {
            TextMark(start: text.utf8.distance(from: text.startIndex, to: range.lowerBound), end: text.utf8.distance(from: text.startIndex, to: range.upperBound), kind: kind)
        }
        var marks: [TextMark] = []
        for match in text.matches(of: #/https?:\/\/[^\s<>"]+/#) {
            // Punctuation at the end belongs to the sentence.
            var link = match.output
            while let last = link.last, ".,;:!?'".contains(last) || (last == ")" && !link.contains("(")) { link = link.dropLast() }
            guard safeWebURL(String(link)) != nil else { continue }
            marks.append(mark(link.startIndex..<link.endIndex, .link(String(link))))
        }
        for match in text.matches(of: #/(?:^|[\s(])(@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+))/#) {
            marks.append(mark(match.1.startIndex..<match.1.endIndex, .mention(handle: match.2.lowercased())))
        }
        for match in text.matches(of: #/(?:^|\s)(#([^\s#.,;:!?()"']+))/#) where !match.2.allSatisfy(\.isNumber) {
            marks.append(mark(match.1.startIndex..<match.1.endIndex, .tag(String(match.2))))
        }
        return marks.sorted { $0.start < $1.start }
    }

    /// The same places counted the way text views do. ActivityPub also knows mentions like @name and @name@server.
    static func highlights(in text: String, _ network: Network) -> [NSRange] {
        var ranges: [Range<String.Index>] = find(in: text).compactMap { mark in
            if network == .activityPub, case .mention = mark.kind { return nil }
            return text.utf8.index(text.startIndex, offsetBy: mark.start)..<text.utf8.index(text.startIndex, offsetBy: mark.end)
        }
        if network == .activityPub {
            ranges += text.matches(of: #/(?:^|[\s(])(@[A-Za-z0-9_]+(?:[.-][A-Za-z0-9_]+)*(?:@[A-Za-z0-9.-]*[A-Za-z0-9])?)/#).map { $0.1.startIndex..<$0.1.endIndex }
        }
        return ranges.map { NSRange($0, in: text) }
    }
}
