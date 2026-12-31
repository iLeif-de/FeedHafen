import Foundation
@testable import SocialCore
import Synchronization
import Testing

/// Answers from a script and remembers every request. Never touches the network.
final class FakeTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) async throws -> HTTPAnswer
    let requests = Mutex<[URLRequest]>([])
    let handler: Handler
    init(_ handler: @escaping Handler) { self.handler = handler }
    func send(_ request: URLRequest) async throws -> HTTPAnswer {
        requests.withLock { $0.append(request) }
        return try await handler(request)
    }
    var paths: [String] { requests.withLock { $0.map { $0.url!.path() } } }
    func count(_ path: String) -> Int { paths.count { $0 == path } }
    func body(_ path: String) -> [String: String]? {
        requests.withLock { all in all.last { $0.url!.path() == path }?.httpBody }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
    }
}

final class MemoryCredentials: CredentialStore {
    let items = Mutex<[String: Credentials]>([:])
    let failsToSave: Bool
    init(failsToSave: Bool = false) { self.failsToSave = failsToSave }
    func read(_ id: String) -> Credentials? { items.withLock { $0[id] } }
    func save(_ credentials: Credentials, for id: String) throws {
        if failsToSave { throw AccountError.storage }
        items.withLock { $0[id] = credentials }
    }
    func delete(_ id: String) { items.withLock { $0[id] = nil } }
}

/// Holds an answer back until the test lets it through, even if the request was canceled.
actor Gate {
    private var isOpen = false
    var isOpened: Bool { isOpen }
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() { isOpen = true; waiting.forEach { $0.resume() }; waiting = [] }
}

func ok(_ json: String) -> HTTPAnswer { HTTPAnswer(status: 200, body: Data(json.utf8)) }

let did = "did:plc:aaaaaaaaaaaaaaaaaaaaaaaa"
let atID = "atproto:\(did)"
let appPassword = "abcd-efgh-ijkl-mnop"

func atProto(server: String = "https://eurosky.social", handleInDocument: String = "me.example", login: HTTPAnswer? = nil) -> FakeTransport {
    FakeTransport { request in
        switch request.url!.path() {
        case "/.well-known/atproto-did": ok(did + "\n")
        case "/\(did)": ok(##"{"id":"\##(did)","alsoKnownAs":["at://\##(handleInDocument)"],"service":[{"id":"#atproto_pds","type":"x","serviceEndpoint":"\##(server)"}]}"##)
        case "/xrpc/com.atproto.server.createSession": login ?? ok(#"{"did":"\#(did)","handle":"me.example","accessJwt":"a1","refreshJwt":"r1"}"#)
        case "/xrpc/com.atproto.server.deleteSession": HTTPAnswer(status: 200)
        case "/xrpc/app.bsky.actor.getProfile": ok(#"{"did":"\#(did)","handle":"me.example","displayName":"Me"}"#)
        default: HTTPAnswer(status: 404)
        }
    }
}

func mastodon(version: String = "5.0.4", user: String = "7") -> FakeTransport {
    FakeTransport { request in
        switch request.url!.path() {
        case "/api/v1/instance": ok(#"{"version":"\#(version)"}"#)
        case "/api/v1/apps": ok(#"{"client_id":"cid","client_secret":"csecret"}"#)
        case "/oauth/token": ok(#"{"access_token":"t1"}"#)
        case "/api/v1/accounts/verify_credentials": ok(#"{"id":"\#(user)","username":"me","acct":"me","display_name":"Me"}"#)
        case "/oauth/revoke": version.contains("Pixelfed") ? HTTPAnswer(status: 404) : ok("{}")
        default: HTTPAnswer(status: 404)
        }
    }
}

func reply(to pending: PendingLogin, code: String = "c0de", state: String? = nil) -> URL {
    URL(string: "feedhafen://oauth?code=\(code)&state=\(state ?? pending.state)")!
}

@MainActor struct AccountTests {
    let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
    let secrets = MemoryCredentials()
    func store(_ transport: FakeTransport, _ credentials: MemoryCredentials? = nil) -> AccountStore {
        AccountStore(file: file, credentials: credentials ?? secrets, transport: transport)
    }

    // MARK: ATProto

    @Test func atProtoLoginFindsServerAndStoresAccount() async throws {
        let transport = atProto()
        let store = store(transport)
        try await store.login(handle: " @Me.example\u{202C}", appPassword: appPassword)
        let account = try #require(store.accounts.first)
        #expect(account.id == atID)
        #expect(account.service == .eurosky)
        #expect(account.name == "Me")
        #expect(secrets.read(atID)?.accessToken == "a1")
        #expect(self.store(transport).accounts == store.accounts, "survives a restart")
        let written = try String(contentsOf: file, encoding: .utf8)
        #expect(!written.contains("a1") && !written.contains("r1") && !written.contains(appPassword))
    }

    @Test func otherHostsCountAsBluesky() async throws {
        let store = store(atProto(server: "https://pds.example"))
        #expect(try await store.login(handle: "me.example", appPassword: appPassword).service == .bluesky)
    }

    @Test func mainPasswordIsNeverSent() async {
        let transport = atProto()
        await #expect(throws: AccountError.notAnAppPassword) { try await store(transport).login(handle: "me.example", appPassword: "my real password") }
        #expect(transport.paths.isEmpty)
    }

    @Test func unconfirmedIdentityGetsNoPassword() async {
        let transport = atProto(handleInDocument: "somebody.example")
        await #expect(throws: AccountError.identityNotConfirmed) { try await store(transport).login(handle: "me.example", appPassword: appPassword) }
        #expect(transport.count("/xrpc/com.atproto.server.createSession") == 0)
    }

    @Test func unencryptedServerGetsNoPassword() async {
        let transport = atProto(server: "http://pds.example")
        await #expect(throws: AccountError.unsupportedServer) { try await store(transport).login(handle: "me.example", appPassword: appPassword) }
        #expect(transport.count("/xrpc/com.atproto.server.createSession") == 0)
    }

    @Test(arguments: [(401, AccountError.rejected), (429, .rateLimited), (503, .serverProblem(status: 503))])
    func failedLoginNamesReasonAndStoresNothing(status: Int, expected: AccountError) async {
        let store = store(atProto(login: HTTPAnswer(status: status)))
        await #expect(throws: expected) { try await store.login(handle: "me.example", appPassword: appPassword) }
        #expect(store.accounts.isEmpty)
        #expect(secrets.items.withLock { $0.isEmpty })
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    // MARK: Mastodon and Pixelfed

    @Test func browserLogin() async throws {
        let transport = mastodon()
        let store = store(transport)
        let pending = try await store.beginBrowserLogin(server: "https://Social.example/@me")
        let query = URLComponents(url: pending.pageURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(pending.pageURL.host() == "social.example")
        #expect(query.contains { $0.name == "code_challenge_method" && $0.value == "S256" })
        #expect(query.contains { $0.name == "scope" && $0.value == "read write:statuses write:favourites write:follows write:media write:mutes write:blocks" })
        #expect(!query.contains { $0.name == "force_login" })
        try await store.finishBrowserLogin(pending, callback: reply(to: pending))
        #expect(store.accounts.map(\.handle) == ["me@social.example"])
        #expect(transport.body("/oauth/token")?["code_verifier"] == pending.verifier)

        let second = try await store.beginBrowserLogin(server: "social.example")
        #expect(second.pageURL.query()?.contains("force_login=true") == true, "a second account must be selectable")
    }

    @Test func challengeMatchesTheStandardExample() {
        // RFC 7636, appendix B, starts from these bytes.
        #expect(MastodonLogin.base64URL(Data([3, 236, 255, 224, 193])) == "A-z_4ME")
        #expect(MastodonLogin.random().count == 43)
        #expect(MastodonLogin.random() != MastodonLogin.random())
    }

    @Test func pixelfedIsRecognized() async throws {
        let store = store(mastodon(version: "3.5.3 (compatible; Pixelfed 0.15.1)"))
        let pending = try await store.beginBrowserLogin(server: "photos.example")
        #expect(pending.service == .pixelfed)
        let account = try await store.finishBrowserLogin(pending, callback: reply(to: pending))
        #expect(try await store.remove(account) == .withdrawManually(URL(string: "https://photos.example/settings/applications")))
        #expect(store.accounts.isEmpty)
    }

    @Test func foreignReplyIsRefused() async throws {
        let transport = mastodon()
        let store = store(transport)
        let pending = try await store.beginBrowserLogin(server: "social.example")
        await #expect(throws: AccountError.invalidReply) { try await store.finishBrowserLogin(pending, callback: reply(to: pending, state: "forged")) }
        #expect(transport.count("/oauth/token") == 0)
    }

    @Test(arguments: ["", "localhost", "a b.example", "social.example:8443", "192.168.1.1", "-x.example", "x.example?y=1", "x..example"])
    func badServerNames(input: String) { #expect(throws: AccountError.invalidInput) { try MastodonLogin.server(from: input) } }

    // MARK: Renewing and removing

    @Test func renewingWithAnotherAccountIsRefused() async throws {
        let store = store(mastodon())
        let first = try await store.beginBrowserLogin(server: "social.example")
        let account = try await store.finishBrowserLogin(first, callback: reply(to: first))
        let otherTransport = mastodon(user: "8")
        let reopened = self.store(otherTransport)
        let second = try await reopened.beginBrowserLogin(server: "social.example")
        await #expect(throws: AccountError.differentAccount) { try await reopened.finishBrowserLogin(second, callback: reply(to: second), renewing: account) }
        #expect(reopened.accounts == [account])
        #expect(otherTransport.count("/oauth/revoke") == 1, "the unused access is withdrawn")
    }

    @Test func signingInTwiceKeepsOneAccount() async throws {
        let store = store(atProto())
        try await store.login(handle: "me.example", appPassword: appPassword)
        try await store.login(handle: "me.example", appPassword: appPassword)
        #expect(store.accounts.count == 1)
    }

    @Test func removingDeletesSecretsAndSignsOut() async throws {
        let transport = atProto()
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        #expect(try await store.remove(account) == .signedOut)
        #expect(secrets.read(atID) == nil)
        #expect(self.store(transport).accounts.isEmpty)
    }

    @Test func fullKeychainLeavesNoHalfAccount() async {
        let transport = atProto(), store = store(transport, MemoryCredentials(failsToSave: true))
        await #expect(throws: AccountError.storage) { try await store.login(handle: "me.example", appPassword: appPassword) }
        #expect(store.accounts.isEmpty)
        #expect(transport.count("/xrpc/com.atproto.server.deleteSession") == 1)
    }

    @Test func unreadableListIsKeptAside() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: file)
        #expect(store(atProto()).accounts.isEmpty)
        #expect(try Data(contentsOf: file.appendingPathExtension("broken")) == Data("broken".utf8))
    }

    // MARK: Running session

    func expiring(refresh: @escaping @Sendable () async throws -> HTTPAnswer) -> FakeTransport {
        let login = atProto()
        return FakeTransport { request in
            switch request.url!.path() {
            case "/xrpc/test": request.value(forHTTPHeaderField: "Authorization") == "Bearer a2" ? ok("{}") : HTTPAnswer(status: 400, body: Data(#"{"error":"ExpiredToken"}"#.utf8))
            case "/xrpc/com.atproto.server.refreshSession": try await refresh()
            default: try await login.handler(request)
            }
        }
    }

    @Test func parallelRequestsShareOneRenewal() async throws {
        let transport = expiring { try await Task.sleep(for: .milliseconds(30)); return ok(#"{"accessJwt":"a2","refreshJwt":"r2"}"#) }
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        let session = store.session(for: account)
        let request = try URLRequest.get(account.server, "/xrpc/test")
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<5 { group.addTask { try await session.send(request).status } }
            for try await status in group { #expect(status == 200) }
        }
        #expect(transport.count("/xrpc/com.atproto.server.refreshSession") == 1)
        #expect(secrets.read(atID)?.refreshToken == "r2")
        #expect(store.accounts.first?.needsLogin == false)
    }

    @Test func refusedRenewalMarksAccountUntilNextLogin() async throws {
        let transport = expiring { HTTPAnswer(status: 401) }
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        let request = try URLRequest.get(account.server, "/xrpc/test")
        await #expect(throws: AccountError.loginExpired) { try await store.session(for: account).send(request) }
        #expect(store.accounts.first?.needsLogin == true)
        #expect(self.store(transport).accounts.first?.needsLogin == true)
        try await store.login(handle: "me.example", appPassword: appPassword, renewing: account)
        #expect(store.accounts.first?.needsLogin == false)
    }

    @Test func missingNetworkDuringRenewalIsNotAnExpiry() async throws {
        let transport = expiring { throw AccountError.noConnection }
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        let request = try URLRequest.get(account.server, "/xrpc/test")
        await #expect(throws: AccountError.noConnection) { try await store.session(for: account).send(request) }
        #expect(store.accounts.first?.needsLogin == false)
        #expect(secrets.read(atID)?.refreshToken == "r1")
    }

    @Test func removalDuringRenewalStoresNothing() async throws {
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let gate = Gate()
        let transport = expiring { signal.yield(); await gate.wait(); return ok(#"{"accessJwt":"a2","refreshJwt":"r2"}"#) }
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        let session = store.session(for: account), request = try URLRequest.get(account.server, "/xrpc/test")
        let running = Task { try await session.send(request) }
        for await _ in started { break }
        _ = try await store.remove(account)
        await gate.open() // the answer arrives only after everything was deleted
        _ = await running.result
        #expect(secrets.read(atID) == nil)
    }

    @Test func tokenStaysOnItsServer() async throws {
        let transport = atProto()
        let store = store(transport)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        let before = transport.paths.count
        await #expect(throws: AccountError.invalidInput) { try await store.session(for: account).send(URLRequest(url: URL(string: "https://evil.example/x")!)) }
        #expect(transport.paths.count == before)
    }
}

struct CredentialTests {
    @Test func secretsStayOutOfLogs() {
        let secret = Credentials(accessToken: "TOPSECRET", refreshToken: "TOPSECRET")
        var dumped = ""
        dump(secret, to: &dumped)
        #expect(!"\(secret) \(String(reflecting: secret)) \(dumped)".contains("TOPSECRET"))
    }

    /// Uses the real keychain under a name of its own and cleans up.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
    func keychainRoundTrip() throws {
        let store = KeychainCredentialStore(service: "feedhafen-tests-\(UUID().uuidString)")
        defer { try? store.delete("x") }
        #expect(try store.read("x") == nil)
        try store.save(Credentials(accessToken: "1"), for: "x")
        try store.save(Credentials(accessToken: "2", refreshToken: "r"), for: "x")
        #expect(try store.read("x") == Credentials(accessToken: "2", refreshToken: "r"))
        try store.delete("x")
        try store.delete("x")
        #expect(try store.read("x") == nil)
        // What remains where macOS refuses to delete.
        try store.save(Credentials(accessToken: "3"), for: "x")
        #expect(store.empty("x") == errSecSuccess)
        #expect(try store.read("x") == nil)
        try store.save(Credentials(accessToken: "4"), for: "x")
        #expect(try store.read("x") == Credentials(accessToken: "4"))
    }
}
