import Foundation

/// Sends requests for one account and renews its access when it runs out.
public actor AccountSession {
    public nonisolated let account: Account
    private let store: any CredentialStore
    private let transport: any HTTPTransport
    private let onExpired: @Sendable () async -> Void
    private var credentials: Credentials?
    private var renewal: Task<Credentials, any Error>?
    private var isClosed = false

    init(account: Account, store: any CredentialStore, transport: any HTTPTransport, onExpired: @escaping @Sendable () async -> Void) {
        self.account = account
        self.store = store
        self.transport = transport
        self.onExpired = onExpired
    }

    func send(_ request: URLRequest) async throws -> HTTPAnswer {
        // A programming mistake must not hand the access token to another server.
        guard request.url?.scheme == "https", request.url?.host() == account.server.host() else { throw AccountError.invalidInput }
        do {
            var current = try load()
            // Another device may have signed in and left only the app password here.
            if current.accessToken.isEmpty { current = try await renew(after: current) }
            let answer = try await transport.send(authorized(request, current))
            guard isExpired(answer) else { return answer }
            if let newer = try newerFromStore(than: current) {
                let answer = try await transport.send(authorized(request, newer))
                guard isExpired(answer) else { return answer }
                current = newer
            }
            let renewed = try await renew(after: current)
            let second = try await transport.send(authorized(request, renewed))
            if isExpired(second) { throw AccountError.loginExpired }
            return second
        } catch AccountError.loginExpired {
            if !isClosed { await onExpired() }
            throw AccountError.loginExpired
        }
    }

    /// After removal nothing may be written back to the keychain.
    func close() {
        isClosed = true
        renewal?.cancel()
        credentials = nil
    }

    private func load() throws -> Credentials {
        guard !isClosed else { throw CancellationError() }
        if let credentials { return credentials }
        guard let stored = try store.read(account.id) else { throw AccountError.loginExpired }
        credentials = stored
        return stored
    }

    /// Another device may have renewed the shared access already.
    private func newerFromStore(than used: Credentials) throws -> Credentials? {
        guard !isClosed, renewal == nil, credentials?.accessToken == used.accessToken, let stored = try store.read(account.id), stored != used, !stored.accessToken.isEmpty else { return nil }
        credentials = stored
        return stored.accessToken == used.accessToken ? nil : stored
    }

    /// Several requests may notice the expiry together; a renewal token works only once, so they share one renewal.
    private func renew(after used: Credentials) async throws -> Credentials {
        if let credentials, credentials.accessToken != used.accessToken { return credentials }
        if let renewal { return try await renewal.value }
        // Carries an app password that another device replaced.
        let used = credentials ?? used
        let task = Task { [account, transport] in
            switch account.service.network {
            case .activityPub: try await MastodonLogin(transport: transport).renew(used, server: account.server)
            case .atProto: try await ATProtoLogin(transport: transport).renew(used, account: account)
            }
        }
        renewal = task
        defer { renewal = nil }
        let new = try await task.value
        guard !isClosed else { throw CancellationError() }
        credentials = new
        try store.saveRenewed(new, for: account.id)
        return new
    }

    private func authorized(_ request: URLRequest, _ credentials: Credentials) -> URLRequest {
        var request = request
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func isExpired(_ answer: HTTPAnswer) -> Bool {
        answer.status == 401 || (answer.status == 400 && answer.errorCode == "ExpiredToken")
    }
}
