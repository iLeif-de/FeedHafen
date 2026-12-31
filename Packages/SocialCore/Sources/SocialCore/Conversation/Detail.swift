import Foundation
import Observation

/// The right column: a stack of pages with a way back.
@MainActor @Observable
public final class Detail {
    public enum Page: Identifiable, Hashable {
        case conversation(ConversationModel), profile(ProfileModel), people(PeopleModel), tag(BrowseModel), foundTag(MixedPosts)

        public nonisolated var id: ObjectIdentifier {
            switch self {
            case .conversation(let model): ObjectIdentifier(model)
            case .profile(let model): ObjectIdentifier(model)
            case .people(let model): ObjectIdentifier(model)
            case .tag(let model): ObjectIdentifier(model)
            case .foundTag(let model): ObjectIdentifier(model)
            }
        }

        public nonisolated static func == (a: Page, b: Page) -> Bool { a.id == b.id }
        public nonisolated func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    public private(set) var pages: [Page] = []
    /// Narrow windows have one stack per tab; these wait while another one is shown (A19).
    private var waiting: [String: [Page]] = [:]
    private var shownStack: String?
    /// Other timelines in the middle column; they show the same reactions.
    public let browser: Browser
    public let notices: Notices
    public let search: SearchModel
    public let folders: Folders
    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored let stream: HomeStream

    /// - Parameters:
    ///   - noticesFile: notifications kept for reading offline.
    ///   - foldersFile: nil forgets the folders with the app.
    ///   - shared: what the devices have in common; nil keeps the folders on this one.
    public init(accounts: AccountStore, stream: HomeStream, noticesFile: URL? = nil, foldersFile: URL? = nil, shared: (any SharedStorage)? = nil) {
        self.accounts = accounts
        self.stream = stream
        browser = Browser(accounts: accounts)
        search = SearchModel(accounts: accounts)
        folders = Folders(accounts: accounts, file: foldersFile, shared: shared)
        notices = Notices(accounts: accounts, file: noticesFile)
    }

    public var page: Page? { pages.last }
    public var canGoBack: Bool { pages.count > 1 }

    /// The post chosen in the stream, also while looking deeper.
    public var rootPostID: Post.ID? {
        if case .conversation(let model)? = pages.first { model.target.post.id } else { nil }
    }

    public var isLoading: Bool {
        switch page {
        case .conversation(let model): model.isLoading
        case .profile(let model): model.isLoading
        case .people(let model): model.isLoading
        case .tag(let model): model.isLoading
        case .foundTag(let model): model.isLoading
        case nil: false
        }
    }

    // MARK: Opening

    /// - Parameter startsOver: true from the middle column, false from inside the right one.
    public func open(_ item: StreamItem, startsOver: Bool = true) {
        if startsOver {
            guard item.id != rootPostID || canGoBack else { return }
            closeAll()
        }
        push(ConversationModel.Target(post: item.entry.post, copies: item.copies, sharer: item.entry.repostedBy))
    }

    /// - Parameter startsOver: true from the middle column, false from inside the right one.
    public func open(_ post: Post, through accountID: Account.ID, sharer: Author? = nil, startsOver: Bool = false) {
        if startsOver {
            guard post.id != rootPostID || canGoBack else { return }
            closeAll()
        }
        if case .conversation(let model)? = page, model.target.post.id == post.id { return }
        push(ConversationModel.Target(post: post, copies: [.init(accountID: accountID, post: post)], sharer: sharer))
    }

    /// The post inside another one.
    /// - Parameter copies: the outer post; numbers of the quoted one are valid for one account only.
    public func openQuoted(in copies: [StreamItem.Copy], startsOver: Bool) {
        let quoted = copies.compactMap { copy in
            if case .post(let post)? = copy.post.quote { StreamItem.Copy(accountID: copy.accountID, post: post.partial) } else { nil }
        }
        guard let post = quoted.first?.post else { return }
        if startsOver {
            guard post.id != rootPostID || canGoBack else { return }
            closeAll()
        }
        if case .conversation(let model)? = page, model.target.post.id == post.id { return }
        push(ConversationModel.Target(post: post, copies: quoted, isPartial: true))
    }

    /// - Parameter startsOver: true from the stream, false from inside the right column.
    public func openProfile(_ author: Author, through accountIDs: [Account.ID], startsOver: Bool) {
        guard let account = usableAccount(accountIDs) else { return }
        if startsOver { closeAll() }
        if case .profile(let model)? = page, model.author.id == author.id { return }
        let model = ProfileModel(author: author, accountID: account.id, accounts: accounts)
        pages.append(.profile(model))
        model.load()
    }

    func personModel(_ author: Author, through accountIDs: [Account.ID]) -> ProfileModel? {
        usableAccount(accountIDs).map { ProfileModel(author: author, accountID: $0.id, accounts: accounts) }
    }

    /// Open pages of a person show that they are followed now.
    func apply(_ relation: Relation, to author: Author.ID, for accountID: Account.ID, except changed: ProfileModel? = nil) {
        for case .profile(let model) in allPages where model !== changed && model.accountID == accountID && model.author.id == author { model.apply(relation) }
    }

    public func openOwnProfile(_ account: Account) {
        let id = switch account.service.network {
        case .activityPub: account.handle.lowercased()
        case .atProto: String(account.id.dropFirst("atproto:".count))
        }
        openProfile(Author(id: id, name: account.name, handle: account.handle, avatarURL: account.avatarURL), through: [account.id], startsOver: true)
    }

    public func openPeople(_ kind: PeopleKind, through accountIDs: [Account.ID], startsOver: Bool = false) {
        guard let accountID = usableAccount(accountIDs)?.id else { return }
        if startsOver { closeAll() }
        let model = PeopleModel(kind: kind, accountID: accountID, accounts: accounts)
        pages.append(.people(model))
        model.loadMore()
    }

    /// Newest posts with this hashtag, as the account through which it was seen finds them (A23).
    public func openTag(_ name: String, through accountIDs: [Account.ID], startsOver: Bool) {
        guard let accountID = usableAccount(accountIDs)?.id else { return }
        if startsOver { closeAll() }
        if case .tag(let model)? = page, model.accountID == accountID, case .tag(let open) = model.timeline, open.lowercased() == name.lowercased() { return }
        let model = BrowseModel(.tag(name), accountID: accountID, accounts: accounts)
        pages.append(.tag(model))
        model.reload()
    }

    /// Newest posts with a hashtag from the search, through all accounts it asked (A25).
    public func openFoundTag(_ name: String) {
        guard !search.accountIDs.isEmpty else { return }
        closeAll()
        let model = MixedPosts(.tag(name), accountIDs: search.accountIDs, accounts: accounts)
        pages.append(.foundTag(model))
        model.reload()
    }

    /// Shows the pages of another tab. The first call names the pages that are already open.
    public func show(_ stack: String) {
        guard stack != shownStack else { return }
        if let shownStack { (waiting[shownStack], pages) = (pages, waiting.removeValue(forKey: stack) ?? []) }
        shownStack = stack
    }

    public func pages(in stack: String) -> [Page] { stack == shownStack ? pages : waiting[stack] ?? [] }

    /// Leaves all pages above the first ones.
    public func goBack(to count: Int, in stack: String) {
        let open = pages(in: stack)
        guard count >= 0, count < open.count else { return }
        open[count...].forEach(cancel)
        if stack == shownStack { pages.removeSubrange(count...) } else { waiting[stack] = Array(open[..<count]) }
    }

    private var allPages: [Page] { pages + waiting.values.joined() }

    public func goBack() {
        guard canGoBack else { return }
        cancel(pages.removeLast())
    }

    public func reload() {
        switch page {
        case .conversation(let model): model.load()
        case .profile(let model): model.load()
        case .people(let model): model.reload()
        case .tag(let model): model.reload()
        case .foundTag(let model): model.reload()
        case nil: break
        }
    }

    private func push(_ target: ConversationModel.Target) {
        guard usableAccount(target.copies.map(\.accountID)) != nil else { return }
        let model = ConversationModel(target: target, accounts: accounts) { [weak self] ids in self?.usableAccount(ids) } onDeleted: { [weak self] in self?.postDeleted($0) }
        pages.append(.conversation(model))
        model.load()
    }

    /// Prefers an account that is signed in; a post may have arrived through several.
    private func usableAccount(_ ids: [Account.ID]) -> Account? {
        let known = ids.compactMap { id in accounts.accounts.first { $0.id == id } }
        return known.first { !$0.needsLogin && stream.problems[$0.id] == nil } ?? known.first
    }

    // MARK: Changes from outside

    /// Closes pages whose account is gone.
    public func accountsChanged() {
        browser.accountsChanged()
        notices.accountsChanged()
        search.accountsChanged()
        let ids = Set(accounts.accounts.map(\.id))
        removeUnusable(&pages, ids)
        for stack in waiting.keys { removeUnusable(&waiting[stack, default: []], ids) }
    }

    private func removeUnusable(_ pages: inout [Page], _ ids: Set<Account.ID>) {
        pages.removeAll { page in
            let isUsable = switch page {
            case .conversation(let model): model.target.copies.contains { ids.contains($0.accountID) }
            case .profile(let model): ids.contains(model.accountID)
            case .people(let model): ids.contains(model.accountID)
            case .tag(let model): ids.contains(model.accountID)
            case .foundTag(let model): model.keepOnly(ids)
            }
            if !isUsable { cancel(page) }
            return !isUsable
        }
    }

    /// Shows a reaction of one account on every page.
    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        browser.update(id, for: accountID, change)
        notices.update(id, for: accountID, change)
        search.update(id, for: accountID, change)
        folders.update(id, for: accountID, change)
        for page in allPages {
            switch page {
            case .conversation(let model): model.update(id, for: accountID, change)
            case .profile(let model): if model.accountID == accountID { model.update(id, change) }
            case .tag(let model): if model.accountID == accountID { model.update(id, change) }
            case .foundTag(let model): model.update(id, for: accountID, change)
            case .people: break
            }
        }
    }

    /// The service said that this post no longer exists (A8).
    func postDeleted(_ id: Post.ID) {
        stream.postDeleted(id)
        browser.postDeleted(id)
        notices.postDeleted(id)
        search.postDeleted(id)
        folders.postDeleted(id)
        for page in allPages {
            switch page {
            case .conversation(let model): model.postDeleted(id)
            case .profile(let model): model.postDeleted(id)
            case .tag(let model): model.postDeleted(id)
            case .foundTag(let model): model.postDeleted(id)
            case .people: break
            }
        }
    }

    /// Somebody was muted or blocked: the lists of this account no longer show them. Open pages stay as they are.
    func hide(_ person: Author.ID, from accountID: Account.ID) {
        stream.hide(person, from: accountID)
        browser.hide(person, from: accountID)
        notices.hide(person, from: accountID)
        search.hide(person, from: accountID)
        folders.hide(person, from: accountID)
    }

    private func closeAll() {
        pages.forEach(cancel)
        pages = []
    }

    private func cancel(_ page: Page) {
        switch page {
        case .conversation(let model): model.cancel()
        case .profile(let model): model.cancel()
        case .people(let model): model.cancel()
        case .tag(let model): model.cancel()
        case .foundTag(let model): model.cancel()
        }
    }
}
