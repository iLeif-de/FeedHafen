import CryptoKit
import Foundation

/// A started browser sign-in. Lives only in memory until the browser returns.
public struct PendingLogin: Sendable {
    public let service: Service
    public let server: URL
    /// Page to open in the browser.
    public let pageURL: URL
    let clientID, clientSecret, state, verifier: String
}

/// Browser sign-in (OAuth with PKCE) for Mastodon and Pixelfed.
struct MastodonLogin: Sendable {
    static let callbackScheme = "feedhafen"
    static let redirect = "feedhafen://oauth"
    let transport: any HTTPTransport

    /// - Parameter askForAccount: lets a second account of the same server sign in.
    func begin(server input: String, askForAccount: Bool) async throws -> PendingLogin {
        let (server, service) = try await detect(input)
        let scopes = Self.scopes(service)
        struct Client: Decodable {
            let id, secret: String
            enum CodingKeys: String, CodingKey { case id = "client_id", secret = "client_secret" }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.identifier(.id)
                secret = try c.decode(String.self, forKey: .secret)
            }
        }
        let client = try await transport.json(Client.self, .post(server, "/api/v1/apps", [
            "client_name": "FeedHafen", "redirect_uris": Self.redirect, "scopes": scopes,
        ]), refused: .rejected)

        let state = Self.random(), verifier = Self.random()
        var query = [
            "client_id": client.id, "redirect_uri": Self.redirect, "response_type": "code", "scope": scopes, "state": state,
            "code_challenge": Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))), "code_challenge_method": "S256",
        ]
        if askForAccount { query["force_login"] = "true" }
        return PendingLogin(service: service, server: server, pageURL: try URLRequest.address(server, "/oauth/authorize", query),
                            clientID: client.id, clientSecret: client.secret, state: state, verifier: verifier)
    }

    func finish(_ pending: PendingLogin, callback: URL) async throws -> (Account, Credentials) {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard callback.scheme == Self.callbackScheme, value("state") == pending.state else { throw AccountError.invalidReply }
        guard let code = value("code") else { throw AccountError.rejected }

        let token = try await transport.json(Token.self, .post(pending.server, "/oauth/token", [
            "grant_type": "authorization_code", "client_id": pending.clientID, "client_secret": pending.clientSecret,
            "redirect_uri": Self.redirect, "code": code, "code_verifier": pending.verifier,
        ]), refused: .rejected)
        let credentials = Credentials(accessToken: token.accessToken, refreshToken: token.refreshToken,
                                      clientID: pending.clientID, clientSecret: pending.clientSecret)

        var request = try URLRequest.get(pending.server, "/api/v1/accounts/verify_credentials")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        let profile = try await transport.json(MastodonAccount.self, request, refused: .rejected)
        let host = pending.server.host() ?? ""
        let author = MastodonMapping(host: host).author(profile)
        var account = Account(id: "activitypub:\(host)/\(profile.id)", service: pending.service, server: pending.server,
                              handle: author.handle, name: author.name, avatarURL: author.avatarURL)
        account.scopes = Self.scopes(pending.service)
        return (account, credentials)
    }

    func renew(_ old: Credentials, server: URL) async throws -> Credentials {
        guard let refresh = old.refreshToken, let id = old.clientID, let secret = old.clientSecret else { throw AccountError.loginExpired }
        let token = try await transport.json(Token.self, .post(server, "/oauth/token", [
            "grant_type": "refresh_token", "refresh_token": refresh, "client_id": id, "client_secret": secret,
        ]), refused: .loginExpired)
        var new = old
        new.accessToken = token.accessToken
        new.refreshToken = token.refreshToken ?? refresh
        return new
    }

    func signOut(_ credentials: Credentials, account: Account) async -> SignOutResult {
        // Pixelfed has no address for this (technical test, T5).
        if account.service != .pixelfed, let id = credentials.clientID, let secret = credentials.clientSecret,
           let request = try? URLRequest.post(account.server, "/oauth/revoke", ["client_id": id, "client_secret": secret, "token": credentials.accessToken]),
           let answer = try? await transport.send(request), answer.isSuccess {
            return .signedOut
        }
        let page = account.service == .pixelfed ? "/settings/applications" : "/oauth/authorized_applications"
        return .withdrawManually(try? URLRequest.address(account.server, page, [:]))
    }

    // MARK: Details

    private struct Token: Decodable {
        let accessToken: String
        let refreshToken: String?
        enum CodingKeys: String, CodingKey { case accessToken = "access_token", refreshToken = "refresh_token" }
    }

    /// Only what version 1 needs. Pixelfed knows no finer division.
    static func scopes(_ service: Service) -> String {
        service == .pixelfed ? "read write follow" : "read write:statuses write:favourites write:follows write:media write:mutes write:blocks"
    }

    private func detect(_ input: String) async throws -> (URL, Service) {
        let request = try URLRequest.get(try Self.server(from: input), "/api/v1/instance")
        struct Instance: Decodable { let version: String }
        let answer = try await transport.send(request)
        try answer.check(refused: .unsupportedServer)
        guard let instance = try? JSONDecoder().decode(Instance.self, from: answer.body) else { throw AccountError.unsupportedServer }
        // example.org may only point to social.example.org.
        guard let host = (answer.url ?? request.url)?.host(), let server = URL(string: "https://\(host)") else { throw AccountError.unsupportedServer }
        return (server, instance.version.localizedCaseInsensitiveContains("pixelfed") ? .pixelfed : .mastodon)
    }

    /// Accepts "example.social", "https://example.social/…" and "@me@example.social".
    static func server(from input: String) throws -> URL {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        text = String(text.prefix { $0 != "/" })
        if let at = text.lastIndex(of: "@") { text = String(text[text.index(after: at)...]) }
        guard isHostName(text), let url = URL(string: "https://\(text)") else { throw AccountError.invalidInput }
        return url
    }

    static func random() -> String {
        base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })) // system generator, safe for secrets
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

func isHostName(_ text: String) -> Bool {
    text.count <= 253 && text.wholeMatch(of: #/([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]/#) != nil
}
