import AppIntents
import SocialCore
import UniformTypeIdentifiers

/// Release builds drop actions no code refers to; the app names them all here at launch.
enum ShortcutActions {
    static let all: [any AppIntent.Type] = [PublishPost.self, DraftPost.self, GetPosts.self, GetNotifications.self, FindPost.self, SharePost.self, FavouritePost.self, PostAsMarkdown.self,
                                              SearchPosts.self, SearchPeople.self, SearchHashtags.self, GetPostsOfPerson.self, GetPostsWithHashtag.self,
                                              ReplyToPost.self, FollowPerson.self, SetBell.self, OpenFeedHafen.self]
}

/// Says in Shortcuts what the app would say.
private struct ActionError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource
}

@MainActor func explained<Value>(_ work: @MainActor () async throws -> Value) async throws -> Value {
    do { return try await work() } catch let error where error is AccountError || error is AutomationError { throw ActionError(localizedStringResource: errorMessage(error)) }
}

func pictures(_ files: [IntentFile], _ descriptions: [String]) -> [Automation.Picture] {
    files.enumerated().map { index, file in Automation.Picture(data: file.data, description: index < descriptions.count ? descriptions[index] : "", name: file.filename) }
}

struct PublishPost: AppIntent {
    static let title: LocalizedStringResource = "Publish Post"
    static let description = IntentDescription("Publishes a post with one of your accounts. Asks first, unless you turn that off.", categoryName: "Write")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Account") var account: AccountEntity
    @Parameter(title: "Pictures", default: [], supportedContentTypes: [.jpeg, .png, .heic, .heif, .webP, .gif, .tiff, .bmp]) var files: [IntentFile]
    @Parameter(title: "Picture Descriptions (One Line per Picture)", description: "The first line belongs to the first picture, and so on.", default: []) var descriptions: [String]
    @Parameter(title: "Warning Text", description: "People see it first and have to open the post.") var warning: String?
    @Parameter(title: "Cover Pictures", default: .account) var covers: CoverChoice
    @Parameter(title: "Language", description: "Leave empty to let FeedHafen recognize it.") var language: LanguageEntity?
    @Parameter(title: "Visible to", default: .account) var visibility: VisibilityChoice
    @Parameter(title: "Who Can Reply", description: "Bluesky and Eurosky only.", default: .account) var replies: ReplyChoice
    @Parameter(title: "Who Can Quote", default: .account) var quotes: QuoteChoice
    @Parameter(title: "Ask Before Publishing", default: true) var asks: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Publish \(\.$text) as \(\.$account)") {
            \.$files
            \.$descriptions
            \.$warning
            \.$covers
            \.$language
            \.$visibility
            \.$replies
            \.$quotes
            \.$asks
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PostEntity?> {
        let model = try await explained { try await automation.prepare(text, warning: warning, pictures: pictures(files, descriptions),
                                                                             choices: .init(language: language?.id, hidesPictures: covers.value, visibility: visibility.value, replies: replies.value, quotes: quotes.value), as: account.id) }
        if asks {
            try await requestConfirmation(actionName: .post, dialog: "Publish as @\(account.handle) (\(account.service))?\n\n\(text)")
        }
        let sent = try await explained { try await automation.send(model) }
        return .result(value: sent.map(PostEntity.init))
    }
}

struct DraftPost: AppIntent {
    static let title: LocalizedStringResource = "Prepare Post"
    static let description = IntentDescription("Opens a draft in FeedHafen. You send it there.", categoryName: "Write")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Text", default: "", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Account") var account: AccountEntity?
    @Parameter(title: "Pictures", default: [], supportedContentTypes: [.jpeg, .png, .heic, .heif, .webP, .gif, .tiff, .bmp]) var files: [IntentFile]
    @Parameter(title: "Picture Descriptions (One Line per Picture)", description: "The first line belongs to the first picture, and so on.", default: []) var descriptions: [String]
    @Parameter(title: "Cover Pictures", default: .account) var covers: CoverChoice
    @Parameter(title: "Language", description: "Leave empty to let FeedHafen recognize it.") var language: LanguageEntity?
    @Parameter(title: "Visible to", default: .account) var visibility: VisibilityChoice
    @Parameter(title: "Who Can Reply", description: "Bluesky and Eurosky only.", default: .account) var replies: ReplyChoice
    @Parameter(title: "Who Can Quote", default: .account) var quotes: QuoteChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Prepare a post with \(\.$text)") {
            \.$account
            \.$files
            \.$descriptions
            \.$covers
            \.$language
            \.$visibility
            \.$replies
            \.$quotes
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult {
        try await explained { 
            try await automation.openDraft(text, pictures: pictures(files, descriptions),
                                           choices: .init(language: language?.id, hidesPictures: covers.value, visibility: visibility.value, replies: replies.value, quotes: quotes.value), as: account?.id)
        }
        return .result()
    }
}

struct GetPosts: AppIntent {
    static let title: LocalizedStringResource = "Get Posts"
    static let description = IntentDescription("Gets the newest posts of your home timelines. Your reading position in the app stays.", categoryName: "Read", resultValueName: "Posts")

    @Parameter(title: "Account", description: "Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 20, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary { Summary("Get the newest \(\.$count) posts") { \.$account } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PostEntity]> {
        .result(value: try await explained { try await automation.posts(of: account?.id, count: count) }.map(PostEntity.init))
    }
}

struct GetNotifications: AppIntent {
    static let title: LocalizedStringResource = "Get Notifications"
    static let description = IntentDescription("Gets the newest notifications. They stay new in the app.", categoryName: "Read", resultValueName: "Notifications")

    @Parameter(title: "Account", description: "Leave empty for all accounts.") var account: AccountEntity?
    @Parameter(title: "Count", default: 20, inclusiveRange: (1, 100)) var count: Int

    static var parameterSummary: some ParameterSummary { Summary("Get the newest \(\.$count) notifications") { \.$account } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[NoticeEntity]> {
        .result(value: try await explained { try await automation.notices(of: account?.id, count: count) }.map { NoticeEntity($0.account, $0.notice) })
    }
}

struct FindPost: AppIntent {
    static let title: LocalizedStringResource = "Find Post by Link"
    static let description = IntentDescription("Finds the post behind a web link, for example from the share menu.", categoryName: "Read", resultValueName: "Post")

    @Parameter(title: "Link") var link: URL
    @Parameter(title: "Account", description: "The account that shares or favorites later. Leave empty for the first one that finds the post.") var account: AccountEntity?

    static var parameterSummary: some ParameterSummary { Summary("Find the post at \(\.$link)") { \.$account } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PostEntity> {
        .result(value: PostEntity(try await explained { try await automation.post(at: link, through: account?.id) }))
    }
}

struct SharePost: AppIntent {
    static let title: LocalizedStringResource = "Share Post"
    static let description = IntentDescription("Shares a post with your followers, or takes it back. The account that received the post acts.", categoryName: "React")

    @Parameter(title: "Post") var post: PostEntity
    @Parameter(title: "Take Back", default: false) var takesBack: Bool
    @Parameter(title: "Ask Before Sharing", default: true) var asks: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Share \(\.$post)") {
            \.$takesBack
            \.$asks
        }
    }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PostEntity> {
        if asks, !takesBack {
            try await requestConfirmation(actionName: .share, dialog: "Share the post by \(post.author) as @\(post.account) (\(post.service))?\n\n\(post.warning ?? post.text)")
        }
        return .result(value: PostEntity(try await explained { try await automation.set(.repost, !takesBack, on: post.id) }))
    }
}

/// The type name stays British: saved shortcuts refer to it.
struct FavouritePost: AppIntent {
    static let title: LocalizedStringResource = "Favorite Post"
    static let description = IntentDescription("Favorites a post, or takes it back. The account that received the post acts.", categoryName: "React")

    @Parameter(title: "Post") var post: PostEntity
    @Parameter(title: "Take Back", default: false) var takesBack: Bool

    static var parameterSummary: some ParameterSummary { Summary("Favorite \(\.$post)") { \.$takesBack } }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PostEntity> {
        .result(value: PostEntity(try await explained { try await automation.set(.like, !takesBack, on: post.id) }))
    }
}

struct PostAsMarkdown: AppIntent {
    static let title: LocalizedStringResource = "Get Post as Markdown"
    static let description = IntentDescription("Text, author, date, pictures and link of a post, for notes and archives.", categoryName: "Read", resultValueName: "Markdown")

    @Parameter(title: "Post") var post: PostEntity

    static var parameterSummary: some ParameterSummary { Summary("Get \(\.$post) as Markdown") }

    @Dependency private var automation: Automation

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await explained { try await automation.post(post.id) }.post.markdown)
    }
}
