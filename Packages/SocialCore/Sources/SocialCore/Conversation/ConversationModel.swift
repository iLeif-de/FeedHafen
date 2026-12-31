import Foundation
import Observation

/// A conversation page in the right column (A4).
@MainActor @Observable
public final class ConversationModel {
    /// A post and the accounts through which it can be opened.
    public struct Target: Equatable, Sendable {
        public internal(set) var post: Post
        public internal(set) var copies: [StreamItem.Copy]
        public var sharer: Author?
        /// Known only from a quote. Nothing is shown until the service has sent the whole post.
        var isPartial = false
    }

    public private(set) var target: Target
    /// Until everything is loaded, only the opened post.
    public private(set) var conversation: Conversation
    public private(set) var isLoading = false
    public private(set) var problem: AccountError?
    /// Account that loaded the conversation; its posts are valid for this account only.
    public private(set) var accountID: Account.ID

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private let choose: ([Account.ID]) -> Account?
    @ObservationIgnored private let onDeleted: (Post.ID) -> Void
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Tells whether an answer is still wanted.
    @ObservationIgnored private var generation = 0

    init(target: Target, accounts: AccountStore, choose: @escaping ([Account.ID]) -> Account?, onDeleted: @escaping (Post.ID) -> Void) {
        self.target = target
        self.accounts = accounts
        self.choose = choose
        self.onDeleted = onDeleted
        accountID = target.copies.first?.accountID ?? ""
        conversation = Conversation(focusID: target.post.id, rows: target.isPartial ? [] : [Conversation.row(target.post, 0)])
    }

    func load() {
        guard let account = choose(target.copies.map(\.accountID)), let copy = target.copies.first(where: { $0.accountID == account.id }) else { return }
        cancel()
        let current = generation
        problem = nil
        // Numbers of other posts are valid for one account only.
        if !target.isPartial, accountID != account.id || conversation.rows.count == 1 {
            conversation = Conversation(focusID: copy.post.id, rows: [Conversation.row(copy.post, 0)])
        }
        accountID = account.id
        isLoading = true
        let source = ConversationSource(account: account, session: accounts.session(for: account), transport: accounts.transport)
        let isPartial = target.isPartial
        loading = Task {
            let result: Result<ConversationSource.Loaded, any Error>
            do { result = .success(try await source.load(copy.post, isPartial: isPartial)) } catch { result = .failure(error) }
            guard generation == current else { return }
            switch result {
            case .success(let answer):
                let loaded = answer.conversation
                conversation = loaded
                // The answer is fresher than the stream.
                if case .post(let fresh)? = loaded.rows.first(where: { $0.id == loaded.focusID })?.content {
                    if isPartial {
                        // Other accounts know no more than the quote; reactions look the post up for them.
                        target = Target(post: fresh, copies: [.init(accountID: account.id, post: fresh)])
                    } else {
                        update(fresh.id, for: account.id) { $0 = fresh }
                    }
                }
                // Shown already; replies known only to the origin server follow.
                let full = await source.complete(answer)
                guard generation == current else { return }
                isLoading = false
                if let full { extend(with: full) }
            case .failure(let error):
                isLoading = false
                problem = error as? AccountError ?? .noConnection
                if problem == .postDeleted {
                    if isPartial { conversation.rows = [.init(id: target.post.id, content: .missing, depth: 0)] }
                    onDeleted(target.post.id)
                }
            }
        }
    }

    /// Keeps what changed since the first answer, such as reactions.
    private func extend(with full: Conversation) {
        let shown = Dictionary(conversation.rows.map { ($0.id, $0.content) }) { first, _ in first }
        var full = full
        for index in full.rows.indices { if let content = shown[full.rows[index].id] { full.rows[index].content = content } }
        conversation = full
    }

    func cancel() {
        loading?.cancel()
        generation += 1
        isLoading = false
    }

    /// Shows a reaction of one account.
    func update(_ id: Post.ID, for accountID: Account.ID, _ change: (inout Post) -> Void) {
        if target.post.id == id {
            for index in target.copies.indices where target.copies[index].accountID == accountID { change(&target.copies[index].post) }
        }
        guard accountID == self.accountID else { return }
        for index in conversation.rows.indices {
            guard case .post(var post) = conversation.rows[index].content, post.id == id else { continue }
            change(&post)
            conversation.rows[index].content = .post(post)
        }
    }

    func postDeleted(_ id: Post.ID) {
        for index in conversation.rows.indices where conversation.rows[index].id == id { conversation.rows[index].content = .missing }
    }

    /// For tests: waits for the running request.
    func finishLoading() async { await loading?.value }
}
