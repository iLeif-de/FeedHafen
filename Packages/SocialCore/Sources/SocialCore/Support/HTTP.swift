import Foundation

public struct HTTPAnswer: Sendable {
    public var status: Int
    public var headers: [String: String] = [:]
    public var body = Data()
    /// Address that finally answered, after redirects.
    public var url: URL?

    var isSuccess: Bool { (200..<300).contains(status) }
    /// Short error name some services send, such as "ExpiredToken".
    var errorCode: String? { (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error }
    /// Explanation for people: ATProto sends it as "message", the others as "error".
    var errorMessage: String? {
        guard let body = try? JSONDecoder().decode(ErrorBody.self, from: body) else { return nil }
        return (body.message ?? body.error)?.nonEmpty
    }
    private struct ErrorBody: Decodable { let error, message: String? }
}

/// Replaced in tests, so they never touch the network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPAnswer
    /// For pages of strangers: reads at most this many bytes.
    func send(_ request: URLRequest, limit: Int) async throws -> HTTPAnswer
}

extension HTTPTransport {
    public func send(_ request: URLRequest, limit: Int) async throws -> HTTPAnswer {
        var answer = try await send(request)
        answer.body = Data(answer.body.prefix(limit))
        return answer
    }
}

public final class URLSessionTransport: NSObject, HTTPTransport, URLSessionTaskDelegate {
    private let session: URLSession

    public override init() {
        // Ephemeral: no cookies, no answers on disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["User-Agent": "FeedHafen"]
        session = URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> HTTPAnswer {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request, delegate: self) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch { throw AccountError.noConnection }
        return try Self.answer(response, data)
    }

    public func send(_ request: URLRequest, limit: Int) async throws -> HTTPAnswer {
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: self)
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count >= limit { break }
            }
            bytes.task.cancel()
            return try Self.answer(response, data)
        } catch { throw AccountError.noConnection }
    }

    private static func answer(_ response: URLResponse, _ data: Data) throws -> HTTPAnswer {
        guard let http = response as? HTTPURLResponse else { throw AccountError.noConnection }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields { headers["\(name)".lowercased()] = "\(value)" }
        return HTTPAnswer(status: http.statusCode, headers: headers, body: data, url: http.url)
    }

    /// Secrets must not follow a redirect to another server or to an unencrypted address.
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        guard request.url?.scheme == "https" else { return nil }
        let original = task.originalRequest
        let isPlain = original?.httpMethod == "GET" && original?.value(forHTTPHeaderField: "Authorization") == nil
        return isPlain || original?.url?.host() == request.url?.host() ? request : nil
    }
}

extension URLRequest {
    static func get(_ base: URL, _ path: String, _ query: [String: String] = [:]) throws -> URLRequest {
        URLRequest(url: try address(base, path, query))
    }

    /// For names that occur several times.
    static func get(_ base: URL, _ path: String, items: [URLQueryItem]) throws -> URLRequest {
        URLRequest(url: try address(base, path, items: items))
    }

    static func delete(_ base: URL, _ path: String) throws -> URLRequest {
        var request = URLRequest(url: try address(base, path, [:]))
        request.httpMethod = "DELETE"
        return request
    }

    static func post(_ base: URL, _ path: String) throws -> URLRequest {
        var request = URLRequest(url: try address(base, path, [:]))
        request.httpMethod = "POST"
        return request
    }

    static func post(_ base: URL, _ path: String, _ values: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: try address(base, path, [:]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(values)
        return request
    }

    static func address(_ base: URL, _ path: String, _ query: [String: String]) throws -> URL {
        try address(base, path, items: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    static func address(_ base: URL, _ path: String, items: [URLQueryItem]) throws -> URL {
        guard base.scheme == "https", var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw AccountError.invalidInput }
        parts.path = path
        if !items.isEmpty {
            parts.queryItems = items
            // URLComponents leaves "+" alone, servers read it as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else { throw AccountError.invalidInput }
        return url
    }
}

extension HTTPTransport {
    /// Sends and decodes; a refusal (4xx) becomes the given error.
    func json<Value: Decodable>(_ type: Value.Type, _ request: URLRequest, refused: AccountError) async throws -> Value {
        let answer = try await send(request)
        try answer.check(refused: refused)
        guard let value = try? JSONDecoder().decode(type, from: answer.body) else { throw AccountError.unsupportedServer }
        return value
    }
}

extension HTTPAnswer {
    func check(refused: AccountError) throws {
        switch status {
        case 200..<300: return
        case 429: throw AccountError.rateLimited
        case 400..<500: throw refused
        default: throw AccountError.serverProblem(status: status)
        }
    }
}
