import CoreGraphics
import Foundation

/// Preview of a linked page, attached to posts on Bluesky and Eurosky (A13, D-012).
public struct LinkPreview: Sendable, Equatable, Identifiable {
    public let id = UUID()
    /// As written in the text.
    public let link: String
    public var card: LinkCard
    public var image: Data?

    public func thumbnail() async -> CGImage? {
        guard let image else { return nil }
        return await Task.detached { ImagePreparation.thumbnail(image, longestEdge: 300) }.value
    }

    private static let pageLimit = 1_000_000, imageLimit = 8_000_000

    /// Reads the page itself, without credentials. Nil if it offers nothing to show.
    /// - Parameter withImage: false only names the address of the picture.
    static func load(_ link: String, _ transport: any HTTPTransport, withImage: Bool = true) async -> LinkPreview? {
        guard let url = safeWebURL(link), let page = reachable(url) else { return nil }
        guard let answer = try? await transport.send(request(page, "text/html"), limit: pageLimit), answer.isSuccess,
              answer.headers["content-type"].map({ $0.lowercased().contains("html") }) ?? true else { return nil }
        let found = await Task.detached { read(answer.body, charset: answer.headers["content-type"]) }.value
        guard let title = found.title else { return nil }
        var preview = LinkPreview(link: link, card: LinkCard(url: url, title: String(title.prefix(300)), summary: String((found.summary ?? "").prefix(1000))))
        guard let address = found.image, let relative = URL(string: address, relativeTo: answer.url ?? page)?.absoluteURL, let source = reachable(relative) else { return preview }
        guard withImage else {
            preview.card.imageURL = source
            return preview
        }
        if let image = try? await transport.send(request(source, "image/*"), limit: imageLimit + 1), image.isSuccess, image.body.count <= imageLimit,
           ImagePreparation.aspectRatio(image.body) != nil { preview.image = image.body }
        return preview
    }

    private static func request(_ url: URL, _ type: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(type, forHTTPHeaderField: "Accept")
        return request
    }

    /// Only public servers: a page must not make the app fetch and publish something from the local network.
    static func reachable(_ url: URL) -> URL? {
        guard safeWebURL(url.absoluteString) != nil, url.user() == nil, let host = url.host()?.lowercased(), host.contains("."), !host.contains(":"),
              !host.hasSuffix(".local"), !host.hasSuffix(".internal"), host.split(separator: ".").last?.allSatisfy(\.isNumber) == false,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.scheme = "https"
        parts.fragment = nil
        return parts.url
    }

    static func read(_ data: Data, charset: String?) -> (title: String?, summary: String?, image: String?) {
        let isLatin = charset?.lowercased().contains("8859-1") == true
        // The limit may have cut a character in half, so faulty bytes are replaced.
        let html = isLatin ? String(data: data, encoding: .windowsCP1252) ?? "" : String(decoding: data, as: UTF8.self)
        var values: [String: String] = [:]
        for tag in html.matches(of: #/(?i)<meta\s(?:"[^"]*"|'[^']*'|[^>"'])*>/#) {
            var name: String?, content: String?
            for attribute in tag.output.matches(of: #/(?i)\s(property|name|content)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#) {
                let value = String(attribute.2 ?? attribute.3 ?? attribute.4 ?? "")
                if attribute.1.lowercased() == "content" { content = value } else { name = value.lowercased() }
            }
            if let name, let content = content.map(clean), !content.isEmpty, values[name] == nil { values[name] = content }
        }
        let title = html.firstMatch(of: #/(?is)<title[^>]*>(.*?)<\/title>/#).map { clean(String($0.1)) }?.nonEmpty
        return (values["og:title"] ?? values["twitter:title"] ?? title, values["og:description"] ?? values["twitter:description"] ?? values["description"], values["og:image"] ?? values["twitter:image"])
    }

    private static func clean(_ text: String) -> String {
        HTMLText.decodeEntities(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
