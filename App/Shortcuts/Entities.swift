import AppIntents
import SocialCore

/// An account, to choose in a shortcut (A24).
struct AccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Account"
    static let defaultQuery = AccountQuery()

    let id: String
    @Property(title: "Name") var name: String
    @Property(title: "Handle") var handle: String
    @Property(title: "Service") var service: String

    init(_ account: Account) {
        id = account.id
        name = account.name
        handle = account.handle
        service = account.service.name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(service) · @\(handle)") }
}

struct AccountQuery: EnumerableEntityQuery {
    @Dependency private var automation: Automation

    @MainActor func allEntities() -> [AccountEntity] { automation.allAccounts.map(AccountEntity.init) }
    @MainActor func entities(for ids: [String]) -> [AccountEntity] { automation.allAccounts.filter { ids.contains($0.id) }.map(AccountEntity.init) }
}

/// A person as one account sees them; that account follows (D-043).
struct PersonEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Person", numericFormat: "\(placeholder: .int) people")
    static let defaultQuery = PersonQuery()

    let id: String
    @Property(title: "Name") var name: String
    @Property(title: "Handle") var handle: String
    @Property(title: "Link") var link: URL?
    @Property(title: "Service") var service: String
    @Property(title: "Account") var account: String

    init(_ found: Automation.FoundPerson) {
        id = found.id
        name = found.person.name
        handle = found.person.handle
        link = found.person.webURL
        service = found.account.service.name
        account = found.account.handle
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "@\(handle) · \(service)") }
}

/// Also takes text, so a handle is enough where a person is needed.
struct PersonQuery: EntityStringQuery {
    @Dependency private var automation: Automation

    @MainActor func entities(for ids: [String]) async throws -> [PersonEntity] {
        var list: [PersonEntity] = []
        for id in ids { list.append(PersonEntity(try await explained { try await automation.person(id) })) }
        return list
    }

    @MainActor func entities(matching text: String) async throws -> [PersonEntity] {
        // One letter finds everybody.
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).count > 1 else { return [] }
        return try await explained { try await automation.candidates(for: text) }.map(PersonEntity.init)
    }
}

/// A post with its parts, so a shortcut can use them one by one.
struct PostEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Post", numericFormat: "\(placeholder: .int) posts")
    static let defaultQuery = PostQuery()

    let id: String
    @Property(title: "Text") var text: String
    @Property(title: "Author") var author: String
    @Property(title: "Handle") var handle: String
    @Property(title: "Link") var link: URL?
    @Property(title: "Date") var date: Date
    @Property(title: "Service") var service: String
    @Property(title: "Account") var account: String
    @Property(title: "Shared by") var sharedBy: String?
    @Property(title: "Content warning") var warning: String?
    @Property(title: "Pictures") var pictures: [URL]
    @Property(title: "Replies") var replies: Int
    @Property(title: "Shares") var shares: Int
    @Property(title: "Favorites") var likes: Int

    init(_ found: Automation.Found) {
        let post = found.post
        id = found.id
        text = post.fullText
        author = post.author.name
        handle = post.author.handle
        link = post.webURL
        date = post.createdAt
        service = found.account.service.name
        account = found.account.handle
        sharedBy = found.sharedBy?.name
        warning = post.contentWarning
        pictures = post.media.filter { $0.kind == .image }.compactMap { $0.url ?? $0.previewURL }
        replies = post.counts.replies
        shares = post.counts.reposts
        likes = post.counts.likes
    }

    var displayRepresentation: DisplayRepresentation {
        // A warning covers the text here, too.
        DisplayRepresentation(title: "\(author)", subtitle: "\(warning ?? String(text.prefix(140)))")
    }
}

struct PostQuery: EntityQuery {
    @Dependency private var automation: Automation

    @MainActor func entities(for ids: [String]) async throws -> [PostEntity] {
        var list: [PostEntity] = []
        for id in ids { list.append(PostEntity(try await automation.post(id))) }
        return list
    }
}

enum NoticeKind: String, AppEnum {
    case like, repost, reply, mention, quote, follow, followRequest, pollEnded, newPost, edited, other

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kind of Notification"
    static let caseDisplayRepresentations: [NoticeKind: DisplayRepresentation] = [
        .like: "Favorite", .repost: "Shared", .reply: "Reply", .mention: "Mention", .quote: "Quote", .follow: "New follower",
        .followRequest: "Follow request", .pollEnded: "Poll ended", .newPost: "New post", .edited: "Edited post", .other: "Other",
    ]

    init(_ kind: Notice.Kind) {
        self = switch kind {
        case .likeOfShared: .like
        case .repostOfShared: .repost
        default: NoticeKind(rawValue: kind.rawValue) ?? .other
        }
    }
}

/// Only a result: nothing can be done with a notification itself, but with its post.
struct NoticeEntity: TransientAppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Notification", numericFormat: "\(placeholder: .int) notifications")

    @Property(title: "Kind") var kind: NoticeKind
    @Property(title: "Person") var person: String?
    @Property(title: "Handle") var handle: String?
    @Property(title: "Date") var date: Date
    @Property(title: "Service") var service: String
    @Property(title: "Account") var account: String
    @Property(title: "Post") var post: PostEntity?

    init() {
        kind = .other
        date = .distantPast
        service = ""
        account = ""
    }

    init(_ account: Account, _ notice: Notice) {
        kind = NoticeKind(notice.kind)
        person = notice.person?.name
        handle = notice.person?.handle
        date = notice.date
        service = account.service.name
        self.account = account.handle
        post = notice.post.map { PostEntity(Automation.Found(account: account, post: $0)) }
    }

    var displayRepresentation: DisplayRepresentation {
        let name = NoticeKind.caseDisplayRepresentations[kind]?.title ?? "Other"
        return DisplayRepresentation(title: "\(person ?? service)", subtitle: name)
    }
}
