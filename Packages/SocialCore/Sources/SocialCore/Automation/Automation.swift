import Foundation

public enum AutomationError: Error, Equatable, Sendable {
    case noAccount
    /// Something is still being written in the app.
    case alreadyWriting
    /// The service has no place for a content warning; sending without it would betray the intention.
    case warningNotOffered
    /// With the name of the file, if it has one.
    case unreadablePicture(String?)
    /// The service does not know this choice; sending without it would betray the intention.
    case notOffered(Automation.Choice, Account)
    case nothingToSearch
    /// Why the bell of a person cannot be switched (A29).
    case noBell(Relation.Bell, Account)
    /// Not sent, because the post breaks a rule (A13).
    case blocked(ComposeModel.Blocker)
    case failed(SendProblem)
}

/// Everything that can be asked for from outside the app: Shortcuts now, AppleScript later (A24, D-026).
///
/// Reading asks the services directly and leaves stream, reading position and counters alone.
@MainActor public final class Automation {
    /// A post as one account sees it.
    public struct Found: Sendable, Identifiable {
        public let account: Account
        public internal(set) var post: Post
        public var sharedBy: Author?
        /// When it arrived; for shared posts the time of sharing.
        public let date: Date
        /// Names the account too, because reactions go out through it.
        public var id: String { "\(account.id)|\(post.id)" }

        public init(account: Account, post: Post, sharedBy: Author? = nil, date: Date? = nil) {
            (self.account, self.post, self.sharedBy, self.date) = (account, post, sharedBy, date ?? post.createdAt)
        }
    }

    /// A person as one account sees them.
    public struct FoundPerson: Sendable, Identifiable {
        public let account: Account
        public let person: Author
        /// Enough to ask the service again after the app was started anew.
        public var id: String { "\(account.id)|\(person.id)|\(person.handle)" }
    }

    public struct Picture: Sendable {
        let data: Data
        let description: String
        let name: String?
        public init(data: Data, description: String, name: String? = nil) { (self.data, self.description, self.name) = (data, description, name) }
    }

    public enum Choice: Sendable { case language, hiding, visibility, replies, quotes }

    /// What differs from the settings of the account (A33); nil means as in the account.
    public struct Choices: Sendable {
        public var language: String?
        public var hidesPictures: Bool?
        public var visibility: Visibility?
        public var replies: ReplyRule?
        public var quotes: QuoteRule?
        public init(language: String? = nil, hidesPictures: Bool? = nil, visibility: Visibility? = nil, replies: ReplyRule? = nil, quotes: QuoteRule? = nil) {
            (self.language, self.hidesPictures, self.visibility, self.replies, self.quotes) = (language, hidesPictures, visibility, replies, quotes)
        }
        var needsRules: Bool { language != nil || hidesPictures != nil || visibility != nil || replies != nil || quotes != nil }
    }

    public static let maximumCount = 100

    private let accounts: AccountStore
    private let stream: HomeStream
    private let detail: Detail
    private let composer: Composer
    /// Posts handed out lately, so the next action of a shortcut need not search for them.
    private var known: [String: Found] = [:]
    private var order: [String] = []
    private var people: [FoundPerson.ID: FoundPerson] = [:]

    public init(accounts: AccountStore, stream: HomeStream, detail: Detail, composer: Composer) {
        (self.accounts, self.stream, self.detail, self.composer) = (accounts, stream, detail, composer)
    }

    public var usableAccounts: [Account] { accounts.accounts.filter { !$0.needsLogin } }
    public var allAccounts: [Account] { accounts.accounts }

    // MARK: Reading

    /// Newest first. Accounts that do not answer are left out, unless none does.
    public func posts(of accountID: Account.ID? = nil, count: Int) async throws -> [Found] {
        let count = min(max(count, 1), Self.maximumCount)
        let all = try await collect(accountID) { account, session in
            let feed = HomeFeed(account: account, session: session)
            return try await Self.pages(count) { let page = try await feed.page(after: $0); return (page.entries, page.nextCursor) }
                .map { Found(account: account, post: $0.post, sharedBy: $0.repostedBy, date: $0.date) }
        }
        return newest(all, count)
    }

    private func newest(_ all: [Found], _ count: Int) -> [Found] {
        // The same post through several accounts counts once, like in the stream (A2).
        var seen: Set<Post.ID> = []
        let list = Array(all.sorted { $0.date > $1.date }.filter { seen.insert($0.post.id).inserted }.prefix(count))
        list.forEach(remember)
        return list
    }

    /// Newest first. They do not count as seen by this.
    public func notices(of accountID: Account.ID? = nil, count: Int) async throws -> [(account: Account, notice: Notice)] {
        let count = min(max(count, 1), Self.maximumCount)
        let all = try await collect(accountID) { account, session in
            let source = NoticeSource(account: account, session: session)
            return try await Self.pages(count) { let page = try await source.page(after: $0); return (page.notices, page.nextCursor) }.map { (account: account, notice: $0) }
        }
        let list = Array(all.sorted { $0.notice.date > $1.notice.date }.prefix(count))
        for (account, notice) in list { if let post = notice.post { remember(Found(account: account, post: post, date: post.createdAt)) } }
        return list
    }

    // MARK: Searching

    /// Posts with these words, newest first. Many Mastodon servers find none.
    public func posts(matching text: String, of accountID: Account.ID? = nil, count: Int) async throws -> [Found] {
        try await answers(.text(try Self.question(text)), accountID, count)
    }

    /// The newest posts with a hashtag, written with or without "#".
    public func posts(tagged name: String, of accountID: Account.ID? = nil, count: Int) async throws -> [Found] {
        guard let tag = SearchModel.tag(try Self.question(name)) else { throw AutomationError.nothingToSearch }
        return try await answers(.tag(tag), accountID, count)
    }

    private func answers(_ question: MixedPosts.Question, _ accountID: Account.ID?, _ count: Int) async throws -> [Found] {
        let count = min(max(count, 1), Self.maximumCount)
        return newest(try await collect(accountID) { [transport = accounts.transport] account, session in
            let source = SearchSource(account: account, session: session, transport: transport)
            return try await Self.pages(count) { let page = try await source.posts(question, after: $0); return (page.entries, page.nextCursor) }
                .map { Found(account: account, post: $0.post, date: $0.date) }
        }, count)
    }

    /// The best matches first; somebody with exactly this handle before all others.
    public func people(matching text: String, of accountID: Account.ID? = nil, count: Int) async throws -> [FoundPerson] {
        let text = try Self.question(text), handle = Self.handle(text)
        let all = try await collect(accountID) { [transport = accounts.transport] account, session in try await SearchSource(account: account, session: session, transport: transport).people(text).map { (account.id, $0) } }
        let people = SearchModel.mixed(Dictionary(grouping: all, by: \.0).mapValues { $0.map(\.1) }, accounts.accounts.map(\.id)).compactMap { found in
            accounts.accounts.first { $0.id == found.accountIDs.first }.map { FoundPerson(account: $0, person: found.person) }
        }
        let same = people.filter { $0.person.handle.lowercased() == handle }
        let list = Array((same + people.filter { $0.person.handle.lowercased() != handle }).prefix(min(max(count, 1), Self.maximumCount)))
        if self.people.count > 500 { self.people = [:] }
        for person in list { self.people[person.id] = person }
        return list
    }

    /// For a place that asks for one person: only the exact handle if somebody has it.
    public func candidates(for text: String) async throws -> [FoundPerson] {
        let people = try await people(matching: text, count: 20)
        return people.first.map { $0.person.handle.lowercased() == Self.handle(text) ? [$0] : people } ?? []
    }

    /// Names without "#".
    public func hashtags(matching text: String, of accountID: Account.ID? = nil, count: Int) async throws -> [String] {
        let text = try Self.question(text)
        let all = try await collect(accountID) { [transport = accounts.transport] account, session in try await SearchSource(account: account, session: session, transport: transport).tags(text).map { (account.id, $0) } }
        let names = SearchModel.mixed(Dictionary(grouping: all, by: \.0).mapValues { $0.map(\.1) }, accounts.accounts.map(\.id), first: SearchModel.tag(text))
        return Array(names.prefix(min(max(count, 1), Self.maximumCount)))
    }

    private static func question(_ text: String) throws -> String {
        guard let text = text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty else { throw AutomationError.nothingToSearch }
        return text
    }

    private static func handle(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "@" }.lowercased() }

    // MARK: People

    /// Somebody handed out earlier.
    public func person(_ id: FoundPerson.ID) async throws -> FoundPerson {
        if let person = people[id] { return person }
        let (account, profile) = try await profile(id)
        return FoundPerson(account: account, person: profile.author)
    }

    private func profile(_ id: FoundPerson.ID) async throws -> (Account, Profile) {
        let parts = id.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { throw AccountError.accountNotFound }
        let account = try chosen(parts[0])[0]
        let author = people[id]?.person ?? Author(id: parts[1], name: parts[2], handle: parts[2])
        return (account, try await ProfileSource(account: account, session: accounts.session(for: account)).profile(of: author))
    }

    /// Newest first, without replies.
    public func posts(by id: FoundPerson.ID, count: Int) async throws -> [Found] {
        let count = min(max(count, 1), Self.maximumCount), (account, profile) = try await profile(id)
        return newest(try await collect(account.id) { account, session in
            let source = ProfileSource(account: account, session: session)
            return try await Self.pages(count) { let page = try await source.posts(of: profile, after: $0); return (page.entries, page.nextCursor) }
                .map { Found(account: account, post: $0.post, sharedBy: $0.repostedBy, date: $0.date) }
        }, count)
    }

    /// Doing it twice changes nothing.
    public func setFollow(_ isOn: Bool, _ id: FoundPerson.ID) async throws {
        try await change(id) { source, profile, relation in
            // Somebody who approves followers first has been asked already.
            (isOn ? relation.isFollowing || relation.isRequested : !relation.isFollowing && !relation.isRequested) ? nil : try await source.setFollow(isOn, profile)
        }
    }

    /// The bell (A29). It never follows anybody.
    public func setNotify(_ isOn: Bool, _ id: FoundPerson.ID) async throws {
        try await change(id) { source, profile, relation in
            switch relation.bell {
            case .on where isOn, .off where !isOn: return nil
            case .on, .off: return try await source.setNotify(isOn, profile)
            // Nothing is on that could be turned off.
            case let reason: if isOn { throw AutomationError.noBell(reason, source.account) } else { return nil }
            }
        }
    }

    private func change(_ id: FoundPerson.ID, _ ask: (ProfileSource, Profile, Relation) async throws -> Relation?) async throws {
        let (account, profile) = try await profile(id)
        guard let relation = profile.relation else { throw AccountError.notAllowed }
        guard let new = try await ask(ProfileSource(account: account, session: accounts.session(for: account)), profile, relation) else { return }
        detail.apply(new, to: profile.author.id, for: account.id)
    }

    private nonisolated static func pages<Item: Sendable>(_ count: Int, _ load: (String?) async throws -> ([Item], String?)) async throws -> [Item] {
        var items: [Item] = [], cursor: String?
        // Every page brings 40 or more; the limit only guards against a server that never ends.
        for _ in 0..<5 {
            let (new, next) = try await load(cursor)
            items += new
            if items.count >= count || new.isEmpty || next == nil || next == cursor { break }
            cursor = next
        }
        return items
    }

    private func collect<Item: Sendable>(_ accountID: Account.ID?, _ load: @escaping @Sendable (Account, AccountSession) async throws -> [Item]) async throws -> [Item] {
        let asked = try chosen(accountID).map { ($0, accounts.session(for: $0)) }
        return try await withThrowingTaskGroup(of: Result<[Item], any Error>.self) { group in
            for (account, session) in asked {
                group.addTask { do { return .success(try await load(account, session)) } catch { return .failure(error) } }
            }
            var items: [Item] = [], failure: (any Error)?, hasAnswer = false
            for try await result in group {
                switch result {
                case .success(let new): items += new; hasAnswer = true
                case .failure(let error): failure = failure ?? error
                }
            }
            if !hasAnswer, let failure { throw failure }
            return items
        }
    }

    private func chosen(_ accountID: Account.ID?) throws -> [Account] {
        guard let accountID else {
            guard !accounts.accounts.isEmpty else { throw AutomationError.noAccount }
            guard !usableAccounts.isEmpty else { throw AccountError.loginExpired }
            return usableAccounts
        }
        guard let account = accounts.accounts.first(where: { $0.id == accountID }) else { throw AutomationError.noAccount }
        guard !account.needsLogin else { throw AccountError.loginExpired }
        return [account]
    }

    // MARK: Finding

    /// A post handed out earlier, also after the app was started anew.
    public func post(_ id: Found.ID) async throws -> Found {
        if let found = known[id] { return found }
        return try await search(id)
    }

    private func search(_ id: Found.ID) async throws -> Found {
        guard let cut = id.firstIndex(of: "|") else { throw AccountError.postNotFoundThere }
        let account = try chosen(String(id[..<cut]))[0], postID = String(id[id.index(after: cut)...])
        let reference: PostReference = account.service.network == .atProto ? .atProto(uri: postID, cid: "") : .remote
        let stub = Post(id: postID, reference: reference, author: Author(id: "", name: "", handle: ""), createdAt: .distantPast, text: "", visibility: .everyone)
        let post = try await PostFinder(account: account, session: accounts.session(for: account)).find(stub)
        let found = Found(account: account, post: post, date: post.createdAt)
        remember(found)
        return found
    }

    /// The post behind a web link, through the given account or the first one that finds it.
    public func post(at link: URL, through accountID: Account.ID? = nil) async throws -> Found {
        let network: Network = link.host()?.lowercased() == "bsky.app" ? .atProto : .activityPub
        let asked = try chosen(accountID).filter { $0.service.network == network }
        guard !asked.isEmpty else { throw AccountError.postNotFoundThere }
        var failure: (any Error)?
        for account in asked {
            do {
                let post = try await PostFinder(account: account, session: accounts.session(for: account)).find(link)
                let found = Found(account: account, post: post, date: post.createdAt)
                remember(found)
                return found
            } catch { failure = failure ?? error }
        }
        throw failure ?? AccountError.postNotFoundThere
    }

    private func remember(_ found: Found) {
        if known.updateValue(found, forKey: found.id) == nil { order.append(found.id) }
        while order.count > 500 { known[order.removeFirst()] = nil }
    }

    // MARK: Reacting

    /// Shares or likes, or takes it back. Doing it twice changes nothing.
    public func set(_ reaction: Reaction, _ isOn: Bool, on id: Found.ID) async throws -> Found {
        var found = try await post(id)
        // The state may be old. Mastodon does not mind a second time, ATProto would keep two records.
        if !found.post.reference.isActivityPub || found.post.reference == .remote { found = try await search(id) }
        guard let account = accounts.accounts.first(where: { $0.id == found.account.id }), !account.needsLogin else { throw AccountError.loginExpired }
        if !found.post.reference.isActivityPub, found.post.has(reaction) == isOn { return found }
        if reaction == .repost, isOn, !found.post.canRepost { throw AccountError.notAllowed }
        let uri = try await ReactionSender(account: account, session: accounts.session(for: account)).send(reaction, isOn, found.post)
        found.post.set(reaction, isOn, uri: uri)
        remember(found)
        stream.update(found.post.id, for: account.id) { $0.set(reaction, isOn, uri: uri) }
        detail.update(found.post.id, for: account.id) { $0.set(reaction, isOn, uri: uri) }
        return found
    }

    // MARK: Writing

    /// Checks a post against the rules of the service; nothing is sent yet.
    public func prepare(_ text: String, warning: String? = nil, pictures: [Picture] = [], choices: Choices = Choices(), as accountID: Account.ID) async throws -> ComposeModel {
        let account = try chosen(accountID)[0]
        try await learn(account)
        let model = ComposeModel(composer: composer, accountID: account.id, startingWith: text)
        if let warning = warning?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty {
            guard model.rules.offersWarning else { throw AutomationError.warningNotOffered }
            (model.warning, model.hasWarning) = (warning, true)
        }
        return try finish(model, pictures, choices)
    }

    /// The same for a reply, through the account that received the post.
    public func prepareReply(_ text: String, to id: Found.ID, pictures: [Picture] = [], choices: Choices = Choices()) async throws -> ComposeModel {
        let found = try await post(id), account = try chosen(found.account.id)[0]
        try await learn(account)
        let model = ComposeModel(composer: composer, accountID: account.id, answered: [StreamItem.Copy(accountID: account.id, post: found.post)])
        // Mentions alone say nothing.
        guard let text = text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? (pictures.isEmpty ? nil : "") else { throw AutomationError.blocked(.empty) }
        model.text += text
        return try finish(model, pictures, choices)
    }

    /// What a service accepts and what is set there decide whether a post is possible.
    private func learn(_ account: Account) async throws {
        await composer.prepareRules(account)
        _ = try await accounts.preferences.need(account, accounts.session(for: account))
    }

    private func finish(_ model: ComposeModel, _ pictures: [Picture], _ choices: Choices) throws -> ComposeModel {
        try add(pictures, to: model)
        try apply(choices, to: model)
        if let blocker = model.blocker { throw AutomationError.blocked(blocker) }
        return model
    }

    private func add(_ pictures: [Picture], to model: ComposeModel) throws {
        for picture in pictures {
            guard model.addPicture(picture.data), let id = model.pictures.last?.id else { throw AutomationError.unreadablePicture(picture.name) }
            model.setAltText(picture.description, for: id)
        }
    }

    private func apply(_ choices: Choices, to model: ComposeModel) throws {
        guard let account = model.account else { throw AutomationError.noAccount }
        func need(_ isOffered: Bool, _ choice: Choice) throws { if !isOffered { throw AutomationError.notOffered(choice, account) } }
        if let language = choices.language {
            try need(model.offersLanguage, .language)
            model.language = language
        }
        if let hides = choices.hidesPictures {
            try need(model.rules.offersWarning, .hiding)
            model.hidesPictures = hides
        }
        if let visibility = choices.visibility {
            try need(model.visibilities.contains(visibility), .visibility)
            model.visibility = visibility
        }
        if let replies = choices.replies {
            try need(model.offersReplyRule, .replies)
            model.replies = replies
        }
        // Nobody can quote a post for followers anyway, so asking for that is fine.
        if let quotes = choices.quotes, !(quotes == .nobody && model.cannotBeQuoted) {
            try need(model.quoteRules.contains(quotes), .quotes)
            model.quotes = quotes
        }
    }

    /// Sends once and never repeats by itself.
    /// - Returns: the new post; nil if it was sent, but the service did not show it yet.
    public func send(_ model: ComposeModel) async throws -> Found? {
        var sent: Post?, isSent = false
        model.onSent = { (sent, isSent) = ($0, true) }
        await model.send()
        guard isSent else {
            if let problem = model.problem { throw AutomationError.failed(problem) }
            throw AutomationError.blocked(model.blocker ?? .empty)
        }
        guard let sent, let account = accounts.accounts.first(where: { $0.id == model.accountID }) else { return nil }
        let found = Found(account: account, post: sent, date: sent.createdAt)
        remember(found)
        return found
    }

    /// Opens the compose window with this content; sending happens there.
    public func openDraft(_ text: String, pictures: [Picture] = [], choices: Choices = Choices(), as accountID: Account.ID? = nil) async throws {
        guard composer.current == nil else { throw AutomationError.alreadyWriting }
        _ = try chosen(accountID)
        composer.startNew(text: text, as: accountID)
        guard let model = composer.current, let account = model.account else { return }
        do {
            try add(pictures, to: model)
            if choices.needsRules {
                try await learn(account)
                try apply(choices, to: model)
            }
        } catch {
            // Half a draft would look complete.
            if composer.current === model { composer.close() }
            throw error
        }
    }
}
