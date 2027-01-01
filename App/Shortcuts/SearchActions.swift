import AppIntents
import SocialCore

// Searching, people and places in the app (A24, D-043).

struct SearchPosts: AppIntent {
    static let title: LocalizedStringResource = "Search Posts"
    static let description = IntentDescription("Searches posts through your accounts, newest first. Not every Mastodon server searches posts.", categoryName: "Search", resultValueName: "Posts")

    @Parameter(title: "Search Text") var text: String
    @Parameter(title: "Account", description: "Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 20, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Search posts for \(\.$text)") {
            \.$account
            \.$count
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PostEntity]> {
        .result(value: try await explained { try await automation.posts(matching: text, of: account?.id, count: count) }.map(PostEntity.init))
    }
}

struct SearchPeople: AppIntent {
    static let title: LocalizedStringResource = "Search People"
    static let description = IntentDescription("Searches people by name or handle through your accounts.", categoryName: "Search", resultValueName: "People")

    @Parameter(title: "Search Text") var text: String
    @Parameter(title: "Account", description: "The account that follows later. Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 10, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Search people for \(\.$text)") {
            \.$account
            \.$count
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PersonEntity]> {
        .result(value: try await explained { try await automation.people(matching: text, of: account?.id, count: count) }.map(PersonEntity.init))
    }
}

struct SearchHashtags: AppIntent {
    static let title: LocalizedStringResource = "Search Hashtags"
    static let description = IntentDescription("Finds hashtags that match a word. Bluesky and Eurosky have no list of hashtags.", categoryName: "Search", resultValueName: "Hashtags")

    @Parameter(title: "Search Text") var text: String
    @Parameter(title: "Account", description: "Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 10, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Search hashtags for \(\.$text)") {
            \.$account
            \.$count
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        .result(value: try await explained { try await automation.hashtags(matching: text, of: account?.id, count: count) })
    }
}

struct GetPostsOfPerson: AppIntent {
    static let title: LocalizedStringResource = "Get Posts of Person"
    static let description = IntentDescription("Gets the newest posts of a person, without replies.", categoryName: "Read", resultValueName: "Posts")

    @Parameter(title: "Person") var person: PersonEntity
    @Parameter(title: "Count", default: 20, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary { Summary("Get the newest \(\.$count) posts of \(\.$person)") }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PostEntity]> {
        .result(value: try await explained { try await automation.posts(by: person.id, count: count) }.map(PostEntity.init))
    }
}

struct GetPostsWithHashtag: AppIntent {
    static let title: LocalizedStringResource = "Get Posts with Hashtag"
    static let description = IntentDescription("Gets the newest posts with a hashtag.", categoryName: "Read", resultValueName: "Posts")

    @Parameter(title: "Hashtag") var tag: String
    @Parameter(title: "Account", description: "Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 20, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary { Summary("Get the newest \(\.$count) posts with \(\.$tag)") { \.$account } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PostEntity]> {
        .result(value: try await explained { try await automation.posts(tagged: tag, of: account?.id, count: count) }.map(PostEntity.init))
    }
}

struct ReplyToPost: AppIntent {
    static let title: LocalizedStringResource = "Reply to Post"
    static let description = IntentDescription("Replies to a post. The account that received the post answers. Asks first, unless you turn that off.", categoryName: "Write")

    @Parameter(title: "Post") var post: PostEntity
    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Pictures", default: [], supportedContentTypes: [.jpeg, .png, .heic, .heif, .webP, .gif, .tiff, .bmp]) var files: [IntentFile]
    @Parameter(title: "Picture Descriptions (One Line per Picture)", description: "The first line belongs to the first picture, and so on.", default: []) var descriptions: [String]
    @Parameter(title: "Cover Pictures", default: .account) var covers: CoverChoice
    @Parameter(title: "Language", description: "Leave empty to let FeedHafen recognize it.") var language: LanguageEntity?
    @Parameter(title: "Visible to", default: .account) var visibility: VisibilityChoice
    @Parameter(title: "Who Can Quote", default: .account) var quotes: QuoteChoice
    @Parameter(title: "Ask Before Publishing", default: true) var asks: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Reply to \(\.$post) with \(\.$text)") {
            \.$files
            \.$descriptions
            \.$covers
            \.$language
            \.$visibility
            \.$quotes
            \.$asks
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PostEntity?> {
        let model = try await explained { try await automation.prepareReply(text, to: post.id, pictures: pictures(files, descriptions),
                                                                                  choices: .init(language: language?.id, hidesPictures: covers.value, visibility: visibility.value, quotes: quotes.value)) }
        if asks {
            try await requestConfirmation(actionName: .post, dialog: "Reply to \(post.author) as @\(post.account) (\(post.service))?\n\n\(model.text)")
        }
        let sent = try await explained { try await automation.send(model) }
        return .result(value: sent.map(PostEntity.init))
    }
}

struct FollowPerson: AppIntent {
    static let title: LocalizedStringResource = "Follow Person"
    static let description = IntentDescription("Follows a person, or takes it back. The account that found the person acts.", categoryName: "React")

    @Parameter(title: "Person") var person: PersonEntity
    @Parameter(title: "Take Back", default: false) var takesBack: Bool
    @Parameter(title: "Ask Before Following", default: true) var asks: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Follow \(\.$person)") {
            \.$takesBack
            \.$asks
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PersonEntity> {
        if asks {
            let question: IntentDialog = takesBack ? "Unfollow @\(person.handle) as @\(person.account) (\(person.service))?" : "Follow @\(person.handle) as @\(person.account) (\(person.service))?"
            try await requestConfirmation(actionName: .continue, dialog: question)
        }
        try await explained { try await automation.setFollow(!takesBack, person.id) }
        return .result(value: person)
    }
}

struct SetBell: AppIntent {
    static let title: LocalizedStringResource = "Notify About New Posts"
    static let description = IntentDescription("Turns the bell of a person on or off. New posts then appear in the notifications. Your account has to follow the person.", categoryName: "React")

    @Parameter(title: "Person") var person: PersonEntity
    @Parameter(title: "Take Back", default: false) var takesBack: Bool

    static var parameterSummary: some ParameterSummary { Summary("Notify me about new posts of \(\.$person)") { \.$takesBack } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PersonEntity> {
        try await explained { try await automation.setNotify(!takesBack, person.id) }
        return .result(value: person)
    }
}

enum AppPlace: String, AppEnum {
    case home, notifications, search, account

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place in FeedHafen"
    static let caseDisplayRepresentations: [AppPlace: DisplayRepresentation] = [.home: "Home", .notifications: "Notifications", .search: "Search", .account: "Account"]
}

struct OpenFeedHafen: AppIntent {
    static let title: LocalizedStringResource = "Open FeedHafen"
    static let description = IntentDescription("Opens FeedHafen at home, notifications, search or an account.", categoryName: "Open")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Place", default: .home) var place: AppPlace
    @Parameter(title: "Account") var account: AccountEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$place, .equalTo, .account) { Summary("Open FeedHafen at \(\.$place) \(\.$account)") } otherwise: { Summary("Open FeedHafen at \(\.$place)") }
    }

    @Dependency private var navigation: Navigation

    @MainActor func perform() async throws -> some IntentResult {
        switch place {
        case .home: navigation.request = .home
        case .notifications: navigation.request = .notifications
        case .search: navigation.request = .search
        case .account:
            guard let account else { throw $account.needsValueError() }
            navigation.request = .account(account.id)
        }
        return .result()
    }
}
