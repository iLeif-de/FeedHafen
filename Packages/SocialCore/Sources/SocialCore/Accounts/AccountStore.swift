import Foundation
import Observation

/// The list of accounts and everything that changes it (A1).
@MainActor @Observable
public final class AccountStore {
    public private(set) var accounts: [Account] = []
    @ObservationIgnored private var sessions: [Account.ID: AccountSession] = [:]
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let credentials: any CredentialStore
    /// Without credentials; used directly only for public requests to other servers.
    @ObservationIgnored let transport: any HTTPTransport

    /// Known from another device, but the sign-in has not arrived from the iCloud keychain yet (A20).
    public private(set) var waiting: [Account] = []
    /// Signed in before the sync existed; the other devices learn about them with the next sign-in.
    public private(set) var onlyHere: Set<Account.ID> = []
    @ObservationIgnored private let shared: (any SharedStorage)?
    /// What the service refused since the start; anything else is worth another try.
    @ObservationIgnored private var rejected: [Account.ID: Credentials] = [:]
    @ObservationIgnored private var retry: Task<Void, Never>?
    public var isSyncing: Bool { shared != nil }

    public static let callbackScheme = MastodonLogin.callbackScheme
    /// Where people create and withdraw app passwords, for accounts on other hosts as well (D-038).
    public nonisolated static let appPasswordPage = URL(string: "https://bsky.app/settings/app-passwords")!

    @ObservationIgnored public let cards: CardMaker
    /// What is set at the services for each account (A33).
    @ObservationIgnored public let preferences: KnownPreferences

    /// - Parameters:
    ///   - file: list of accounts, without secrets.
    ///   - shared: what the devices have in common; nil keeps this device on its own.
    ///   - cardsFile: link cards the app made itself; nil forgets them.
    ///   - preferencesFile: settings of the accounts as last read; nil forgets them.
    public init(file: URL, credentials: any CredentialStore, transport: any HTTPTransport, shared: (any SharedStorage)? = nil, cardsFile: URL? = nil, preferencesFile: URL? = nil) {
        preferences = KnownPreferences(file: preferencesFile)
        cards = CardMaker(transport: transport, file: cardsFile)
        self.file = file
        self.credentials = credentials
        self.transport = transport
        self.shared = shared
        defer {
            sync()
            shared?.onChange { [weak self] in self?.sync() }
        }
        guard let data = try? Data(contentsOf: file) else { return }
        if let stored = try? JSONDecoder().decode([Account].self, from: data) {
            accounts = stored
        } else {
            // Keep an unreadable list for inspection instead of overwriting it.
            let copy = file.appendingPathExtension("broken")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.moveItem(at: file, to: copy)
        }
    }

    // MARK: Signing in

    public func beginBrowserLogin(server: String) async throws -> PendingLogin {
        let host = try MastodonLogin.server(from: server).host()
        let isKnown = accounts.contains { $0.server.host() == host }
        return try await MastodonLogin(transport: transport).begin(server: server, askForAccount: isKnown)
    }

    /// - Parameter renewing: the account to sign in again; another one is refused.
    @discardableResult
    public func finishBrowserLogin(_ pending: PendingLogin, callback: URL, renewing: Account? = nil) async throws -> Account {
        let (account, secret) = try await MastodonLogin(transport: transport).finish(pending, callback: callback)
        return try await add(account, secret, renewing: renewing)
    }

    @discardableResult
    public func login(handle: String, appPassword: String, renewing: Account? = nil) async throws -> Account {
        let (account, secret) = try await ATProtoLogin(transport: transport).signIn(handle: handle, password: appPassword)
        return try await add(account, secret, renewing: renewing)
    }

    private func add(_ account: Account, _ secret: Credentials, renewing: Account?) async throws -> Account {
        do {
            if let renewing, renewing.id != account.id { throw AccountError.differentAccount }
            await sessions.removeValue(forKey: account.id)?.close()
            let previous = try credentials.read(account.id)
            try credentials.save(secret, for: account.id)
            var list = accounts
            if let index = list.firstIndex(where: { $0.id == account.id }) { list[index] = account } else { list.append(account) }
            do { try write(list) } catch {
                if let previous { try? credentials.save(previous, for: account.id) } else { try? credentials.delete(account.id) }
                throw error
            }
            rejected[account.id] = nil
            sync(published: account)
            // Signing in again replaces the old access, so withdraw it where possible.
            if let previous { _ = await signOut(account, previous) }
            return account
        } catch {
            // Do not leave an unused access behind on the server.
            _ = await signOut(account, secret)
            throw error
        }
    }

    // MARK: Using and removing

    public func session(for account: Account) -> AccountSession {
        if let session = sessions[account.id] { return session }
        let id = account.id
        let session = AccountSession(account: account, store: credentials, transport: transport) { [weak self] in
            await self?.markExpired(id)
        }
        sessions[id] = session
        return session
    }

    /// Removes the account locally in any case where the keychain allows it, then signs out at the service.
    public func remove(_ account: Account) async throws -> SignOutResult {
        await sessions.removeValue(forKey: account.id)?.close()
        // An unreadable entry must not prevent the removal.
        let secret = try? credentials.read(account.id)
        try credentials.delete(account.id)
        try write(accounts.filter { $0.id != account.id })
        rejected[account.id] = nil
        publish(SharedAccount(id: account.id, account: nil))
        guard let secret else { return .withdrawManually(nil) }
        return await signOut(account, secret)
    }

    private func signOut(_ account: Account, _ secret: Credentials) async -> SignOutResult {
        switch account.service.network {
        case .activityPub: await MastodonLogin(transport: transport).signOut(secret, account: account)
        case .atProto: await ATProtoLogin(transport: transport).signOut(secret, account: account)
        }
    }

    private func markExpired(_ id: Account.ID) {
        if shared != nil { rejected[id] = try? credentials.read(id) }
        guard let index = accounts.firstIndex(where: { $0.id == id }), !accounts[index].needsLogin else { return }
        var list = accounts
        list[index].needsLogin = true
        // The sign must show even if it cannot be stored; the next request would find out again.
        do { try write(list) } catch { accounts = list }
    }

    // MARK: Sync (A20)

    /// Compares the accounts with those of the other devices. Uses only what is already on this device, no network.
    /// - Parameter published: an account that was just signed in here and replaces the shared entry.
    public func sync(published: Account? = nil) {
        guard let shared else { return }
        if let published, canShare(published) { publish(SharedAccount(id: published.id, account: published)) }

        var list = accounts, missing: [Account] = [], local: Set<Account.ID> = []
        let entries = shared.values.filter { $0.key.hasPrefix(SharedKey.account) }.sorted { $0.key < $1.key }
            .compactMap { try? JSONDecoder().decode(SharedAccount.self, from: $0.value) }
        let known = Set(entries.map(\.id))
        for account in accounts {
            let isShareable = canShare(account)
            if !isShareable { local.insert(account.id) }
            if isShareable, !known.contains(account.id) { publish(SharedAccount(id: account.id, account: account)) }
        }
        for entry in entries {
            let index = list.firstIndex { $0.id == entry.id }
            guard let account = entry.account, account.id == entry.id, account.server.scheme == "https" else {
                // Removed on another device, which has also withdrawn a shared access.
                if entry.account == nil, let index { leave(list.remove(at: index)) }
                continue
            }
            if let index {
                if list[index].withoutState != account.withoutState, !local.contains(entry.id) {
                    list[index] = account
                    if let session = sessions.removeValue(forKey: entry.id) { Task { await session.close() } }
                }
            } else if (try? credentials.read(entry.id)) != nil { list.append(account) } else { missing.append(account) }
        }
        // A sign-in that failed here may have been renewed elsewhere.
        for index in list.indices {
            list[index].needsLogin = accounts.first { $0.id == list[index].id }?.needsLogin ?? false
            guard list[index].needsLogin, !local.contains(list[index].id) else { continue }
            let secret = try? credentials.read(list[index].id)
            if let secret, secret != rejected[list[index].id] { list[index].needsLogin = false }
        }
        if list != accounts { do { try write(list) } catch { accounts = list } }
        if missing != waiting { waiting = missing }
        if local != onlyHere { onlyHere = local }
        lookAgain()
    }

    /// The keychain does not tell when something arrives, so look from time to time while something is missing.
    private func lookAgain() {
        retry?.cancel()
        guard !waiting.isEmpty else { return }
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.sync() }
        }
    }

    private func canShare(_ account: Account) -> Bool {
        guard case .shared(let unused)? = try? credentials.share(account.id) else { return false }
        if let unused { Task { _ = await signOut(account, unused) } }
        return true
    }

    private func leave(_ account: Account) {
        let own = account.service.network == .atProto ? (try? credentials.read(account.id)) ?? nil : nil
        try? credentials.deleteLocal(account.id)
        rejected[account.id] = nil
        let session = sessions.removeValue(forKey: account.id)
        Task {
            await session?.close()
            if let own { _ = await signOut(account, own) }
        }
    }

    private func publish(_ entry: SharedAccount) {
        guard let shared else { return }
        var entry = entry
        entry.account = entry.account?.withoutState
        let key = SharedKey.make(SharedKey.account, entry.id)
        if let data = SharedKey.encode(entry), shared.values[key] != data { shared.set(data, for: key) }
    }

    private func write(_ list: [Account]) throws {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic)
        } catch { throw AccountError.storage }
        accounts = list
        preferences.keepOnly(Set(list.map(\.id)))
    }
}
