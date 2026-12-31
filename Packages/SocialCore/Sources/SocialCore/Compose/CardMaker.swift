import Foundation

/// Makes link cards for accounts whose server makes none, such as WordPress (A3, D-030).
/// Everywhere else the service decides, and the app opens no linked page while reading.
@MainActor public final class CardMaker {
    private struct Stored: Codable {
        struct Entry: Codable { let card: LinkCard, date: Date }
        /// By server address: whether it leaves cards to the app.
        var servers: [String: Bool] = [:]
        var cards: [String: Entry] = [:]
    }

    static let daysKept = 30, maximumCount = 500

    private let transport: any HTTPTransport
    private let file: URL?
    private let now: () -> Date
    private var stored = Stored()
    /// Pages that offered nothing; asked again after the next start.
    private var empty: Set<String> = []
    private var serverTasks: [String: Task<Bool, Never>] = [:]
    private var cardTasks: [String: Task<LinkCard?, Never>] = [:]

    init(transport: any HTTPTransport, file: URL?, now: @escaping () -> Date = Date.init) {
        (self.transport, self.file, self.now) = (transport, file, now)
        guard let file, let data = try? Data(contentsOf: file), var old = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        let limit = now().addingTimeInterval(-Double(Self.daysKept) * 86_400)
        old.cards = old.cards.filter { $0.value.date > limit }
        // A server may have learned it in the meantime.
        old.servers = old.servers.filter(\.value)
        stored = old
    }

    /// What is known without asking anybody, so a row has its final height right away.
    public func known(_ post: Post, _ account: Account) -> LinkCard? {
        guard stored.servers[account.server.absoluteString] == true, let link = Self.link(in: post) else { return nil }
        return stored.cards[link.absoluteString]?.card
    }

    public func card(for post: Post, _ account: Account, _ session: AccountSession) async -> LinkCard? {
        guard account.service == .mastodon, let link = Self.link(in: post), await makesNoCards(account, session) else { return nil }
        let key = link.absoluteString
        if let entry = stored.cards[key] { return entry.card }
        guard !empty.contains(key) else { return nil }
        let task = cardTasks[key] ?? Task { [transport] in await LinkPreview.load(key, transport, withImage: false)?.card }
        cardTasks[key] = task
        let card = await task.value
        guard cardTasks.removeValue(forKey: key) != nil else { return card }
        if let card {
            stored.cards[key] = .init(card: card, date: now())
            if stored.cards.count > Self.maximumCount, let oldest = stored.cards.min(by: { $0.value.date < $1.value.date }) { stored.cards[oldest.key] = nil }
            save()
        } else { empty.insert(key) }
        return card
    }

    /// The first link a card could stand for, as servers choose it.
    static func link(in post: Post) -> URL? {
        guard post.card == nil, post.media.isEmpty, post.quote == nil else { return nil }
        return post.text.runs[\.link].lazy.compactMap { url, range -> URL? in
            let first = post.text[range].characters.first
            guard let url, first != "@", first != "#" else { return nil }
            return LinkPreview.reachable(url)
        }.first
    }

    private func makesNoCards(_ account: Account, _ session: AccountSession) async -> Bool {
        let server = account.server.absoluteString
        if let known = stored.servers[server] { return known }
        let task = serverTasks[server] ?? Task {
            struct Instance: Decodable { let version: String }
            guard let answer = try? await session.send(.get(account.server, "/api/v1/instance")), answer.isSuccess,
                  let instance = try? JSONDecoder().decode(Instance.self, from: answer.body) else { return false }
            let result = instance.version.localizedCaseInsensitiveContains("wordpress")
            stored.servers[server] = result
            if result { save() }
            return result
        }
        serverTasks[server] = task
        defer { serverTasks[server] = nil }
        return await task.value
    }

    /// A failure costs only another request later.
    private func save() {
        guard let file, let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
