import CoreGraphics
import Foundation
import Observation

/// A post or reply being written.
@MainActor @Observable
public final class ComposeModel: Identifiable {
    public struct Picture: Identifiable, Sendable {
        public let id = UUID()
        public let data: Data
        public var altText = ""
        /// Width divided by height, as it is shown.
        public let aspectRatio: Double

        /// A small version for the window; decoding a large photo there would stall it.
        public func preview() async -> CGImage? {
            await Task.detached { ImagePreparation.thumbnail(data, longestEdge: 1200) }.value
        }
    }

    /// Why sending is not possible right now.
    public enum Blocker: Equatable, Sendable {
        case empty, tooLong(by: Int), warningTooLong, tooManyPictures(max: Int), pictureNeeded, altTextTooLong
        case preparing, cardWithPictures, pollNotOffered, pollWithPictures, pollIncomplete, pollAnswerTooLong(max: Int)
        case offline, loginNeeded, rightsMissing, replyNotAllowed
    }

    /// The post being answered, as each receiving account knows it.
    public let answered: [StreamItem.Copy]
    /// The post being quoted, as each receiving account knows it.
    public let quoted: [StreamItem.Copy]
    /// The post being passed on to another account (A14).
    let forwarding: Forwarding?
    /// Card of a post passed on; takes the place of a link preview.
    private var forwardedCard: LinkPreview?
    /// True while pictures of an own post are being fetched.
    public private(set) var isPreparing = false
    private var losses: Set<Forwarding.Loss> = []
    public var losesContent: Bool { losses.contains(.content) }
    public var losesWarning: Bool { losses.contains(.warning) && !pictures.isEmpty }
    public var losesPicture: Bool { losses.contains(.picture) }
    public var text = "" { didSet { if text != oldValue { textChanged(from: oldValue) } } }
    public var warning = ""
    public var hasWarning = false
    public private(set) var pictures: [Picture] = []
    public var poll: PollDraft?
    public private(set) var isSending = false
    /// Finished previews; nil inside means the page offers none.
    private var previews: [String: LinkPreview?] = [:]
    private var unwantedPreviews: Set<String> = []
    /// Link that the card stands for; it is no longer in the text (D-028).
    private var cardLink: String?
    /// Links that were pasted or inserted in one piece, so nobody is still typing them.
    @ObservationIgnored private var wholeLinks: Set<String> = []
    @ObservationIgnored private var startedWithCard = false
    @ObservationIgnored private var previewTasks: [String: Task<LinkPreview?, Never>] = [:]
    public private(set) var problem: SendProblem?
    public var accountID: Account.ID { didSet { if accountID != oldValue { accountChanged() } } }
    private var chosenVisibility: Visibility?
    private var chosenLanguage: String?
    private var chosenHiding: Bool?
    private var chosenReplies: ReplyRule?
    private var chosenQuotes: QuoteRule?

    /// For posts written outside the compose window (A24); otherwise the app shows the result.
    @ObservationIgnored var onSent: ((Post?) -> Void)?
    @ObservationIgnored private unowned let composer: Composer
    @ObservationIgnored private var initialText: String
    @ObservationIgnored private var initialPictures: [UUID] = []
    @ObservationIgnored private(set) var preparation: Task<Void, Never>?
    @ObservationIgnored private let initialWarning: String
    private struct UploadKey: Hashable { let accountID: Account.ID, pictureID: UUID, altText: String }
    @ObservationIgnored private var uploads: [UploadKey: UploadedImage] = [:]
    private struct Attempt { var content: Content, key = UUID(), recordKey = PostSender.recordKey(), mayHaveArrived = false }
    private struct Content: Equatable { let accountID: Account.ID, text: String, warning: String?, visibility: Visibility, pictures: [String], poll: PollDraft?, card: UUID?, language: String, hidesPictures: Bool?, replies: ReplyRule?, quotes: QuoteRule? }
    @ObservationIgnored private var attempt: Attempt?

    init(composer: Composer, accountID: Account.ID, answered: [StreamItem.Copy] = [], quoted: [StreamItem.Copy] = [], forwarding: Forwarding? = nil, startingWith start: String = "") {
        self.composer = composer
        self.quoted = quoted
        self.forwarding = forwarding
        self.accountID = accountID
        self.answered = answered
        var text = start, warning = ""
        if let post = answered.first?.post {
            // On ActivityPub only mentioned people are told about a reply.
            if post.reference.isActivityPub {
                let own = Set(composer.accounts.accounts.map { $0.handle.lowercased() })
                var seen = own
                let people = ([post.author.handle] + (post.mentionedHandles ?? [])).filter { seen.insert($0.lowercased()).inserted }
                text = people.map { "@\($0) " }.joined()
            }
            warning = post.contentWarning ?? ""
        }
        (initialText, initialWarning) = (text, warning)
        self.text = text
        self.warning = warning
        hasWarning = !warning.isEmpty
        wholeLinks = Set(Self.links(in: text).map(\.address))
        if let forwarding { prepare(forwarding) }
    }

    private func prepare(_ forwarding: Forwarding) {
        let transport = composer.accounts.transport, rules = rules
        guard forwarding.isOwn else {
            // Mastodon makes the card itself from the link in the text.
            guard account?.service.network == .atProto else {
                text = forwarding.post.webURL.map { "\n\n\($0.absoluteString)" } ?? ""
                initialText = text
                return
            }
            forwardedCard = forwarding.card()
            preparation = Task {
                let image = await forwarding.cardImage(transport)
                forwardedCard?.image = image
            }
            return
        }
        text = forwarding.text(offersWarning: rules.offersWarning)
        initialText = text
        if rules.offersWarning, let warning = forwarding.post.contentWarning { (self.warning, hasWarning) = (warning, true) }
        losses = forwarding.losses(offersWarning: rules.offersWarning)
        let media = forwarding.post.media.filter { $0.kind == .image }
        guard !media.isEmpty else { return }
        isPreparing = true
        preparation = Task {
            for item in media {
                if let data = await Forwarding.picture(item.url ?? item.previewURL, transport, limit: Forwarding.pictureLimit), addPicture(data) {
                    pictures[pictures.count - 1].altText = item.altText ?? ""
                } else { losses.insert(.picture) }
            }
            initialPictures = pictures.map(\.id)
            isPreparing = false
        }
    }

    public var isReply: Bool { !answered.isEmpty }
    public var isForward: Bool { forwarding != nil }
    public var account: Account? { composer.accounts.accounts.first { $0.id == accountID } }
    public var choices: [Account] {
        // Text and card were made for this network.
        if let forwarding { return composer.forwardChoices(forwarding.post).filter { $0.service.network == account?.service.network } }
        return quoted.isEmpty ? composer.choices(answering: answered) : composer.quoteChoices(quoted)
    }
    public var rules: ComposeRules { account.map(composer.rules) ?? ComposeRules(.mastodon) }

    /// For replies only those that are not more public than the original (A5).
    public var visibilities: [Visibility] {
        // Mastodon refuses private mentions that quote somebody who is not mentioned.
        rules.visibilities.filter { $0 >= leastVisible && (quoted.isEmpty || $0 != .mentioned) }
    }

    private var leastVisible: Visibility { (answered.first ?? quoted.first)?.post.visibility ?? .everyone }

    public var visibility: Visibility {
        get {
            let wanted = chosenVisibility ?? max(preferences?.visibility ?? .everyone, leastVisible)
            return visibilities.contains(wanted) ? wanted : visibilities.first ?? .everyone
        }
        set { chosenVisibility = newValue }
    }

    // MARK: What the account sets and the post may change (A33)

    private var preferences: AccountPreferences? { composer.accounts.preferences[accountID] }

    /// The settings of the new account hold; the language belongs to the text.
    private func accountChanged() {
        (chosenVisibility, chosenHiding, chosenReplies, chosenQuotes) = (nil, nil, nil, nil)
        fitCard()
    }

    /// Recognized from the text until somebody chooses one.
    public var language: String {
        get {
            if let chosenLanguage { return chosenLanguage }
            let usual = preferences?.language ?? composer.lastLanguage ?? composer.systemLanguage
            // Names, hashtags and addresses tell little about the language.
            let own = text.replacing(#/(?:https?:\/\/|[@#])\S+/#, with: "")
            let found = SpokenLanguage.detect(own, stated: usual).map(SpokenLanguage.base)
            // Keeps the exact form of the account, such as "zh-TW".
            return found == nil || found == SpokenLanguage.base(usual) ? usual : found ?? usual
        }
        set { chosenLanguage = newValue }
    }

    /// Pixelfed stores none.
    public var offersLanguage: Bool { account?.service != .pixelfed }

    /// Pictures get a content warning, even without words (Mastodon and Pixelfed).
    public var hidesPictures: Bool {
        get { sentHiding ?? false }
        set { chosenHiding = newValue }
    }
    public var offersHiding: Bool { rules.offersWarning && !pictures.isEmpty }
    /// A written warning hides them anyway.
    public var mustHidePictures: Bool { sentWarning != nil }
    private var sentHiding: Bool? { chosenHiding ?? (forwarding?.post.isSensitive == true ? true : preferences?.hidesPictures) }

    /// Only the beginning of a conversation decides who may answer.
    public var offersReplyRule: Bool { account?.service.network == .atProto && !isReply }
    public var replies: ReplyRule {
        get { chosenReplies ?? preferences?.replies ?? .everyone }
        set { chosenReplies = newValue }
    }
    /// Set at the service with lists, which the app cannot choose; offered as "as in the account".
    public var accountReplies: ReplyRule? { preferences?.replies.hasLists == true ? preferences?.replies : nil }

    /// Empty: the service knows no choice, or the post is not public anyway.
    public var quoteRules: [QuoteRule] {
        guard let account, preferences?.quotes != nil else { return [] }
        if account.service.network == .atProto { return [.everyone, .nobody] }
        return visibility <= .unlisted ? QuoteRule.allCases : []
    }
    /// Mastodon never lets anybody quote a post that is not public.
    var cannotBeQuoted: Bool { account?.service == .mastodon && visibility > .unlisted }
    public var quotes: QuoteRule {
        get { chosenQuotes ?? preferences?.quotes ?? .everyone }
        set { chosenQuotes = newValue }
    }

    /// Who will see a private post besides oneself, as written in the text; nil if it is not private.
    public var privateReaders: [String]? {
        guard let account, visibility == .mentioned, !rules.visibilities.isEmpty else { return nil }
        let own = [account.handle.lowercased(), String(account.handle.lowercased().prefix { $0 != "@" })]
        var seen = Set(own)
        return marks.map { String((text as NSString).substring(with: $0)) }.filter { $0.hasPrefix("@") && seen.insert($0.dropFirst().lowercased()).inserted }
    }

    private var sentWarning: String? { rules.offersWarning && hasWarning ? warning.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty : nil }
    private var sentText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var remaining: Int { rules.maxCharacters - rules.length(sentText, warning: sentWarning ?? "") }

    public var blocker: Blocker? {
        guard let account, !account.needsLogin else { return .loginNeeded }
        if isReply, !composer.canReply(answered, as: account) || (!rules.visibilities.isEmpty && visibilities.isEmpty) { return .replyNotAllowed }
        if isPreparing { return .preparing }
        if forwardedCard != nil, !pictures.isEmpty { return .cardWithPictures }
        if account.service == .mastodon, account.lacksRights, !pictures.isEmpty { return .rightsMissing }
        if pictures.count > rules.maxImages { return .tooManyPictures(max: rules.maxImages) }
        if account.service == .pixelfed, !isReply, pictures.isEmpty { return .pictureNeeded }
        if let poll {
            if rules.maxPollOptions == 0 { return .pollNotOffered }
            if !pictures.isEmpty { return .pollWithPictures }
            // The same answer twice is refused by the server.
            if poll.answers.count < 2 || Set(poll.answers).count < poll.answers.count { return .pollIncomplete }
            if poll.answers.contains(where: { $0.count > rules.maxPollOption }) { return .pollAnswerTooLong(max: rules.maxPollOption) }
        }
        if sentText.isEmpty, pictures.isEmpty, forwardedCard == nil, cardLink == nil { return .empty }
        if remaining < 0 { return .tooLong(by: -remaining) }
        if let bytes = rules.maxBytes, sentText.utf8.count > bytes { return .tooLong(by: sentText.utf8.count - bytes) }
        if let limit = rules.maxWarning, (sentWarning ?? "").unicodeScalars.count > limit { return .warningTooLong }
        if pictures.contains(where: { $0.altText.count > rules.maxAltText }) { return .altTextTooLong }
        if !composer.isOnline { return .offline }
        return nil
    }

    public var lacksAltText: Bool { pictures.contains { $0.altText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    /// Even unchanged: this text exists nowhere else in the app.
    func askBeforeClosing() { initialText = "" }

    /// Whether closing would lose something.
    public var hasContent: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) != initialText.trimmingCharacters(in: .whitespacesAndNewlines) || (hasWarning && warning != initialWarning) || pictures.map(\.id) != initialPictures || poll != nil || (cardLink != nil && !startedWithCard)
    }

    // MARK: Link preview

    /// The link whose page is shown as a card. No service shows a card next to pictures.
    public var previewLink: String? {
        guard let service = account?.service, service != .pixelfed, pictures.isEmpty, forwardedCard == nil else { return nil }
        if let cardLink { return cardLink }
        guard let link = Self.links(in: text).first?.address else { return nil }
        // Mastodon shows either a quote or a card.
        if service == .mastodon { return quoted.isEmpty ? link : nil }
        return unwantedPreviews.contains(link) ? nil : link
    }

    /// Mastodon makes the card itself from the link in the text; the one shown here is only a preview.
    public var attachesCard: Bool { account?.service.network == .atProto }

    public var preview: LinkPreview? { forwardedCard ?? previewLink.flatMap { previews[$0] ?? nil } }

    public func loadPreview() async {
        guard let link = previewLink, previews[link] == nil else { return }
        let transport = composer.accounts.transport
        let task = previewTasks[link] ?? Task { await LinkPreview.load(link, transport) }
        previewTasks[link] = task
        previews[link] = .some(await task.value)
        takeLink()
    }

    private static func links(in text: String) -> [(address: String, range: Range<String.Index>)] {
        TextMark.find(in: text).compactMap { mark in
            guard case .link(let link) = mark.kind else { return nil }
            return (link, text.utf8.index(text.startIndex, offsetBy: mark.start)..<text.utf8.index(text.startIndex, offsetBy: mark.end))
        }
    }

    private func textChanged(from old: String) {
        for link in Self.links(in: text) where text.count - old.count >= link.address.count && !old.contains(link.address) { wholeLinks.insert(link.address) }
        takeLink()
    }

    /// The card shows the link already. Takes it out of the text if it stands at the end or alone in its line, and nobody is still typing it (D-028).
    private func takeLink(isFinished: Bool = false) {
        guard attachesCard, !isSending || isFinished, cardLink == nil, preview != nil, let link = previewLink,
              let range = Self.links(in: text).first(where: { $0.address == link })?.range else { return }
        let before = text[..<range.lowerBound], after = text[range.upperBound...]
        guard isFinished || wholeLinks.contains(link) || after.first?.isWhitespace == true else { return }
        var new: String
        if after.allSatisfy(\.isWhitespace) {
            new = String(before)
            while new.last?.isWhitespace == true { new.removeLast() }
            // Ready to write on.
            if !new.isEmpty { new += " " }
        } else if before.last?.isNewline ?? true, after.first?.isNewline == true {
            new = String(before) + after.drop(while: \.isWhitespace)
        } else { return }
        cardLink = link
        if text == initialText { (initialText, startedWithCard) = (new, true) }
        text = new
    }

    /// Without its card the link returns to the text.
    private func returnLink() {
        guard let link = cardLink else { return }
        cardLink = nil
        wholeLinks.insert(link)
        guard !text.contains(link) else { return }
        text += (text.isEmpty || text.last?.isWhitespace == true ? "" : " ") + link
    }

    /// Account or pictures changed.
    private func fitCard() {
        if attachesCard, pictures.isEmpty { takeLink() } else { returnLink() }
    }

    public func removePreview() {
        if forwardedCard != nil { forwardedCard = nil; return }
        if let link = previewLink { unwantedPreviews.insert(link) }
        returnLink()
    }

    /// What the service will show as link, mention or hashtag.
    public var marks: [NSRange] { account.map { TextMark.highlights(in: text, $0.service.network) } ?? [] }

    /// People to mention, as the acting account finds them.
    public func findPeople(_ query: String) async throws -> [Author] {
        guard let account else { return [] }
        return try await PeopleSearch.find(query, account, composer.accounts.session(for: account))
    }

    /// Completes a typed address; nil if it is none.
    public static func webAddress(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let address = text.contains("://") ? text : "https://" + text
        guard let url = safeWebURL(address), url.host()?.contains(".") == true else { return nil }
        return address
    }

    // MARK: Pictures

    /// - Returns: false if this is not a readable picture.
    @discardableResult
    public func addPicture(_ data: Data) -> Bool {
        guard let ratio = ImagePreparation.aspectRatio(data) else { return false }
        pictures.append(Picture(data: data, aspectRatio: ratio))
        fitCard()
        return true
    }

    public func removePicture(_ id: UUID) {
        pictures.removeAll { $0.id == id }
        fitCard()
    }
    public func setAltText(_ text: String, for id: UUID) {
        if let index = pictures.firstIndex(where: { $0.id == id }) { pictures[index].altText = text }
    }

    // MARK: Sending

    /// Sends once. Everything stays if it fails; nothing is repeated by itself.
    public func send() async {
        guard blocker == nil, !isSending, let account else { return }
        isSending = true
        problem = nil
        defer { isSending = false }
        let session = composer.accounts.session(for: account)
        // Without them the post might reach more people than the account allows.
        do { _ = try await composer.accounts.preferences.need(account, session) } catch {
            problem = .notSent(error as? AccountError ?? .noConnection)
            return
        }
        // They may have just arrived and change who sees the post.
        guard blocker == nil else { return }
        let sender = PostSender(account: account, session: session, pollDelay: composer.pollDelay)
        // Whoever sends quickly gets the card too.
        if attachesCard { await loadPreview() }
        takeLink(isFinished: true)
        await preparation?.value
        let preview = attachesCard ? self.preview : nil
        let content = Content(accountID: accountID, text: sentText, warning: sentWarning, visibility: visibility, pictures: pictures.map { "\($0.id) \($0.altText)" }, poll: poll, card: preview?.id,
                              language: language, hidesPictures: pictures.isEmpty ? nil : sentHiding, replies: offersReplyRule ? replies : nil, quotes: quoteRules.isEmpty ? nil : quotes)
        // Only the very same content counts as a repetition.
        if attempt?.content != content { attempt = Attempt(content: content) }
        guard let current = attempt else { return }
        do {
            var post = OutgoingPost(text: content.text, warning: content.warning, visibility: content.visibility, key: current.key, recordKey: current.recordKey, isRepetition: current.mayHaveArrived)
            if let known = answered.first?.post {
                let own = answered.first { $0.accountID == account.id }?.post
                if let own, own.reference != .remote { post.parent = own } else { post.parent = try await PostFinder(account: account, session: session).find(known) }
            }
            if let known = quoted.first?.post {
                let own = quoted.first { $0.accountID == account.id }?.post
                let original = if let own, own.reference != .remote { own } else { try await PostFinder(account: account, session: session).find(known) }
                guard original.canQuote else { throw SendProblem.quoteNotAllowed }
                post.quoted = original
            }
            for picture in pictures {
                let altText = picture.altText.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = UploadKey(accountID: account.id, pictureID: picture.id, altText: altText)
                if uploads[key] == nil { uploads[key] = try await sender.upload(picture.data, altText: altText, rules: rules) }
                if let image = uploads[key] { post.images.append(image) }
            }
            post.poll = poll
            (post.language, post.hidesPictures, post.replies, post.quotes) = (content.language, content.hidesPictures, content.replies, content.quotes)
            post.card = preview
            if let preview, let image = preview.image {
                // The card also works without its picture.
                let key = UploadKey(accountID: account.id, pictureID: preview.id, altText: "")
                if uploads[key] == nil { uploads[key] = try? await sender.upload(image, altText: "", rules: rules) }
                post.cardImage = uploads[key]
            }
            let sent = try await sender.send(post)
            composer.lastLanguage = content.language
            // Bluesky may not show the post yet, but its address is known.
            let id = sent?.id ?? (account.service.network == .atProto ? "at://\(account.id.dropFirst("atproto:".count))/app.bsky.feed.post/\(current.recordKey)" : nil)
            composer.awaitSent(id, account)
            if let onSent { onSent(sent) } else { composer.finish(self, sent) }
        } catch {
            problem = error as? SendProblem ?? .notSent(error as? AccountError ?? .noConnection)
            if problem == .unclear { attempt?.mayHaveArrived = true }
            // An uploaded picture may have expired at the service; upload again next time.
            if case .refused = problem { uploads = [:] }
        }
    }
}

extension PostReference {
    var isActivityPub: Bool { if case .atProto = self { false } else { true } }
}

/// Opens the compose window and knows what each service accepts.
@MainActor @Observable
public final class Composer {
    /// What is being written; nil when the window is closed.
    public private(set) var current: ComposeModel? { didSet { if current == nil { forgetShared() } } }
    /// Drafts from the share menu of other apps (A30).
    @ObservationIgnored public var inbox: SharedInbox?
    @ObservationIgnored private var shared: SharedInbox.Item?
    /// Account chosen in the sidebar, suggested for new posts.
    public var preferredAccountID: Account.ID?
    private var known: [Account.ID: ComposeRules] = [:]
    /// Language of the last post, for texts too short to tell. The app stores it.
    public var lastLanguage: String? { didSet { if lastLanguage != oldValue { languageChanged?(lastLanguage) } } }
    @ObservationIgnored public var languageChanged: ((String?) -> Void)?
    @ObservationIgnored var systemLanguage = SpokenLanguage.base(Locale.preferredLanguages.first ?? "en")
    private var lastUsed: Account.ID?

    @ObservationIgnored let accounts: AccountStore
    @ObservationIgnored private let detail: Detail
    @ObservationIgnored private let reactions: Reactions
    @ObservationIgnored var pollDelay = Duration.seconds(1)
    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    @ObservationIgnored private(set) var cardSearch: Task<Void, Never>?
    @ObservationIgnored private(set) var arrival: Task<Void, Never>?

    public init(accounts: AccountStore, detail: Detail, reactions: Reactions) {
        self.accounts = accounts
        self.detail = detail
        self.reactions = reactions
    }

    var isOnline: Bool { reactions.isOnline }

    /// - Parameters:
    ///   - text: already in the draft, for example a mention.
    ///   - accountID: preferred over the one chosen in the sidebar.
    public func startNew(text: String = "", as accountID: Account.ID? = nil) {
        guard current == nil else { return }
        let usable = accounts.accounts.filter { !$0.needsLogin }
        guard let account = [accountID, preferredAccountID, lastUsed].compactMap({ id in usable.first { $0.id == id } }).first ?? usable.first else { return }
        current = ComposeModel(composer: self, accountID: account.id, startingWith: text)
        loadRules(account)
    }

    /// Opens the oldest draft that another app handed over. It waits while something else is being written or no account can post.
    public func openShared() {
        guard current == nil, let item = inbox?.next() else { return }
        startNew(text: item.text)
        guard let current else { return }
        shared = item
        current.askBeforeClosing()
    }

    /// Only now: if the app ends while the draft is open, it comes back.
    private func forgetShared() {
        if let shared { inbox?.remove(shared) }
        shared = nil
    }

    public func reply(to copies: [StreamItem.Copy]) {
        guard current == nil, let account = choices(answering: copies).first(where: { canReply(copies, as: $0) }) else { return }
        current = ComposeModel(composer: self, accountID: account.id, answered: copies)
        loadRules(account)
    }

    // MARK: Quoting and passing on

    public func canQuote(_ copies: [StreamItem.Copy]) -> Bool { isOnline && !quoteChoices(copies).isEmpty }

    /// Accounts that received the post and may quote it first; the others are checked when sending.
    func quoteChoices(_ copies: [StreamItem.Copy]) -> [Account] {
        guard copies.contains(where: \.post.canQuote) else { return [] }
        return reactions.choices(for: copies).filter { account in
            guard account.service != .pixelfed, !account.needsLogin else { return false }
            return copies.first { $0.accountID == account.id }?.post.canQuote ?? (copies[0].post.canRepost)
        }
    }

    public func quote(_ copies: [StreamItem.Copy]) {
        guard current == nil, let account = quoteChoices(copies).first else { return }
        current = ComposeModel(composer: self, accountID: account.id, quoted: copies)
        loadRules(account)
    }

    /// All accounts but the one that wrote it. Only public posts are passed on, even own ones.
    public func forwardChoices(_ post: Post) -> [Account] {
        guard post.canRepost, post.webURL != nil else { return [] }
        let owner = accounts.owner(of: post), hasPicture = owner != nil && post.media.contains { $0.kind == .image }
        return accounts.accounts.filter { account in
            account.id != owner?.id && !account.needsLogin && (account.service != .pixelfed || hasPicture)
        }
    }

    public func forward(_ post: Post, to account: Account) {
        guard current == nil, forwardChoices(post).contains(where: { $0.id == account.id }) else { return }
        current = ComposeModel(composer: self, accountID: account.id, forwarding: Forwarding(post: post, isOwn: accounts.owner(of: post) != nil))
        loadRules(account)
    }

    public func canReply(_ copies: [StreamItem.Copy]) -> Bool {
        isOnline && choices(answering: copies).contains { canReply(copies, as: $0) }
    }

    func canReply(_ copies: [StreamItem.Copy], as account: Account) -> Bool {
        guard !account.needsLogin, let post = copies.first?.post else { return false }
        if let own = copies.first(where: { $0.accountID == account.id })?.post { return own.viewer.canReply }
        // Other servers only find what is public.
        return post.canRepost && post.viewer.canReply
    }

    func choices(answering copies: [StreamItem.Copy]) -> [Account] {
        copies.isEmpty ? accounts.accounts : reactions.choices(for: copies)
    }

    public func close() {
        guard current?.isSending != true else { return }
        current = nil
    }

    func rules(_ account: Account) -> ComposeRules { known[account.id] ?? ComposeRules(account.service) }

    /// Asks the server once while the app runs, and for the settings of the account if they are not known.
    public func loadRules(_ account: Account) {
        let session = accounts.session(for: account), preferences = accounts.preferences
        guard known[account.id] == nil || preferences[account.id] == nil else { return }
        loading = Task {
            async let settings = try? preferences.need(account, session)
            if known[account.id] == nil, let rules = await ComposeRules.load(account, session) { known[account.id] = rules }
            _ = await settings
        }
    }

    /// The same, but waits for the answer.
    func prepareRules(_ account: Account) async {
        loadRules(account)
        await loading?.value
    }

    /// Mastodon makes the card shortly after publishing; until then the post shows only the link.
    fileprivate func awaitSent(_ id: Post.ID?, _ account: Account) {
        let stream = detail.stream, delay = pollDelay
        arrival = Task { await stream.showSent(id, by: account.id, delay: delay) }
    }

    private func awaitCard(_ post: Post, _ account: Account) {
        guard account.service == .mastodon, post.card == nil, post.media.isEmpty, post.quote == nil, case .mastodon(let id) = post.reference,
              post.text.runs.contains(where: { run in run.link != nil && !["@", "#"].contains(String(post.text[run.range].characters.prefix(1))) }) else { return }
        let session = accounts.session(for: account)
        cardSearch = Task {
            for wait in [2, 4, 8] {
                try? await Task.sleep(for: pollDelay * wait)
                guard let answer = try? await session.send(.get(account.server, "/api/v1/statuses/\(id)")), answer.isSuccess,
                      let found = try? JSONDecoder().decode(MastodonStatus.self, from: answer.body),
                      let card = MastodonMapping(host: account.server.host() ?? "").post(found).card else { continue }
                // It may have reached the stream in the meantime.
                detail.stream.update(post.id, for: account.id) { $0.card = card }
                detail.update(post.id, for: account.id) { $0.card = card }
                return
            }
        }
    }

    /// Shows the result as confirmation: the conversation, or the new post.
    func finish(_ model: ComposeModel, _ post: Post?) {
        lastUsed = model.accountID
        current = nil
        if let answered = model.answered.first {
            if case .conversation(let page)? = detail.page, page.conversation.rows.contains(where: { $0.id == answered.post.id }) {
                detail.reload()
            } else {
                detail.open(answered.post, through: answered.accountID, startsOver: true)
            }
        } else if let post {
            detail.open(post, through: model.accountID, startsOver: true)
        }
        if let post, let account = model.account { awaitCard(post, account) }
    }
}
