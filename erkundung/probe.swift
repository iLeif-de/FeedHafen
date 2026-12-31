// Read-only probe for the four services (T5, T6).
// Prints and stores only the shape of the answers (field names, types, counts),
// never texts, names, addresses, server names or credentials.
//
// Usage: swift erkundung/probe.swift mastodon|pixelfed|bluesky|eurosky
//        swift erkundung/probe.swift public     (no account, checks the probe itself)
import AppKit
import Foundation

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 30
    config.httpAdditionalHeaders = ["User-Agent": "TimelineProbe/1.0", "Accept": "application/json"]
    return URLSession(configuration: config)
}()

// MARK: Report

var report: [String] = []
func note(_ line: String) { print(line); report.append(line) }

/// Collects key paths with their types and how often they occur.
struct Shape {
    var seen: [String: [String: Int]] = [:]
    // Values of these keys come from fixed lists in the API, so they are safe to show.
    static let enumKeys: Set<String> = ["visibility", "$type", "reason", "type"]

    mutating func add(_ value: Any, path: String = "", key: String = "") {
        switch value {
        case let object as [String: Any]:
            count(path, "object")
            for (name, child) in object {
                add(child, path: path.isEmpty ? name : path + "." + name, key: name)
            }
        case let list as [Any]:
            count(path, list.isEmpty ? "empty list" : "list")
            for child in list { add(child, path: path + "[]") }
        case let text as String:
            if Self.enumKeys.contains(key), text.count < 60,
               text.range(of: "^[A-Za-z0-9_.#:-]+$", options: .regularExpression) != nil {
                count(path, "\"\(text)\"")
            } else if text.isEmpty { count(path, "empty string") }
            else if text.range(of: #"^\d{4}-\d\d-\d\dT"#, options: .regularExpression) != nil {
                count(path, "date" + dateForm(text))
            } else { count(path, "string") }
        case is NSNull: count(path, "null")
        case let number as NSNumber:
            count(path, CFGetTypeID(number) == CFBooleanGetTypeID() ? "bool" : "number")
        default: count(path, "unknown")
        }
    }
    func dateForm(_ text: String) -> String {
        (text.contains(".") ? " with fraction" : " without fraction") + (text.hasSuffix("Z") ? ", Z" : ", offset")
    }
    mutating func count(_ path: String, _ type: String) {
        seen[path.isEmpty ? "(root)" : path, default: [:]][type, default: 0] += 1
    }
    var lines: [String] {
        seen.keys.sorted().map { path in
            "  \(path): " + seen[path]!.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
        }
    }
}

func parseDate(_ text: String?) -> Date? {
    guard let text else { return nil }
    return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        ?? (try? Date(text, strategy: .iso8601))
}

func reportOrder(_ dates: [Date?], _ label: String) {
    let valid = dates.compactMap { $0 }
    let breaks = zip(valid, valid.dropFirst()).filter { $0 < $1 }.count
    note("\(label): \(valid.count) of \(dates.count) dates readable, \(breaks) not newest-first")
}

// MARK: Network

struct Answer { let json: Any; let response: HTTPURLResponse }

func call(_ url: URL, post: [String: Any]? = nil, isPost: Bool = false, token: String? = nil, timeout: TimeInterval = 30, label: String) async throws -> Answer {
    guard url.scheme == "https" else { throw Failure("\(label): refused, not https") }
    var request = URLRequest(url: url)
    request.timeoutInterval = timeout
    if isPost || post != nil { request.httpMethod = "POST" }
    if let post {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: post)
    }
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    let data: Data, raw: URLResponse
    do { (data, raw) = try await session.data(for: request) }
    catch { throw Failure("\(label): no connection (code \((error as NSError).code))") }
    let response = raw as! HTTPURLResponse
    let json = data.isEmpty ? [String: Any]() : try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    guard (200..<300).contains(response.statusCode) else {
        let code = (json as? [String: Any])?["error"] as? String ?? "-"
        let safe = code.range(of: "^[A-Za-z_]+$", options: .regularExpression) != nil ? code : "(text hidden)"
        throw Failure("\(label): HTTP \(response.statusCode), error \(safe)")
    }
    guard let json else { throw Failure("\(label): answer is not JSON") }
    return Answer(json: json, response: response)
}

func makeURL(_ base: URL, _ path: String, _ query: [String: String] = [:]) throws -> URL {
    var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)!
    parts.path = path
    if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
    guard let url = parts.url else { throw Failure("bad address") }
    return url
}

func ask(_ prompt: String) -> String {
    print(prompt, terminator: " "); fflush(stdout)
    return (readLine() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

func askSecret(_ prompt: String) throws -> String {
    guard isatty(STDIN_FILENO) != 0, let raw = getpass(prompt + " ") else { throw Failure("needs a real Terminal window") }
    return String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)
}

/// One failed request must not stop the rest of the probe.
func step(_ body: () async throws -> Void) async {
    do { try await body() } catch { note("FAILED \(error)") }
}

func list(_ answer: Answer, _ key: String? = nil) throws -> [[String: Any]] {
    let value = key.map { (answer.json as? [String: Any])?[$0] as Any } ?? answer.json
    guard let result = value as? [[String: Any]] else { throw Failure("answer is not a list") }
    return result
}

// MARK: Mastodon and Pixelfed

func probeMastodon() async throws {
    let host = ask("Server (e.g. example.social):").replacingOccurrences(of: "https://", with: "").split(separator: "/").first.map(String.init) ?? ""
    guard let base = URL(string: "https://\(host)"), base.host() != nil else { throw Failure("bad server name") }

    await step {
        let info = try await call(makeURL(base, "/api/v1/instance"), label: "instance").json as? [String: Any]
        note("version: \(info?["version"] as? String ?? "?")")
        let limits = (info?["configuration"] as? [String: Any])?["statuses"] as? [String: Any]
        note("max characters: \(limits?["max_characters"] ?? "missing")")
    }

    let redirect = "urn:ietf:wg:oauth:2.0:oob"
    let app = try await call(makeURL(base, "/api/v1/apps"),
                             post: ["client_name": "Timeline Probe", "redirect_uris": redirect, "scopes": "read"],
                             label: "register app").json as? [String: Any]
    guard let id = app?["client_id"].map({ "\($0)" }), let secret = app?["client_secret"] as? String else { throw Failure("register app: no client id") }
    note("register app: ok")

    let page = try makeURL(base, "/oauth/authorize", ["client_id": id, "redirect_uri": redirect, "response_type": "code", "scope": "read"])
    print("\nYour browser opens now. Allow access (read only), then copy the code.")
    let opener = Process()
    opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    opener.arguments = [page.absoluteString]
    try opener.run(); opener.waitUntilExit()
    // Read from the clipboard: Pixelfed codes can exceed the length limit of hidden Terminal input.
    _ = ask("Copy the code in the browser, then press Return here (do not paste it):")
    let code = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard code.count >= 20, code.range(of: "^[A-Za-z0-9_=+/.-]+$", options: .regularExpression) != nil else {
        throw Failure("clipboard does not hold a code, nothing was sent")
    }
    NSPasteboard.general.clearContents()

    let login = try await call(makeURL(base, "/oauth/token"),
                               post: ["grant_type": "authorization_code", "client_id": id, "client_secret": secret,
                                      "redirect_uri": redirect, "code": code, "scope": "read"],
                               label: "sign in").json as? [String: Any]
    guard let token = login?["access_token"] as? String else { throw Failure("sign in: no token") }
    note("sign in: ok, expires: \(login?["expires_in"] ?? "never stated"), refresh token: \(login?["refresh_token"] != nil)")

    await step {
        let account = try await call(makeURL(base, "/api/v1/accounts/verify_credentials"), token: token, label: "own account")
        var shape = Shape(); shape.add(account.json)
        note("own account: \(shape.seen.count) fields")
    }
    // Pixelfed did not answer a request for 40 posts within 30 s, so find out which size works.
    var size = 40
    if service == "pixelfed" {
        for limit in [5, 10, 20, 40] {
            let start = Date()
            do {
                let posts = try list(await call(makeURL(base, "/api/v1/timelines/home", ["limit": "\(limit)"]), token: token, timeout: 60, label: "home, limit \(limit)"))
                note(String(format: "home, limit \(limit): \(posts.count) posts in %.1f s", Date().timeIntervalSince(start)))
                size = limit
            } catch {
                note(String(format: "FAILED \(error) after %.1f s", Date().timeIntervalSince(start)))
                if limit == 5 { size = 5 }
                break
            }
        }
    }
    let limit = "\(size)"
    await step {
        let first = try await call(makeURL(base, "/api/v1/timelines/home", ["limit": limit]), token: token, timeout: 60, label: "home")
        let posts = try list(first)
        note("\nHOME: \(posts.count) posts of \(limit), Link header: \(first.response.value(forHTTPHeaderField: "Link") != nil)")
        note("rate limit header: \(first.response.value(forHTTPHeaderField: "X-RateLimit-Limit") ?? "none")")
        reportOrder(posts.map { parseDate($0["created_at"] as? String) }, "order")
        note("canonical address (uri) present: \(posts.filter { $0["uri"] is String }.count) of \(posts.count)")
        var shape = Shape(); posts.forEach { shape.add($0) }
        shape.lines.forEach(note)
        if let last = posts.last?["id"] {
            let next = try list(await call(makeURL(base, "/api/v1/timelines/home", ["limit": limit, "max_id": "\(last)"]), token: token, timeout: 60, label: "home page 2"))
            let known = Set(posts.map { "\($0["id"] ?? "")" })
            note("page 2: \(next.count) posts, \(next.filter { known.contains("\($0["id"] ?? "")") }.count) repeated")
        }
        if let post = posts.first(where: { ($0["replies_count"] as? Int ?? 0) > 0 }) ?? posts.first, let id = post["id"] {
            let thread = try await call(makeURL(base, "/api/v1/statuses/\(id)/context"), token: token, label: "thread").json as? [String: Any]
            note("thread: ancestors list \(thread?["ancestors"] is [Any]), descendants list \(thread?["descendants"] is [Any])")
        }
    }
    await step {
        let items = try list(await call(makeURL(base, "/api/v1/notifications", ["limit": "40"]), token: token, label: "notifications"))
        note("\nNOTIFICATIONS: \(items.count)")
        reportOrder(items.map { parseDate($0["created_at"] as? String) }, "order")
        var shape = Shape()
        for var item in items { if item["status"] is [String: Any] { item["status"] = ["present": true] }; shape.add(item) }
        shape.lines.forEach(note)
    }
    await step {
        _ = try await call(makeURL(base, "/oauth/revoke"), post: ["client_id": id, "client_secret": secret, "token": token], label: "sign out")
        note("\nsign out: ok")
    }
}

// MARK: Bluesky and Eurosky

func resolve(_ handle: String) async throws -> (did: String, server: URL) {
    var did = ""
    // Same order as planned for the app: the domain itself first, then the public resolver (covers DNS).
    if let url = URL(string: "https://\(handle)/.well-known/atproto-did"),
       let (data, raw) = try? await session.data(from: url), (raw as? HTTPURLResponse)?.statusCode == 200,
       let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), text.hasPrefix("did:"), text.count < 300 {
        did = text
        note("handle: found on its own domain")
    } else {
        let api = URL(string: "https://public.api.bsky.app")!
        let found = try await call(makeURL(api, "/xrpc/com.atproto.identity.resolveHandle", ["handle": handle]), label: "handle").json as? [String: Any]
        did = found?["did"] as? String ?? ""
        note("handle: found by public resolver")
    }
    let place: URL?
    if did.hasPrefix("did:plc:") { place = URL(string: "https://plc.directory/\(did)") }
    else if did.hasPrefix("did:web:") { place = URL(string: "https://\(did.dropFirst(8))/.well-known/did.json") }
    else { throw Failure("handle: no usable identity") }
    guard let place else { throw Failure("handle: bad identity") }
    let document = try await call(place, label: "identity").json as? [String: Any]
    let confirmed = (document?["alsoKnownAs"] as? [String] ?? []).contains("at://\(handle)")
    note("identity: \(did.prefix(8))…, names the handle back: \(confirmed)")
    guard confirmed else { throw Failure("identity: does not name this handle, stopping before the password") }
    let services = document?["service"] as? [[String: Any]] ?? []
    guard let entry = services.first(where: { ($0["id"] as? String)?.hasSuffix("#atproto_pds") == true }),
          let server = (entry["serviceEndpoint"] as? String).flatMap(URL.init(string:)), server.scheme == "https" else { throw Failure("identity: no server") }
    let kind = server.host()?.hasSuffix(".bsky.network") == true ? "Bluesky" : server.host() == "eurosky.social" ? "eurosky.social" : "other"
    note("server found: \(kind)")
    return (did, server)
}

func describeFeed(_ answer: Answer) throws -> String? {
    let feed = try list(answer, "feed")
    let cursor = (answer.json as? [String: Any])?["cursor"] as? String
    note("\nHOME: \(feed.count) posts, cursor: \(cursor != nil)")
    note("rate limit header: \(answer.response.value(forHTTPHeaderField: "RateLimit-Limit") ?? "none")")
    let dates = feed.map { item in
        parseDate((item["reason"] as? [String: Any])?["indexedAt"] as? String ?? (item["post"] as? [String: Any])?["indexedAt"] as? String)
    }
    reportOrder(dates, "order by arrival (repost time if reposted)")
    reportOrder(feed.map { parseDate((($0["post"] as? [String: Any])?["record"] as? [String: Any])?["createdAt"] as? String) }, "order by stated creation")
    var shape = Shape(); feed.forEach { shape.add($0) }
    shape.lines.forEach(note)
    return cursor
}

func probeATProto() async throws {
    let handle = ask("Handle without @ (e.g. name.bsky.social):").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@"))
    let (did, server) = try await resolve(handle)
    print("\nUse an app password (Settings > Privacy and security > App passwords), not your main one.")
    let password = try askSecret("App password (stays invisible):")
    guard password.range(of: "^[a-z0-9]{4}(-[a-z0-9]{4}){3}$", options: .regularExpression) != nil else {
        throw Failure("this does not look like an app password (xxxx-xxxx-xxxx-xxxx), nothing was sent")
    }
    let login = try await call(makeURL(server, "/xrpc/com.atproto.server.createSession"),
                               post: ["identifier": did, "password": password], label: "sign in").json as? [String: Any]
    guard let token = login?["accessJwt"] as? String, let refresh = login?["refreshJwt"] as? String else { throw Failure("sign in: no token") }
    note("sign in with app password: ok")

    await step {
        let first = try await call(makeURL(server, "/xrpc/app.bsky.feed.getTimeline", ["limit": "50"]), token: token, label: "home")
        let cursor = try describeFeed(first)
        let feed = try list(first, "feed")
        let uris = Set(feed.compactMap { ($0["post"] as? [String: Any])?["uri"] as? String })
        if let cursor {
            let next = try list(await call(makeURL(server, "/xrpc/app.bsky.feed.getTimeline", ["limit": "50", "cursor": cursor]), token: token, label: "home page 2"), "feed")
            note("page 2: \(next.count) posts, \(next.filter { uris.contains(($0["post"] as? [String: Any])?["uri"] as? String ?? "") }.count) seen before (reposts possible)")
        }
        if let uri = uris.first {
            let thread = try await call(makeURL(server, "/xrpc/app.bsky.feed.getPostThread", ["uri": uri]), token: token, label: "thread").json as? [String: Any]
            note("thread: \((thread?["thread"] as? [String: Any])?["$type"] as? String ?? "missing")")
        }
    }
    await step {
        // Listing does not mark anything as read; that would be a separate call (updateSeen).
        let items = try list(await call(makeURL(server, "/xrpc/app.bsky.notification.listNotifications", ["limit": "50"]), token: token, label: "notifications"), "notifications")
        note("\nNOTIFICATIONS: \(items.count)")
        reportOrder(items.map { parseDate($0["indexedAt"] as? String) }, "order")
        var shape = Shape(); items.forEach { shape.add($0) }
        shape.lines.forEach(note)
    }
    await step {
        _ = try await call(makeURL(server, "/xrpc/com.atproto.server.deleteSession"), isPost: true, token: refresh, label: "sign out")
        note("\nsign out: ok")
    }
}

func probePublic() async throws {
    let (did, _) = try await resolve("bsky.app")
    let api = URL(string: "https://public.api.bsky.app")!
    _ = try describeFeed(await call(makeURL(api, "/xrpc/app.bsky.feed.getAuthorFeed", ["actor": did, "limit": "10"]), label: "public feed"))
}

// MARK: Start

setvbuf(stdout, nil, _IONBF, 0)
let service = CommandLine.arguments.dropFirst().first ?? ""
do {
    switch service {
    case "mastodon", "pixelfed": try await probeMastodon()
    case "bluesky", "eurosky": try await probeATProto()
    case "public": try await probePublic()
    default: print("Usage: swift erkundung/probe.swift mastodon|pixelfed|bluesky|eurosky|public"); exit(2)
    }
} catch { note("STOPPED \(error)") }

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "ergebnisse")
do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "\(service).txt")
    try (report.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    print("\nSaved: erkundung/ergebnisse/\(service).txt")
} catch { print("Could not save the report: \(error.localizedDescription)"); exit(1) }
