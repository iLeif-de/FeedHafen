import Foundation

/// Sign-in with an app password for Bluesky, Eurosky and other ATProto hosts (D-004).
struct ATProtoLogin: Sendable {
    static let resolver = URL(string: "https://public.api.bsky.app")!
    let transport: any HTTPTransport

    func signIn(handle input: String, password: String) async throws -> (Account, Credentials) {
        let handle = try Self.handle(from: input)
        let password = password.trimmingCharacters(in: .whitespacesAndNewlines)
        // The main password would give far more access than the app needs.
        guard password.wholeMatch(of: #/[a-z0-9]{4}(-[a-z0-9]{4}){3}/#) != nil else { throw AccountError.notAnAppPassword }

        let (did, server) = try await resolve(handle)
        let credentials = try await openSession(did, password: password, server: server, refused: .rejected)

        // Name and picture are decoration; signing in works without them.
        var profile: ATProtoProfile?
        if let request = try? URLRequest.get(Self.resolver, "/xrpc/app.bsky.actor.getProfile", ["actor": did]) {
            profile = try? await transport.json(ATProtoProfile.self, request, refused: .accountNotFound)
        }
        let account = Account(id: "atproto:\(did)", service: server.host() == "eurosky.social" ? .eurosky : .bluesky, server: server,
                              handle: handle, name: profile?.displayName?.nonEmpty ?? handle, avatarURL: profile?.avatar.flatMap(safeWebURL))
        return (account, credentials)
    }

    private func openSession(_ did: String, password: String, server: URL, refused: AccountError) async throws -> Credentials {
        struct Session: Decodable { let did, accessJwt, refreshJwt: String }
        let session = try await transport.json(Session.self, .post(server, "/xrpc/com.atproto.server.createSession", [
            "identifier": did, "password": password,
        ]), refused: refused)
        guard session.did == did else { throw AccountError.invalidReply }
        return Credentials(accessToken: session.accessJwt, refreshToken: session.refreshJwt, appPassword: password)
    }

    /// Continues the session, or opens a new one if it ended or this device never had one.
    func renew(_ old: Credentials, account: Account) async throws -> Credentials {
        do { return try await refresh(old, server: account.server) } catch AccountError.loginExpired {
            guard let password = old.appPassword else { throw AccountError.loginExpired }
            return try await openSession(String(account.id.dropFirst("atproto:".count)), password: password, server: account.server, refused: .loginExpired)
        }
    }

    private func refresh(_ old: Credentials, server: URL) async throws -> Credentials {
        guard let refresh = old.refreshToken else { throw AccountError.loginExpired }
        var request = try URLRequest.post(server, "/xrpc/com.atproto.server.refreshSession")
        request.setValue("Bearer \(refresh)", forHTTPHeaderField: "Authorization")
        struct Session: Decodable { let accessJwt, refreshJwt: String }
        let session = try await transport.json(Session.self, request, refused: .loginExpired)
        return Credentials(accessToken: session.accessJwt, refreshToken: session.refreshJwt, appPassword: old.appPassword)
    }

    func signOut(_ credentials: Credentials, account: Account) async -> SignOutResult {
        if let refresh = credentials.refreshToken, var request = try? URLRequest.post(account.server, "/xrpc/com.atproto.server.deleteSession") {
            request.setValue("Bearer \(refresh)", forHTTPHeaderField: "Authorization")
            if let answer = try? await transport.send(request), answer.isSuccess { return .signedOut }
        }
        return .withdrawManually(AccountStore.appPasswordPage)
    }

    // MARK: Identity

    /// Finds identity and server. Both directions must match before a password is sent anywhere.
    func resolve(_ handle: String) async throws -> (did: String, server: URL) {
        let did = try await identity(of: handle)
        struct Document: Decodable {
            struct Entry: Decodable { let id: String; let serviceEndpoint: String }
            let id: String
            let alsoKnownAs: [String]?
            let service: LossyList<Entry>?
        }
        let request: URLRequest
        if did.hasPrefix("did:plc:") { request = URLRequest(url: URL(string: "https://plc.directory/\(did)")!) }
        else if case let host = String(did.dropFirst(8)), isHostName(host) { request = URLRequest(url: URL(string: "https://\(host)/.well-known/did.json")!) }
        else { throw AccountError.accountNotFound }

        let document = try await transport.json(Document.self, request, refused: .accountNotFound)
        guard document.id == did, (document.alsoKnownAs ?? []).contains(where: { $0.lowercased() == "at://\(handle)" }) else { throw AccountError.identityNotConfirmed }
        guard let endpoint = document.service?.values.first(where: { $0.id.hasSuffix("#atproto_pds") })?.serviceEndpoint,
              let server = URL(string: endpoint), server.scheme == "https", server.host() != nil else { throw AccountError.unsupportedServer }
        return (did, server)
    }

    /// The domain itself first, then the public resolver, which also knows DNS entries.
    private func identity(of handle: String) async throws -> String {
        if let answer = try? await transport.send(URLRequest(url: URL(string: "https://\(handle)/.well-known/atproto-did")!)), answer.isSuccess,
           let did = String(data: answer.body.prefix(300), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), Self.isDID(did) {
            return did
        }
        struct Found: Decodable { let did: String }
        let found = try await transport.json(Found.self, .get(Self.resolver, "/xrpc/com.atproto.identity.resolveHandle", ["handle": handle]), refused: .accountNotFound)
        guard Self.isDID(found.did) else { throw AccountError.accountNotFound }
        return found.did
    }

    private static func isDID(_ text: String) -> Bool {
        text.wholeMatch(of: #/did:plc:[a-z2-7]{24}|did:web:[a-z0-9.-]+/#) != nil
    }

    static func handle(from input: String) throws -> String {
        // Copied handles sometimes carry invisible direction marks.
        let text = input.lowercased().filter { !$0.isWhitespace && $0.unicodeScalars.allSatisfy { $0.properties.generalCategory != .format } }
        let handle = text.hasPrefix("@") ? String(text.dropFirst()) : text
        guard isHostName(handle) else { throw AccountError.invalidInput }
        return handle
    }
}
