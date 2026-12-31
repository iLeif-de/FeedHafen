import Foundation
@testable import SocialCore
import Testing

private func person(_ id: String, _ acct: String) -> String {
    #"{"id":"\#(id)","username":"\#(acct)","acct":"\#(acct)","display_name":"Name \#(id)","note":"<p>Hello</p>","statuses_count":3,"followers_count":10,"following_count":4}"#
}
private func relation(_ following: Bool, requested: Bool = false) -> String {
    #"{"id":"7","following":\#(following),"requested":\#(requested),"followed_by":true,"notifying":false}"#
}
private func status(_ id: Int) -> String {
    #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:00Z","account":\#(person("7", "ben")),"content":"x","visibility":"public","favourites_count":1}"#
}
private let benDID = "did:plc:bbbbbbbbbbbbbbbbbbbbbbbb"
private let followURI = "at://\(did)/app.bsky.graph.follow/f1"
private func atPerson(_ viewer: String = "{}") -> String {
    #"{"did":"\#(benDID)","handle":"ben.example","displayName":"Ben","description":"Hi","postsCount":3,"followersCount":10,"followsCount":4,"viewer":\#(viewer)}"#
}
/// What Bluesky says about a person, with the rule on who may be told about new posts.
private func atPerson(_ viewer: String, rule: String) -> String {
    atPerson(viewer).dropLast() + #","associated":{"activitySubscription":{"allowSubscriptions":"\#(rule)"}}}"#
}
private func author(_ id: String, _ handle: String) -> Author { Author(id: id, name: "B", handle: handle) }

@MainActor struct ProfileTests {
    @MainActor struct Setup {
        let detail: Detail, reactions: Reactions, transport: FakeTransport, id: Account.ID
        func query(_ path: String) -> [String: String] {
            let url = transport.requests.withLock { $0.last { $0.url!.path() == path }?.url }
            let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }) { a, _ in a }
        }
        func openProfile(_ author: Author) async throws -> ProfileModel {
            detail.openProfile(author, through: [id], startsOver: true)
            guard case .profile(let model)? = detail.page else { throw AccountError.accountNotFound }
            await model.finishLoading()
            return model
        }
        func openPeople(_ kind: PeopleKind) async throws -> PeopleModel {
            detail.openPeople(kind, through: [id])
            guard case .people(let model)? = detail.page else { throw AccountError.accountNotFound }
            await model.finishLoading()
            return model
        }
    }

    private func setUp(_ service: Service, rights: String? = nil, _ handler: @escaping @Sendable (URLRequest) async throws -> HTTPAnswer) throws -> Setup {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let id = service.network == .atProto ? atID : "activitypub:m.example/1"
        var account = Account(id: id, service: service, server: URL(string: "https://m.example")!, handle: "me@m.example", name: "Me")
        account.scopes = rights
        try JSONEncoder().encode([account]).write(to: file)
        let secrets = MemoryCredentials()
        try secrets.save(Credentials(accessToken: "t"), for: id)
        let transport = FakeTransport(handler)
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        let stream = HomeStream(store: store, cache: nil), detail = Detail(accounts: store, stream: stream)
        return Setup(detail: detail, reactions: Reactions(accounts: store, stream: stream, detail: detail, watchesNetwork: false), transport: transport, id: id)
    }

    // MARK: Mastodon and Pixelfed

    private func mastodon(_ service: Service = .mastodon, follow: String = relation(true), rights: String? = nil, extra: @escaping @Sendable (URLRequest) -> HTTPAnswer? = { _ in nil }) throws -> Setup {
        try setUp(service, rights: rights) { request in
            if let answer = extra(request) { return answer }
            switch request.url!.path() {
            case "/api/v1/accounts/lookup": return ok(request.url!.query()!.contains("acct=me") ? person("1", "me") : person("7", "ben"))
            case "/api/v1/accounts/relationships": return ok("[\(relation(false))]")
            case "/api/v1/accounts/7/statuses", "/api/v1/accounts/1/statuses":
                return ok(request.url!.query()!.contains("max_id") ? "[]" : "[\(status(9)),\(status(8))]")
            case "/api/v1/accounts/7/follow", "/api/v1/accounts/7/unfollow": return ok(follow)
            default: return HTTPAnswer(status: 404)
            }
        }
    }

    @Test func showsPersonRelationAndPosts() async throws {
        let setup = try mastodon()
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        #expect(setup.query("/api/v1/accounts/lookup") == ["acct": "ben"], "own users are looked up without the host")
        #expect(setup.query("/api/v1/accounts/relationships") == ["id[]": "7"])
        #expect(setup.query("/api/v1/accounts/7/statuses")["exclude_replies"] == "true")
        #expect(model.profile?.relation == Relation(followsMe: true))
        #expect(model.profile?.followers == 10)
        #expect(model.profile.map { String($0.about.characters) } == "Hello")
        #expect(model.entries.count == 2)
        #expect(model.problem == nil)
    }

    @Test func otherServersKeepTheirHost() async throws {
        let setup = try mastodon()
        _ = try await setup.openProfile(author("ben@other.example", "ben@other.example"))
        #expect(setup.query("/api/v1/accounts/lookup") == ["acct": "ben@other.example"])
    }

    @Test func ownProfileHasNoFollowButtonButReplies() async throws {
        let setup = try mastodon()
        let model = try await setup.openProfile(author("me@m.example", "me@m.example"))
        #expect(model.profile?.isOwn == true)
        #expect(setup.query("/api/v1/accounts/1/statuses")["exclude_replies"] == nil)
        #expect(!setup.transport.paths.contains("/api/v1/accounts/relationships"))
        let before = setup.transport.paths.count
        await setup.reactions.setFollow(true, on: model)
        #expect(setup.transport.paths.count == before)
    }

    @Test func pixelfedContinuesBelowTheLastPostAndEnds() async throws {
        let setup = try mastodon(.pixelfed)
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        #expect(model.hasMore)
        model.loadMore()
        await model.finishLoading()
        #expect(setup.query("/api/v1/accounts/7/statuses")["max_id"] == "8")
        #expect(!model.hasMore)
        #expect(model.entries.count == 2)
    }

    @Test func repeatedPagesDoNotLoadForever() async throws {
        let setup = try mastodon { request in
            guard request.url!.path().hasSuffix("/statuses") else { return nil }
            let next = request.url!.query()!.contains("max_id=5") ? 6 : 5
            return HTTPAnswer(status: 200, headers: ["link": "<https://m.example/x?max_id=\(next)>; rel=\"next\""], body: Data("[\(status(9))]".utf8))
        }
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        #expect(model.hasMore)
        model.loadMore()
        await model.finishLoading()
        #expect(!model.hasMore)
        #expect(model.entries.count == 1)
    }

    @Test func followAndUnfollow() async throws {
        let setup = try mastodon { $0.url!.path().hasSuffix("/unfollow") ? ok(relation(false)) : nil }
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        await setup.reactions.setFollow(true, on: model)
        #expect(setup.transport.paths.last == "/api/v1/accounts/7/follow")
        #expect(model.profile?.relation?.isFollowing == true)
        #expect(model.profile?.followers == 11)
        await setup.reactions.setFollow(false, on: model)
        #expect(setup.transport.paths.last == "/api/v1/accounts/7/unfollow")
        #expect(model.profile?.relation?.isFollowing == false)
        #expect(model.profile?.followers == 10)
    }

    @Test func followingFromAMenuAsksFirstAndUpdatesOpenPages() async throws {
        let setup = try mastodon()
        let page = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        let before = setup.transport.paths.count
        let model = try #require(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]))
        #expect(model.profile?.relation?.isFollowing == false)
        #expect(Array(setup.transport.paths.dropFirst(before)) == ["/api/v1/accounts/lookup", "/api/v1/accounts/relationships"], "no posts, nothing changed yet")
        await setup.reactions.setFollow(true, on: model)
        #expect(page.profile?.relation?.isFollowing == true)
        #expect(page.profile?.followers == 11)
        #expect(model.profile?.followers == 11)
    }

    @Test func unknownPersonInAMenuIsReported() async throws {
        let setup = try mastodon { $0.url!.path().hasSuffix("lookup") ? HTTPAnswer(status: 503) : nil }
        #expect(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]) == nil)
        #expect(setup.reactions.failure == .serverProblem(status: 503))
    }

    @Test func ownProfilePageHasAnAddress() {
        let server = URL(string: "https://m.example")!
        #expect(Account(id: "activitypub:m.example/1", service: .pixelfed, server: server, handle: "me@m.example", name: "").webURL?.absoluteString == "https://m.example/@me")
        #expect(Account(id: atID, service: .eurosky, server: server, handle: "me.example", name: "").webURL?.absoluteString == "https://bsky.app/profile/\(did)")
    }

    @Test func lockedPersonIsOnlyRequested() async throws {
        let setup = try mastodon(follow: relation(false, requested: true))
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        await setup.reactions.setFollow(true, on: model)
        #expect(model.profile?.relation == Relation(isRequested: true, followsMe: true))
        #expect(model.profile?.followers == 10)
    }

    @Test func refusalChangesNothing() async throws {
        let setup = try mastodon { $0.url!.path().hasSuffix("/follow") ? HTTPAnswer(status: 403) : nil }
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        await setup.reactions.setFollow(true, on: model)
        #expect(setup.reactions.failure == .notAllowed)
        #expect(model.profile?.relation?.isFollowing == false)
        #expect(!model.isChangingFollow)
    }

    @Test func unknownPerson() async throws {
        let setup = try mastodon { $0.url!.path().hasSuffix("/lookup") ? HTTPAnswer(status: 404) : nil }
        #expect(try await setup.openProfile(author("x@m.example", "x@m.example")).problem == .accountNotFound)
    }

    @Test func reactionShowsInTheProfile() async throws {
        let setup = try mastodon { $0.url!.path().hasSuffix("/favourite") ? ok("{}") : nil }
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        await setup.reactions.toggle(.like, on: .init(accountID: setup.id, post: model.entries[0].post))
        #expect(model.entries[0].post.viewer.isLiked)
        #expect(model.entries[0].post.counts.likes == 2)
        #expect(!model.entries[1].post.viewer.isLiked)
    }

    @Test(arguments: [
        (Service.mastodon, #"<https://m.example/x?limit=40&max_id=55>; rel="next", <https://m.example/x?since_id=99>; rel="prev""#, "max_id", "55"),
        (.pixelfed, #"<https://m.example/x?limit=40&cursor=abc>; rel="prev""#, "cursor", "abc"),
    ])
    func peopleComeInPages(service: Service, link: String, parameter: String, value: String) async throws {
        let setup = try mastodon(service) { request in
            guard request.url!.path().hasSuffix("/followers") else { return nil }
            return request.url!.query()!.contains("\(parameter)=\(value)")
                ? ok("[\(person("3", "c")),\(person("4", "d@other.example"))]")
                : HTTPAnswer(status: 200, headers: ["link": link], body: Data("[\(person("2", "b")),\(person("3", "c"))]".utf8))
        }
        let profile = try #require(try await setup.openProfile(author("ben@m.example", "ben@m.example")).profile)
        let model = try await setup.openPeople(.followers(profile))
        #expect(model.hasMore)
        #expect(!model.isIncomplete)
        model.loadMore()
        await model.finishLoading()
        #expect(model.people.map(\.handle) == ["b@m.example", "c@m.example", "d@other.example"])
        #expect(model.isIncomplete, "3 of 10")
    }

    // MARK: Asking the origin server (A9)

    private func remotePost(_ id: String = "https://web.far.example/users/z/statuses/500", visibility: Visibility = .everyone) -> Post {
        var post = Post(id: id, reference: .mastodon(id: "9"), author: author("z@far.example", "z@far.example"), createdAt: .distantPast, text: "x", visibility: visibility)
        post.counts = Counts(reposts: 3)
        return post
    }
    private nonisolated static func far(_ id: String, _ acct: String, _ url: String) -> String {
        #"{"id":"\#(id)","acct":"\#(acct)","url":"\#(url)"}"#
    }

    @Test func originCompletesTheListWithoutCredentials() async throws {
        let setup = try mastodon { request in
            switch (request.url!.host()!, request.url!.path()) {
            case ("m.example", "/api/v1/statuses/9/reblogged_by"): ok("[\(Self.far("1", "b@far.example", "https://web.far.example/@b"))]")
            case ("web.far.example", "/api/v1/statuses/500/reblogged_by"):
                ok("[\(Self.far("70", "b", "https://web.far.example/@b")),\(Self.far("71", "c", "https://web.far.example/@c")),\(Self.far("72", "d@m.example", "https://m.example/@d"))]")
            default: nil
            }
        }
        let model = try await setup.openPeople(.reposts(remotePost()))
        #expect(model.people.map(\.handle) == ["b@far.example", "c@far.example", "d@m.example"], "no doubles, right hosts")
        #expect(!model.isIncomplete)
        let foreign = setup.transport.requests.withLock { $0.filter { $0.url!.host() == "web.far.example" } }
        #expect(foreign.count == 1)
        #expect(foreign.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func silentOriginLeavesTheNote() async throws {
        let setup = try mastodon { request in
            request.url!.host() == "m.example" && request.url!.path().hasSuffix("/reblogged_by") ? ok("[\(person("2", "b"))]") : HTTPAnswer(status: 401)
        }
        let model = try await setup.openPeople(.reposts(remotePost()))
        #expect(model.people.count == 1)
        #expect(model.problem == nil)
        #expect(model.isIncomplete)
    }

    @Test(arguments: ["https://m.example/users/z/statuses/500", "http://far.example/statuses/500", "https://127.0.0.1/statuses/500", "https://localhost/statuses/500",
                      "https://far.example:8443/statuses/500", "https://far.example/statuses/abc", "m.example#5"])
    func otherAddressesAreNotAsked(id: String) {
        let account = Account(id: "a", service: .mastodon, server: URL(string: "https://m.example")!, handle: "h", name: "n")
        #expect(OriginServer(of: remotePost(id), askedBy: account, transport: FakeTransport { _ in ok("[]") }) == nil)
    }

    @Test func nonPublicPostsAreNotMentionedElsewhere() {
        let account = Account(id: "a", service: .mastodon, server: URL(string: "https://m.example")!, handle: "h", name: "n")
        #expect(OriginServer(of: remotePost(visibility: .followers), askedBy: account, transport: FakeTransport { _ in ok("[]") }) == nil)
        #expect(OriginServer(of: remotePost(), askedBy: account, transport: FakeTransport { _ in ok("[]") }) != nil)
    }

    @Test(arguments: [("c@far.example", true), ("cc@far.example", false)])
    func serverFetchesUnknownPeople(found: String, isSame: Bool) async throws {
        let setup = try mastodon { request in
            switch request.url!.path() {
            case "/api/v1/accounts/lookup": HTTPAnswer(status: 404)
            case "/api/v2/search": ok(#"{"accounts":[\#(person("7", found))],"statuses":[]}"#)
            default: nil
            }
        }
        let model = try await setup.openProfile(author("c@far.example", "c@far.example"))
        #expect(setup.query("/api/v2/search")["q"] == "@c@far.example")
        #expect((model.profile != nil) == isSame)
        #expect(model.problem == (isSame ? nil : .accountNotFound))
    }

    @Test func accountsFromBeforeLackRights() throws {
        let old = #"{"id":"a","service":"mastodon","server":"https://m.example","handle":"h","name":"n","needsLogin":false}"#
        #expect(try JSONDecoder().decode(Account.self, from: Data(old.utf8)).lacksRights)
        #expect(!Account(id: atID, service: .bluesky, server: URL(string: "https://b.example")!, handle: "h", name: "n").lacksRights)
    }

    // MARK: New posts of a person (A29)

    private func sent(_ setup: Setup, _ path: String) throws -> [[String: Any]] {
        try setup.transport.requests.withLock { $0 }.filter { $0.url!.path() == path }.map { try #require(try JSONSerialization.jsonObject(with: $0.httpBody ?? Data("{}".utf8)) as? [String: Any]) }
    }

    @Test func bellAtMastodon() async throws {
        let setup = try mastodon { request in
            switch request.url!.path() {
            case "/api/v1/accounts/relationships": return ok(#"[{"id":"7","following":true,"followed_by":false,"notifying":false}]"#)
            case "/api/v1/accounts/7/follow":
                let isOn = String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("true")
                return ok(#"{"id":"7","following":true,"followed_by":false,"notifying":\#(isOn)}"#)
            case "/api/v1/accounts/7/unfollow": return ok(#"{"id":"7","following":false,"followed_by":false,"notifying":false}"#)
            default: return nil
            }
        }
        let page = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        let model = try #require(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]))
        #expect(model.profile?.relation?.bell == .off)
        await setup.reactions.setNotify(true, on: model)
        #expect(model.profile?.relation?.bell == .on)
        #expect(page.profile?.relation?.bell == .on, "an open profile shows it too")
        #expect(page.profile?.followers == 10, "nobody new follows")
        await setup.reactions.setNotify(false, on: model)
        #expect(try sent(setup, "/api/v1/accounts/7/follow").map { $0 as? [String: Bool] } == [["notify": true], ["notify": false]])
        #expect(model.profile?.relation?.bell == .off)
        await setup.reactions.setFollow(false, on: model)
        #expect(model.profile?.relation?.bell == .notFollowing)
    }

    @Test func bellNeverFollowsSomebody() async throws {
        let setup = try mastodon()
        let model = try await setup.openProfile(author("ben@m.example", "ben@m.example")), count = setup.transport.paths.count
        #expect(model.profile?.relation?.bell == .notFollowing)
        await setup.reactions.setNotify(true, on: model)
        #expect(setup.transport.paths.count == count)
        #expect(setup.reactions.failure == .notAllowed)
    }

    @Test func pixelfedHasNoBell() async throws {
        let setup = try mastodon(.pixelfed) { $0.url!.path().hasSuffix("/relationships") ? ok(#"[{"id":"7","following":true,"followed_by":true}]"#) : nil }
        #expect(try await setup.openProfile(author("ben@m.example", "ben@m.example")).profile?.relation?.bell == .unsupported)
    }

    @Test func bellAtBluesky() async throws {
        let setup = try setUp(.bluesky) { request in
            request.url!.path() == "/xrpc/app.bsky.actor.getProfile" ? ok(atPerson(#"{"following":"\#(followURI)"}"#)) : ok("{}")
        }
        let model = try #require(await setup.reactions.person(author(benDID, "ben.example"), through: [setup.id]))
        #expect(model.profile?.relation?.bell == .off, "followers may, unless the person says otherwise")
        await setup.reactions.setNotify(true, on: model)
        #expect(model.profile?.relation?.bell == .on)
        await setup.reactions.setNotify(false, on: model)
        #expect(model.profile?.relation?.bell == .off)
        await setup.reactions.setNotify(true, on: model)
        await setup.reactions.setFollow(false, on: model)
        #expect(model.profile?.relation?.bell == .notFollowing)
        let wishes = try sent(setup, "/xrpc/app.bsky.notification.putActivitySubscription")
        #expect(wishes.map { $0["subject"] as? String } == Array(repeating: benDID, count: 4))
        #expect(wishes.map { $0["activitySubscription"] as? [String: Bool] } == [true, false, true, false].map { ["post": $0, "reply": false] }, "unfollowing turns it off")
    }

    @Test(arguments: [
        (#"{"following":"at://x"}"#, "followers", Relation.Bell.off), (#"{"following":"at://x"}"#, "mutuals", .notAllowed),
        (#"{"following":"at://x","followedBy":"at://y"}"#, "mutuals", .off), (#"{"following":"at://x","followedBy":"at://y"}"#, "none", .notAllowed),
        (#"{"followedBy":"at://y"}"#, "followers", .notFollowing),
        (#"{"following":"at://x","activitySubscription":{"post":true,"reply":false}}"#, "none", .on), (#"{"following":"at://x","activitySubscription":{"post":false,"reply":false}}"#, "followers", .off),
    ])
    func whoMayBeToldAtBluesky(viewer: String, rule: String, bell: Relation.Bell) async throws {
        let setup = try setUp(.bluesky) { $0.url!.path().hasSuffix("getProfile") ? ok(atPerson(viewer, rule: rule)) : ok(#"{"feed":[]}"#) }
        #expect(try await setup.openProfile(author(benDID, "ben.example")).profile?.relation?.bell == bell)
    }

    @Test func refusedBellStaysAsItWas() async throws {
        let setup = try setUp(.eurosky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getProfile": ok(atPerson(#"{"following":"\#(followURI)"}"#))
            case "/xrpc/app.bsky.notification.putActivitySubscription": HTTPAnswer(status: 403)
            default: ok("{}")
            }
        }
        let model = try #require(await setup.reactions.person(author(benDID, "ben.example"), through: [setup.id]))
        await setup.reactions.setNotify(true, on: model)
        #expect(setup.reactions.failure == .notAllowed)
        #expect(model.profile?.relation?.bell == .off)
        #expect(!model.isChangingFollow)
    }

    // MARK: Muting and blocking (A27)

    @Test func accountsFromBeforeMutingDoEverythingElse() throws {
        var account = Account(id: "a", service: .mastodon, server: URL(string: "https://m.example")!, handle: "h", name: "n")
        #expect(!account.canRestrict)
        account.scopes = "read write:statuses write:favourites write:follows write:media"
        #expect(!account.lacksRights)
        #expect(!account.canRestrict)
        account.scopes = MastodonLogin.scopes(.mastodon)
        #expect(!account.lacksRights)
        #expect(account.canRestrict)
        var pixelfed = Account(id: "p", service: .pixelfed, server: account.server, handle: "h", name: "n")
        #expect(pixelfed.lacksRights && !pixelfed.canRestrict)
        pixelfed.scopes = "read write follow"
        #expect(!pixelfed.lacksRights && pixelfed.canRestrict)
        #expect(Account(id: atID, service: .eurosky, server: account.server, handle: "h", name: "n").canRestrict)
    }

    private func restricted(muting: Bool = false, blocking: Bool = false) -> String {
        #"{"id":"7","following":false,"followed_by":false,"muting":\#(muting),"blocking":\#(blocking)}"#
    }

    /// Ben wrote 9, Cleo 8, and Cleo shared a post of Ben, he one of hers.
    private func home() -> String {
        func post(_ id: Int, _ who: String, _ inner: String? = nil) -> String {
            #"{"id":"\#(id)","uri":"https://m.example/\#(id)","created_at":"2026-01-01T00:00:\#(id + 10)Z","account":\#(who),"content":"x","visibility":"public","reblog":\#(inner ?? "null")}"#
        }
        let ben = person("7", "ben"), cleo = person("8", "cleo")
        return "[\(post(9, ben)),\(post(8, cleo)),\(post(7, cleo, post(3, ben))),\(post(6, ben, post(2, cleo))),\(post(5, cleo))]"
    }

    @Test(arguments: [(Restriction.mute, "mute"), (.block, "block")])
    func mutingAndBlockingHideThePersonAtOnce(restriction: Restriction, action: String) async throws {
        let home = home(), on = restricted(muting: restriction == .mute, blocking: restriction == .block), off = restricted()
        let note = #"[{"id":"n1","type":"favourite","created_at":"2026-01-01T00:00:00Z","account":\#(person("7", "ben"))},{"id":"n2","type":"follow","created_at":"2026-01-01T00:00:00Z","account":\#(person("8", "cleo"))}]"#
        let setup = try mastodon(rights: MastodonLogin.scopes(.mastodon)) { request in
            switch request.url!.path() {
            case "/api/v1/timelines/home", "/api/v1/timelines/public": ok(request.url!.query()?.contains("max_id") == true ? "[]" : home)
            case "/api/v1/notifications": ok(request.url!.query()?.contains("max_id") == true ? "[]" : note)
            case "/api/v1/accounts/7/\(action)": ok(on)
            case "/api/v1/accounts/7/un\(action)": ok(off)
            default: nil
            }
        }
        await setup.detail.stream.start()
        await setup.detail.notices.start()
        let world = setup.detail.browser.model(.world, of: setup.id)
        world.reload()
        await world.finishLoading()
        #expect(setup.detail.stream.items(in: .home).count == 5)
        #expect(world.entries.count == 5)
        #expect(setup.detail.notices.items.count == 2)

        let model = try #require(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]))
        let page = try await setup.openProfile(author("ben@m.example", "ben@m.example"))
        await setup.reactions.set(restriction, true, on: model)
        #expect(setup.reactions.failure == nil)
        #expect(Restriction.allCases.filter { model.profile?.relation?.has($0) == true } == [restriction])
        #expect(page.profile?.relation?.has(restriction) == true, "an open profile shows it too")
        #expect(page.entries.count == 2, "an open page stays as it is")
        #expect(setup.detail.stream.items(in: .home).map(\.entry.post.author.name) == ["Name 8", "Name 8"])
        #expect(world.entries.count == 2)
        #expect(setup.detail.notices.items.map { $0.person?.name } == ["Name 8"])

        await setup.reactions.set(restriction, false, on: model)
        #expect(model.profile?.relation?.has(restriction) == false)
        #expect(setup.transport.paths.last == "/api/v1/accounts/7/un\(action)")
    }

    @Test func missingRightIsNamedAndNothingIsSent() async throws {
        let setup = try mastodon(rights: "read write:follows write:media")
        let model = try #require(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]))
        let before = setup.transport.paths.count
        await setup.reactions.set(.block, true, on: model)
        #expect(setup.reactions.failure == .newRightsNeeded)
        #expect(setup.transport.paths.count == before)
    }

    @Test func refusedBlockHidesNothing() async throws {
        let home = home()
        let setup = try mastodon(rights: MastodonLogin.scopes(.mastodon)) { request in
            switch request.url!.path() {
            case "/api/v1/timelines/home": ok(home)
            case "/api/v1/accounts/7/block": HTTPAnswer(status: 403)
            default: nil
            }
        }
        await setup.detail.stream.start()
        let model = try #require(await setup.reactions.person(author("ben@m.example", "ben@m.example"), through: [setup.id]))
        await setup.reactions.set(.block, true, on: model)
        #expect(setup.reactions.failure == .notAllowed)
        #expect(model.profile?.relation?.isBlocked == false)
        #expect(setup.detail.stream.items(in: .home).count == 5)
        #expect(!model.isChangingFollow)
    }

    @Test func atProtoMutesByCallAndBlocksByRecord() async throws {
        let blockURI = "at://\(did)/app.bsky.graph.block/b1"
        let setup = try setUp(.eurosky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getProfile": ok(atPerson(#"{"muted":true,"following":"\#(followURI)"}"#))
            case "/xrpc/com.atproto.repo.createRecord": ok(#"{"uri":"\#(blockURI)","cid":"c"}"#)
            case "/xrpc/app.bsky.graph.muteActor", "/xrpc/app.bsky.graph.unmuteActor": HTTPAnswer(status: 200)
            default: ok("{}")
            }
        }
        let model = try #require(await setup.reactions.person(author(benDID, "ben.example"), through: [setup.id]))
        #expect(model.profile?.relation?.isMuted == true)
        #expect(model.profile?.relation?.isBlocked == false)
        await setup.reactions.set(.mute, false, on: model)
        #expect(setup.transport.body("/xrpc/app.bsky.graph.unmuteActor") == ["actor": benDID])
        #expect(model.profile?.relation?.isMuted == false)
        await setup.reactions.set(.mute, true, on: model)
        #expect(setup.transport.body("/xrpc/app.bsky.graph.muteActor") == ["actor": benDID])

        await setup.reactions.set(.block, true, on: model)
        #expect(model.profile?.relation == Relation(isFollowing: true, followURI: followURI, isMuted: true, isBlocked: true, blockURI: blockURI))
        let body = try #require(setup.transport.requests.withLock { $0.last?.httpBody })
        let record = try #require((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["record"] as? [String: Any])
        #expect(record["$type"] as? String == "app.bsky.graph.block")
        #expect(record["subject"] as? String == benDID)
        await setup.reactions.set(.block, false, on: model)
        #expect(setup.transport.body("/xrpc/com.atproto.repo.deleteRecord") == ["repo": did, "collection": "app.bsky.graph.block", "rkey": "b1"])
        #expect(model.profile?.relation?.isBlocked == false)
    }

    @Test func atProtoBlockFromElsewhereCanBeTakenBack() async throws {
        let blockURI = "at://\(did)/app.bsky.graph.block/b2"
        let setup = try setUp(.bluesky) { request in
            request.url!.path() == "/xrpc/app.bsky.actor.getProfile" ? ok(atPerson(#"{"blocking":"\#(blockURI)"}"#)) : ok("{}")
        }
        let model = try #require(await setup.reactions.person(author(benDID, "ben.example"), through: [setup.id]))
        #expect(model.profile?.relation == Relation(isBlocked: true, blockURI: blockURI))
        await setup.reactions.set(.block, false, on: model)
        #expect(setup.transport.body("/xrpc/com.atproto.repo.deleteRecord")?["rkey"] == "b2")
        #expect(model.profile?.relation == Relation())
    }

    // MARK: Bluesky and Eurosky

    @Test func atProtoFollowCreatesAndDeletesItsRecord() async throws {
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.actor.getProfile": ok(atPerson(#"{"followedBy":"at://x"}"#))
            case "/xrpc/app.bsky.feed.getAuthorFeed": ok(#"{"feed":[]}"#)
            case "/xrpc/com.atproto.repo.createRecord": ok(#"{"uri":"\#(followURI)","cid":"c"}"#)
            default: ok("{}")
            }
        }
        let model = try await setup.openProfile(author(benDID, "ben.example"))
        #expect(model.profile?.relation == Relation(followsMe: true))
        await setup.reactions.setFollow(true, on: model)
        #expect(model.profile?.relation == Relation(isFollowing: true, followsMe: true, followURI: followURI))
        let body = try #require(setup.transport.requests.withLock { $0.last?.httpBody })
        let record = try #require((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["record"] as? [String: Any])
        #expect(record["$type"] as? String == "app.bsky.graph.follow")
        #expect(record["subject"] as? String == benDID)
        await setup.reactions.setFollow(false, on: model)
        #expect(setup.transport.body("/xrpc/com.atproto.repo.deleteRecord") == ["repo": did, "collection": "app.bsky.graph.follow", "rkey": "f1"])
        #expect(model.profile?.relation == Relation(followsMe: true))
    }

    @Test func atProtoPeopleOfAPost() async throws {
        let setup = try setUp(.bluesky) { request in
            switch request.url!.path() {
            case "/xrpc/app.bsky.feed.getLikes": ok(#"{"uri":"at://p","likes":[{"actor":\#(atPerson())}]}"#)
            case "/xrpc/app.bsky.feed.getRepostedBy": ok(#"{"uri":"at://p","repostedBy":[\#(atPerson())]}"#)
            default: ok("{}")
            }
        }
        var post = Post(id: "at://p", reference: .atProto(uri: "at://p", cid: "c"), author: author("a", "a"), createdAt: .distantPast, text: "x", visibility: .everyone)
        post.counts = Counts(reposts: 1, likes: 2)
        let likes = try await setup.openPeople(.likes(post)), reposts = try await setup.openPeople(.reposts(post))
        #expect(likes.people.map(\.id) == [benDID])
        #expect(likes.isIncomplete)
        #expect(reposts.people.map(\.id) == [benDID])
        #expect(!reposts.isIncomplete)
        #expect(setup.query("/xrpc/app.bsky.feed.getLikes")["uri"] == "at://p")
    }
}
