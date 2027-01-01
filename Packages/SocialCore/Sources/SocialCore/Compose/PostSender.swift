import Foundation

public enum SendProblem: Error, Equatable, Sendable {
    /// Certainly not sent.
    case notSent(AccountError)
    /// Certainly not sent; with the words of the service, if it gave any.
    case refused(String?)
    case unreadableImage
    /// The author does not allow this account to quote.
    case quoteNotAllowed
    /// The connection broke or the server failed while sending: it may have arrived.
    case unclear
}

struct OutgoingPost: Sendable {
    var text: String
    var warning: String?
    var visibility: Visibility
    /// What the service returned for each uploaded picture.
    var images: [UploadedImage] = []
    var card: LinkPreview?
    var cardImage: UploadedImage?
    var poll: PollDraft?
    var parent: Post?
    var quoted: Post?
    var language: String?
    /// Nil: the server decides by itself.
    var hidesPictures: Bool?
    var replies: ReplyRule?
    var quotes: QuoteRule?
    /// The same for every attempt with the same content, so the service can recognize a repetition.
    var key: UUID
    var recordKey: String
    var isRepetition = false
}

struct UploadedImage: Sendable, Equatable {
    /// Mastodon and Pixelfed: number. ATProto: description of the file as JSON.
    var reference: Data
    var altText: String
    var width, height: Int
}

/// Uploads pictures and sends posts and replies (A5, A13).
struct PostSender: Sendable {
    let account: Account
    let session: AccountSession
    var pollDelay = Duration.seconds(1)

    private var did: String { String(account.id.dropFirst("atproto:".count)) }

    // MARK: Pictures

    func upload(_ data: Data, altText: String, rules: ComposeRules) async throws -> UploadedImage {
        guard let image = await Task.detached(operation: { ImagePreparation.prepare(data, maxBytes: rules.maxImageBytes, maxPixels: rules.maxImagePixels) }).value
        else { throw SendProblem.unreadableImage }
        do {
            let reference: Data
            switch account.service.network {
            case .activityPub: reference = Data(try await uploadMastodon(image, altText).utf8)
            case .atProto:
                var request = try URLRequest.post(account.server, "/xrpc/com.atproto.repo.uploadBlob")
                request.setValue(image.mimeType, forHTTPHeaderField: "Content-Type")
                request.httpBody = image.data
                request.timeoutInterval = 120
                let answer = try await session.send(request)
                try Self.checkRefusal(answer)
                guard let json = try? JSONSerialization.jsonObject(with: answer.body) as? [String: Any], let blob = json["blob"] as? [String: Any]
                else { throw AccountError.unsupportedServer }
                reference = try JSONSerialization.data(withJSONObject: blob)
            }
            return UploadedImage(reference: reference, altText: altText, width: image.width, height: image.height)
        } catch let error as AccountError { throw SendProblem.notSent(error) }
    }

    private func uploadMastodon(_ image: PreparedImage, _ altText: String) async throws -> String {
        struct Answer: Decodable {
            let id: String
            enum CodingKeys: CodingKey { case id }
            init(from decoder: Decoder) throws { id = try decoder.container(keyedBy: CodingKeys.self).identifier(.id) }
        }
        let boundary = "feedhafen-\(UUID().uuidString)"
        var body = Data()
        if !altText.isEmpty { body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"description\"\r\n\r\n\(altText)\r\n".utf8) }
        let ending = image.mimeType == "image/png" ? "png" : "jpg"
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"image.\(ending)\"\r\nContent-Type: \(image.mimeType)\r\n\r\n".utf8)
        body += image.data + Data("\r\n--\(boundary)--\r\n".utf8)

        var request = try URLRequest.post(account.server, account.service == .pixelfed ? "/api/v1/media" : "/api/v2/media")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 120
        let answer = try await session.send(request)
        try Self.checkRefusal(answer)
        guard let id = try? JSONDecoder().decode(Answer.self, from: answer.body).id else { throw AccountError.unsupportedServer }
        if answer.status == 202 {
            // Still being processed; it cannot be attached before that is done.
            for attempt in 0... {
                guard attempt < 60 else { throw AccountError.serverProblem(status: 202) }
                try await Task.sleep(for: pollDelay)
                let state = try await session.send(.get(account.server, "/api/v1/media/\(try ConversationSource.number(id))"))
                try Self.checkRefusal(state)
                if state.status == 200 { break }
            }
        }
        return id
    }

    /// A refusal in the words of the service.
    private static func checkRefusal(_ answer: HTTPAnswer) throws {
        if (400..<500).contains(answer.status), answer.status != 429 { throw SendProblem.refused(answer.errorMessage) }
        try answer.check(refused: .notAllowed)
    }

    // MARK: Sending

    /// - Returns: the new post, if the service shows it already.
    func send(_ post: OutgoingPost) async throws -> Post? {
        switch account.service.network {
        case .activityPub: try await sendMastodon(post)
        case .atProto: try await sendATProto(post)
        }
    }

    /// From here on a missing answer no longer means that nothing happened.
    private func deliver(_ request: URLRequest) async throws -> HTTPAnswer {
        let answer: HTTPAnswer
        do { answer = try await session.send(request) }
        catch AccountError.loginExpired { throw SendProblem.notSent(.loginExpired) }
        catch { throw SendProblem.unclear }
        switch answer.status {
        case 200..<300: return answer
        case 429: throw SendProblem.notSent(.rateLimited)
        case 409: throw SendProblem.unclear // an earlier attempt is still running
        case 400..<500: throw SendProblem.refused(answer.errorMessage)
        default: throw SendProblem.unclear
        }
    }

    private func sendMastodon(_ post: OutgoingPost) async throws -> Post? {
        struct Body: Encodable {
            struct Poll: Encodable { let options: [String], expires_in: Int, multiple: Bool }
            let poll: Poll?, quoted_status_id: String?
            let status: String, media_ids: [String]?, in_reply_to_id: String?, visibility: String, spoiler_text: String?, sensitive: Bool?
            let language, quote_approval_policy: String?
        }
        var parent: String?
        if let answered = post.parent {
            guard case .mastodon(let id) = answered.reference else { throw SendProblem.notSent(.postNotFoundThere) }
            parent = id
        }
        // Not every server recognizes its own users by the full handle.
        let host = account.server.host() ?? ""
        let text = post.text.replacing(#/(@[A-Za-z0-9_]+(?:[.-][A-Za-z0-9_]+)*)@([A-Za-z0-9.-]*[A-Za-z0-9])/#) { $0.2.lowercased() == host ? String($0.1) : String($0.0) }
        var quoted: String?
        if let original = post.quoted {
            guard case .mastodon(let id) = original.reference else { throw SendProblem.notSent(.postNotFoundThere) }
            quoted = id
        }
        let body = Body(poll: post.poll.map { .init(options: $0.answers, expires_in: $0.duration, multiple: $0.allowsSeveral) }, quoted_status_id: quoted,
                        status: text, media_ids: post.images.isEmpty ? nil : post.images.map { String(decoding: $0.reference, as: UTF8.self) },
                        in_reply_to_id: parent, visibility: post.visibility.mastodonName, spoiler_text: post.warning, sensitive: post.warning != nil ? true : post.hidesPictures,
                        language: account.service == .mastodon ? post.language : nil, quote_approval_policy: post.quotes?.rawValue)
        var request = try URLRequest.post(account.server, "/api/v1/statuses", body)
        request.setValue(post.key.uuidString, forHTTPHeaderField: "Idempotency-Key")
        let answer = try await deliver(request)
        return (try? JSONDecoder().decode(MastodonStatus.self, from: answer.body)).map(MastodonMapping(host: host).post)
    }

    private func sendATProto(_ post: OutgoingPost) async throws -> Post? {
        let collection = "app.bsky.feed.post", uri = "at://\(did)/\(collection)/\(post.recordKey)"
        if post.isRepetition {
            let answer: HTTPAnswer
            do { answer = try await session.send(.get(account.server, "/xrpc/com.atproto.repo.getRecord", ["repo": did, "collection": collection, "rkey": post.recordKey])) }
            catch { throw SendProblem.unclear }
            if answer.isSuccess { return await find(uri) }
            // Anything but a clear "not there" leaves the question open.
            guard answer.status == 400 || answer.status == 404 else { throw SendProblem.unclear }
        }

        let now = Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        var record: [String: Any] = ["$type": collection, "text": post.text, "createdAt": now]
        if let language = post.language { record["langs"] = [language] }
        let marks = try await facets(post.text)
        if !marks.isEmpty { record["facets"] = marks }
        if let parent = post.parent { record["reply"] = try await reply(to: parent) }
        var embed: [String: Any]?
        if !post.images.isEmpty {
            embed = ["$type": "app.bsky.embed.images", "images": try post.images.map { image in
                ["image": try JSONSerialization.jsonObject(with: image.reference), "alt": image.altText, "aspectRatio": ["width": image.width, "height": image.height]] as [String: Any]
            }] as [String: Any]
        } else if let preview = post.card {
            var card: [String: Any] = ["uri": preview.link, "title": preview.card.title, "description": preview.card.summary]
            if let image = post.cardImage { card["thumb"] = try JSONSerialization.jsonObject(with: image.reference) }
            embed = ["$type": "app.bsky.embed.external", "external": card]
        }
        if let original = post.quoted {
            guard case .atProto(let quotedURI, let cid) = original.reference else { throw SendProblem.notSent(.postNotFoundThere) }
            let quote: [String: Any] = ["$type": "app.bsky.embed.record", "record": ["uri": quotedURI, "cid": cid]]
            embed = embed.map { ["$type": "app.bsky.embed.recordWithMedia", "record": quote, "media": $0] } ?? quote
        }
        if let embed { record["embed"] = embed }
        let gates = Self.gates(post, uri: uri, now: now)
        var request = try URLRequest.post(account.server, gates.isEmpty ? "/xrpc/com.atproto.repo.createRecord" : "/xrpc/com.atproto.repo.applyWrites")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if gates.isEmpty {
            request.httpBody = try JSONSerialization.data(withJSONObject: ["repo": did, "collection": collection, "rkey": post.recordKey, "record": record])
        } else {
            // All or nothing, so the post is never visible without its rules.
            let writes = ([record] + gates).map { value in
                ["$type": "com.atproto.repo.applyWrites#create", "collection": value["$type"] ?? "", "rkey": post.recordKey, "value": value] as [String: Any]
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: ["repo": did, "writes": writes] as [String: Any])
        }
        _ = try await deliver(request)
        return await find(uri)
    }

    /// Who may answer and quote are records of their own, with the same key as the post.
    private static func gates(_ post: OutgoingPost, uri: String, now: String) -> [[String: Any]] {
        var gates: [[String: Any]] = []
        if let rule = post.replies, !rule.isEveryone {
            let names: [(ReplyRule.Group, String)] = [(.mentioned, "mentionRule"), (.followers, "followerRule"), (.following, "followingRule")]
            var allowed: [[String: String]] = names.filter { rule.groups.contains($0.0) }.map { ["$type": "app.bsky.feed.threadgate#\($0.1)"] }
            allowed += rule.lists.map { ["$type": "app.bsky.feed.threadgate#listRule", "list": $0] }
            gates.append(["$type": "app.bsky.feed.threadgate", "post": uri, "allow": allowed, "createdAt": now])
        }
        if post.quotes == .nobody {
            gates.append(["$type": "app.bsky.feed.postgate", "post": uri, "embeddingRules": [["$type": "app.bsky.feed.postgate#disableRule"]], "createdAt": now])
        }
        return gates
    }

    /// The new post as the service shows it; right after sending it may not know it yet.
    private func find(_ uri: String) async -> Post? {
        guard let answer = try? await session.send(.get(account.server, "/xrpc/app.bsky.feed.getPosts", ["uris": uri])), answer.isSuccess else { return nil }
        struct Found: Decodable { let posts: [Lossy<ATProtoPostView>] }
        return (try? JSONDecoder().decode(Found.self, from: answer.body))?.posts.first?.value.map(ATProtoMapping().post)
    }

    /// A reply names the post it answers and the beginning of the conversation.
    private func reply(to parent: Post) async throws -> [String: Any] {
        guard case .atProto(let uri, _) = parent.reference else { throw SendProblem.notSent(.postNotFoundThere) }
        struct Answer: Decodable {
            struct Reference: Codable { let uri, cid: String }
            struct Record: Decodable { struct Reply: Decodable { let root: Reference }; let reply: Reply? }
            struct Item: Decodable { let uri, cid: String; let record: Record }
            let posts: [Item]
        }
        let answer: HTTPAnswer
        do {
            answer = try await session.send(.get(account.server, "/xrpc/app.bsky.feed.getPosts", ["uris": uri]))
            try answer.check(refused: .postDeleted)
        } catch let error as AccountError { throw SendProblem.notSent(error) }
        guard let found = try? JSONDecoder().decode(Answer.self, from: answer.body) else { throw SendProblem.notSent(.unsupportedServer) }
        guard let item = found.posts.first(where: { $0.uri == uri }) else { throw SendProblem.notSent(.postDeleted) }
        let root = item.record.reply?.root ?? .init(uri: item.uri, cid: item.cid)
        return ["root": ["uri": root.uri, "cid": root.cid], "parent": ["uri": item.uri, "cid": item.cid]]
    }

    private func facets(_ text: String) async throws -> [[String: Any]] {
        var result: [[String: Any]] = []
        for mark in TextMark.find(in: text) {
            let feature: [String: Any]
            switch mark.kind {
            case .link(let address): feature = ["$type": "app.bsky.richtext.facet#link", "uri": address]
            case .tag(let tag): feature = ["$type": "app.bsky.richtext.facet#tag", "tag": tag]
            case .mention(let handle):
                // An unknown name stays plain text.
                struct Identity: Decodable { let did: String }
                guard let answer = try? await session.send(.get(account.server, "/xrpc/com.atproto.identity.resolveHandle", ["handle": handle])), answer.isSuccess,
                      let identity = try? JSONDecoder().decode(Identity.self, from: answer.body) else { continue }
                feature = ["$type": "app.bsky.richtext.facet#mention", "did": identity.did]
            }
            result.append(["index": ["byteStart": mark.start, "byteEnd": mark.end], "features": [feature]])
        }
        return result
    }

    /// Time-ordered key as ATProto expects it.
    static func recordKey(_ date: Date = .now) -> String {
        let letters = Array("234567abcdefghijklmnopqrstuvwxyz")
        let value = UInt64(date.timeIntervalSince1970 * 1_000_000) << 10 | UInt64.random(in: 0..<1024)
        return String((0..<13).map { letters[Int(value >> UInt64(60 - 5 * $0) & 31)] })
    }
}
