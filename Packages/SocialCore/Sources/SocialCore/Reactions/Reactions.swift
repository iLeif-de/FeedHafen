import Foundation
import Network
import Observation

public enum Reaction: Sendable, Hashable, CaseIterable { case like, repost }

extension Post {
    public func has(_ reaction: Reaction) -> Bool { reaction == .like ? viewer.isLiked : viewer.isReposted }

    /// Followers-only posts must not be spread; services refuse it anyway.
    public var canRepost: Bool { visibility <= .unlisted }

    func uri(of reaction: Reaction) -> String? { reaction == .like ? viewer.likeURI : viewer.repostURI }

    /// Changes state and counter together; doing it twice changes nothing.
    mutating func set(_ reaction: Reaction, _ isOn: Bool, uri: String?) {
        let step = has(reaction) == isOn ? 0 : isOn ? 1 : -1
        count(reaction, step)
        switch reaction {
        case .like: (viewer.isLiked, viewer.likeURI) = (isOn, uri)
        case .repost: (viewer.isReposted, viewer.repostURI) = (isOn, uri)
        }
    }

    mutating func count(_ reaction: Reaction, _ step: Int) {
        switch reaction {
        case .like: counts.likes = max(0, counts.likes + step)
        case .repost: counts.reposts = max(0, counts.reposts + step)
        }
    }
}

/// Shares and likes posts, and takes both back (A5).
@MainActor @Observable
public final class Reactions {
    private struct Key: Hashable { let accountID: Account.ID, postID: Post.ID, reaction: Reaction }

    /// Why the last reaction failed; the display has already gone back.
    public var failure: AccountError?
    public private(set) var isOnline = true
    private var running: Set<Key> = []
    private var voting: Set<Post.ID> = []

    private struct Place: Hashable { let accountID: Account.ID, postID: Post.ID }
    /// Posts found on the servers of accounts they did not arrive through, until the app quits.
    private var elsewhere: [Place: Post] = [:]

    @ObservationIgnored private let accounts: AccountStore
    @ObservationIgnored private let stream: HomeStream
    @ObservationIgnored private let detail: Detail
    @ObservationIgnored private let monitor = NWPathMonitor()

    public init(accounts: AccountStore, stream: HomeStream, detail: Detail, watchesNetwork: Bool = true) {
        self.accounts = accounts
        self.stream = stream
        self.detail = detail
        guard watchesNetwork else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in self?.isOnline = isOnline }
        }
        monitor.start(queue: .main)
    }

    deinit { monitor.cancel() }

    public func canReact(_ reaction: Reaction, to copy: StreamItem.Copy) -> Bool {
        guard isOnline, let account = account(copy), !account.needsLogin else { return false }
        return reaction == .like || copy.post.canRepost || copy.post.viewer.isReposted
    }

    /// Shows the change at once and takes it back if the service refuses.
    public func toggle(_ reaction: Reaction, on copy: StreamItem.Copy) async {
        guard canReact(reaction, to: copy), let account = account(copy) else { return }
        // Its number is unknown; find the post first.
        if copy.post.reference == .remote { return await toggle(reaction, on: [copy], as: account) }
        let key = Key(accountID: account.id, postID: copy.post.id, reaction: reaction)
        // A quick second click must not send the opposite while the first is on its way.
        guard running.insert(key).inserted else { return }
        defer { running.remove(key) }

        let turnOn = !copy.post.has(reaction), oldURI = copy.post.uri(of: reaction)
        func show(_ isOn: Bool, _ uri: String?) {
            stream.update(copy.post.id, for: account.id) { $0.set(reaction, isOn, uri: uri) }
            detail.update(copy.post.id, for: account.id) { $0.set(reaction, isOn, uri: uri) }
            elsewhere[Place(accountID: account.id, postID: copy.post.id)]?.set(reaction, isOn, uri: uri)
        }
        show(turnOn, nil)
        do {
            let uri = try await ReactionSender(account: account, session: accounts.session(for: account)).send(reaction, turnOn, copy.post)
            show(turnOn, uri)
        } catch {
            show(!turnOn, oldURI)
            guard !(error is CancellationError) else { return }
            failure = error as? AccountError ?? .noConnection
            if failure == .postDeleted { detail.postDeleted(copy.post.id) }
        }
    }

    // MARK: Choosing the account (A5)

    /// Accounts that can react: those that received the post first, then the others of the same network.
    public func choices(for copies: [StreamItem.Copy]) -> [Account] {
        let receiving = copies.compactMap(account)
        guard let network = receiving.first?.service.network else { return [] }
        return receiving + accounts.accounts.filter { other in other.service.network == network && !receiving.contains { $0.id == other.id } }
    }

    public func has(_ reaction: Reaction, _ copies: [StreamItem.Copy], as account: Account) -> Bool {
        copy(copies, account)?.post.has(reaction) == true
    }

    public func canReact(_ reaction: Reaction, to copies: [StreamItem.Copy], as account: Account) -> Bool {
        if let copy = copy(copies, account) { return canReact(reaction, to: copy) }
        // Other servers only find what is public.
        guard let post = copies.first?.post, post.canRepost else { return false }
        return isOnline && !account.needsLogin
    }

    /// The one a plain click uses: takes an own reaction back, otherwise acts through the account that brought the post.
    public func standard(_ reaction: Reaction, _ copies: [StreamItem.Copy]) -> StreamItem.Copy? {
        copies.first { $0.post.has(reaction) } ?? copies.first { canReact(reaction, to: $0) } ?? copies.first
    }

    public func toggle(_ reaction: Reaction, on copies: [StreamItem.Copy], as account: Account) async {
        guard canReact(reaction, to: copies, as: account), let post = copies.first?.post else { return }
        if let copy = copies.first(where: { $0.accountID == account.id && $0.post.reference != .remote }) { return await toggle(reaction, on: copy) }

        let place = Place(accountID: account.id, postID: post.id)
        let key = Key(accountID: account.id, postID: post.id, reaction: reaction)
        if elsewhere[place] == nil {
            guard running.insert(key).inserted else { return }
            defer { running.remove(key) }
            do {
                let found = try await PostFinder(account: account, session: accounts.session(for: account)).find(post)
                elsewhere[place] = found
                // From now on a page of this account can use the real post.
                detail.update(post.id, for: account.id) { $0 = found }
                // Already done earlier: show it, but do not take it back by surprise.
                if found.has(reaction) { return }
            } catch {
                if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
                return
            }
            running.remove(key)
        }
        guard let known = elsewhere[place] else { return }
        await toggle(reaction, on: .init(accountID: account.id, post: known))
        guard let now = elsewhere[place]?.has(reaction), now != known.has(reaction) else { return }
        // The shown number belongs to the receiving accounts, their own state stays.
        for copy in copies where copy.accountID != account.id {
            let change: (inout Post) -> Void = { $0.count(reaction, now ? 1 : -1) }
            stream.update(post.id, for: copy.accountID, change)
            detail.update(post.id, for: copy.accountID, change)
        }
    }

    private func copy(_ copies: [StreamItem.Copy], _ account: Account) -> StreamItem.Copy? {
        copies.first { $0.accountID == account.id }
            ?? copies.first.flatMap { elsewhere[Place(accountID: account.id, postID: $0.post.id)] }.map { .init(accountID: account.id, post: $0) }
    }

    // MARK: Polls

    public func canVote(on copy: StreamItem.Copy) -> Bool {
        guard isOnline, let account = account(copy), !account.needsLogin, let poll = copy.post.poll else { return false }
        return !poll.isOver && !poll.hasVoted
    }

    /// Votes once; services do not let anybody take a vote back.
    public func vote(_ choices: Set<Int>, on copy: StreamItem.Copy) async {
        guard canVote(on: copy), let account = account(copy), let shown = copy.post.poll, !choices.isEmpty,
              choices.isSubset(of: shown.options.indices), shown.allowsSeveral || choices.count == 1, voting.insert(copy.post.id).inserted else { return }
        defer { voting.remove(copy.post.id) }
        do {
            let session = accounts.session(for: account)
            var poll = shown
            if copy.post.reference == .remote {
                // The number of the poll belongs to another server.
                let found = try await PostFinder(account: account, session: session).find(copy.post)
                detail.update(copy.post.id, for: account.id) { $0 = found }
                guard let own = found.poll, own.options.map(\.title) == shown.options.map(\.title) else { throw AccountError.postNotFoundThere }
                if own.hasVoted { return }
                poll = own
            }
            let answer = try await session.send(.post(account.server, "/api/v1/polls/\(try ConversationSource.number(poll.id))/votes", ["choices": choices.sorted()]))
            if answer.status == 404 { throw AccountError.postDeleted }
            try answer.check(refused: .notAllowed)
            guard let result = try? JSONDecoder().decode(MastodonPoll.self, from: answer.body).poll else { throw AccountError.unsupportedServer }
            stream.update(copy.post.id, for: account.id) { $0.poll = result }
            detail.update(copy.post.id, for: account.id) { $0.poll = result }
        } catch {
            if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
        }
    }

    // MARK: Deleting own posts

    public func canDelete(_ copies: [StreamItem.Copy]) -> Bool {
        guard isOnline, let post = copies.first?.post, let owner = accounts.owner(of: post) else { return false }
        return !owner.needsLogin
    }

    /// Deletes at the service first; only then it disappears here.
    public func delete(_ copies: [StreamItem.Copy]) async {
        guard canDelete(copies), let post = copies.first?.post, let owner = accounts.owner(of: post) else { return }
        let session = accounts.session(for: owner)
        do {
            var own = copies.first { $0.accountID == owner.id }?.post ?? post
            // Numbers from other accounts could belong to a different post on this server.
            if own.reference.isActivityPub, own.reference == .remote || !copies.contains(where: { $0.accountID == owner.id }) {
                own = try await PostFinder(account: owner, session: session).find(post)
            }
            guard accounts.owner(of: own)?.id == owner.id else { throw AccountError.notAllowed }
            switch own.reference {
            case .remote: throw AccountError.postNotFoundThere
            case .mastodon(let id):
                let answer = try await session.send(.delete(owner.server, "/api/v1/statuses/\(try ConversationSource.number(id))"))
                // Already gone is fine too.
                if answer.status != 404 && answer.status != 410 { try answer.check(refused: .notAllowed) }
            case .atProto(let uri, _):
                try await ATProtoRecords(account: owner, session: session).delete(uri, from: "app.bsky.feed.post")
            }
            detail.postDeleted(post.id)
        } catch {
            if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
        }
    }

    /// Finds out whether the account follows somebody, before asking what to do.
    public func person(_ author: Author, through accountIDs: [Account.ID]) async -> ProfileModel? {
        guard isOnline, let model = detail.personModel(author, through: accountIDs) else { return nil }
        do {
            try await model.loadPerson()
            return model
        } catch {
            if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
            return nil
        }
    }

    /// Follows or unfollows with the account through which the profile was opened (A11).
    public func setFollow(_ isOn: Bool, on model: ProfileModel) async {
        await change(model) { try await $0.setFollow(isOn, $1) }
    }

    /// Turns the bell for new posts on or off (A29).
    public func setNotify(_ isOn: Bool, on model: ProfileModel) async {
        await change(model) { try await $0.setNotify(isOn, $1) }
    }

    /// Only what the service accepted shows.
    private func change(_ model: ProfileModel, _ ask: (ProfileSource, Profile) async throws -> Relation) async {
        guard isOnline, !model.isChangingFollow, let source = model.source, let profile = model.profile, !profile.isOwn else { return }
        model.isChangingFollow = true
        defer { model.isChangingFollow = false }
        do {
            let relation = try await ask(source, profile)
            model.apply(relation)
            detail.apply(relation, to: profile.author.id, for: model.accountID, except: model)
        } catch {
            if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
        }
    }

    /// Mutes or blocks, or takes it back (A27). Only what the service accepted shows here.
    public func set(_ restriction: Restriction, _ isOn: Bool, on model: ProfileModel) async {
        guard isOnline, !model.isChangingFollow, let source = model.source, let profile = model.profile, !profile.isOwn else { return }
        guard source.account.canRestrict else { failure = .newRightsNeeded; return }
        model.isChangingFollow = true
        defer { model.isChangingFollow = false }
        do {
            let relation = try await source.set(restriction, isOn, profile)
            model.apply(relation)
            detail.apply(relation, to: profile.author.id, for: model.accountID, except: model)
            if isOn { detail.hide(profile.author.id, from: model.accountID) }
        } catch {
            if !(error is CancellationError) { failure = error as? AccountError ?? .noConnection }
        }
    }

    private func account(_ copy: StreamItem.Copy) -> Account? { accounts.accounts.first { $0.id == copy.accountID } }
}

struct ReactionSender: Sendable {
    let account: Account
    let session: AccountSession

    /// - Returns: ATProto: address of the new record, needed to take the reaction back.
    func send(_ reaction: Reaction, _ turnOn: Bool, _ post: Post) async throws -> String? {
        switch post.reference {
        case .remote: throw AccountError.postNotFoundThere
        case .mastodon(let id):
            let action = switch (reaction, turnOn) {
            case (.like, true): "favourite"
            case (.like, false): "unfavourite"
            case (.repost, true): "reblog"
            case (.repost, false): "unreblog"
            }
            let answer = try await session.send(.post(account.server, "/api/v1/statuses/\(try ConversationSource.number(id))/\(action)"))
            if answer.status == 404 || answer.status == 410 { throw AccountError.postDeleted }
            try answer.check(refused: .notAllowed)
            return nil
        case .atProto(let uri, let cid):
            let records = ATProtoRecords(account: account, session: session)
            let collection = reaction == .like ? "app.bsky.feed.like" : "app.bsky.feed.repost"
            if turnOn { return try await records.create(collection, subject: ATProtoRecords.PostSubject(uri: uri, cid: cid)) }
            try await records.delete(post.uri(of: reaction), from: collection)
            return nil
        }
    }
}
