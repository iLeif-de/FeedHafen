import AppIntents
import SocialCore

/// Fields that differ from the settings of the account only on request (A24, A33).
/// Every one starts with "as in the account", so shortcuts saved before they existed behave as before.

enum CoverChoice: String, AppEnum {
    case account, cover, show

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cover Pictures"
    static let caseDisplayRepresentations: [CoverChoice: DisplayRepresentation] = [.account: "As in the Account", .cover: "Yes", .show: "No"]

    var value: Bool? { self == .account ? nil : self == .cover }
}

enum VisibilityChoice: String, AppEnum {
    case account, everyone, unlisted, followers, mentioned

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Visible to"
    static let caseDisplayRepresentations: [VisibilityChoice: DisplayRepresentation] = [
        .account: "As in the Account", .everyone: "Everyone", .unlisted: "Everyone, unlisted", .followers: "Followers", .mentioned: "Mentioned people",
    ]

    var value: SocialCore.Visibility? {
        switch self {
        case .account: nil
        case .everyone: .everyone
        case .unlisted: .unlisted
        case .followers: .followers
        case .mentioned: .mentioned
        }
    }
}

enum ReplyChoice: String, AppEnum {
    case account, everyone, mentioned, followers, following, nobody

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Who Can Reply"
    static let caseDisplayRepresentations: [ReplyChoice: DisplayRepresentation] = [
        .account: "As in the Account", .everyone: "Everyone", .mentioned: "Mentioned people", .followers: "Followers", .following: "People You Follow", .nobody: "Nobody",
    ]

    var value: ReplyRule? {
        switch self {
        case .account: nil
        case .everyone: .everyone
        case .mentioned: .only([.mentioned])
        case .followers: .only([.followers])
        case .following: .only([.following])
        case .nobody: .nobody
        }
    }
}

enum QuoteChoice: String, AppEnum {
    case account, everyone, followers, nobody

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Who Can Quote"
    static let caseDisplayRepresentations: [QuoteChoice: DisplayRepresentation] = [.account: "As in the Account", .everyone: "Everyone", .followers: "Followers", .nobody: "Nobody"]

    var value: QuoteRule? {
        switch self {
        case .account: nil
        case .everyone: .everyone
        case .followers: .followers
        case .nobody: .nobody
        }
    }
}

struct LanguageEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Language"
    static let defaultQuery = LanguageQuery()

    /// A short code such as "de".
    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(PostLanguage.name(id))") }
}

struct LanguageQuery: EntityStringQuery {
    func entities(for ids: [String]) -> [LanguageEntity] { ids.map(LanguageEntity.init) }
    func suggestedEntities() -> [LanguageEntity] { (PostLanguage.ofPerson + PostLanguage.all.filter { !PostLanguage.ofPerson.contains($0) }).map(LanguageEntity.init) }
    /// A variable may hold a code or a name.
    func entities(matching text: String) -> [LanguageEntity] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let code = PostLanguage.all.first(where: { $0 == text.lowercased() }) { return [LanguageEntity(id: code)] }
        return PostLanguage.all.filter { PostLanguage.name($0).localizedStandardContains(text) }.map(LanguageEntity.init)
    }
}
