import Foundation
@testable import SocialCore
import Synchronization
import Testing

private func at(_ minute: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60) }

/// The iCloud storage of one person; every device sees changes of the others at once.
@MainActor private final class Cloud {
    var values: [String: Data] = [:]
    var devices: [Device] = []
    @MainActor final class Device: SharedStorage {
        let cloud: Cloud
        var isOnline = true
        private var offline: [String: Data] = [:]
        var actions: [@MainActor () -> Void] = []
        init(_ cloud: Cloud) { self.cloud = cloud; cloud.devices.append(self) }
        var values: [String: Data] { isOnline ? cloud.values : offline }
        func set(_ data: Data?, for key: String) {
            #expect(key.utf8.count <= 64, "limit of iCloud")
            guard isOnline else { offline[key] = data; return }
            cloud.values[key] = data
            for device in cloud.devices where device !== self && device.isOnline { device.actions.forEach { $0() } }
        }
        func onChange(_ action: @escaping @MainActor () -> Void) { actions.append(action) }
        func synchronize() {}
    }
}

@MainActor struct AccountSyncTests {
    private let cloud = Cloud()
    let keychain = MemoryCredentials()

    @MainActor private final class Phone {
        let own = MemoryCredentials(), file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        let storage: Cloud.Device, shared: MemoryCredentials
        init(_ test: AccountSyncTests) { storage = Cloud.Device(test.cloud); shared = test.keychain }
        func open(_ transport: FakeTransport) -> AccountStore {
            storage.actions = []
            return AccountStore(file: file, credentials: SyncedCredentialStore(shared: shared, local: own), transport: transport, shared: storage)
        }
        /// The app before it could sync.
        func openOld(_ transport: FakeTransport) -> AccountStore { AccountStore(file: file, credentials: own, transport: transport) }
    }

    private func browserLogin(_ store: AccountStore) async throws -> Account {
        let pending = try await store.beginBrowserLogin(server: "social.example")
        return try await store.finishBrowserLogin(pending, callback: reply(to: pending))
    }

    /// Every sign-in gives a session of its own; "x" answers only to the newest token.
    private func sessions(password: String = appPassword) -> FakeTransport {
        let base = atProto(), count = Mutex(0)
        return FakeTransport { request in
            switch request.url!.path() {
            case "/xrpc/com.atproto.server.createSession":
                guard let body = request.httpBody, try JSONDecoder().decode([String: String].self, from: body) == ["identifier": did, "password": password] else { return HTTPAnswer(status: 401) }
                let number = count.withLock { $0 += 1; return $0 }
                return ok(#"{"did":"\#(did)","handle":"me.example","accessJwt":"s\#(number)","refreshJwt":"r\#(number)"}"#)
            case "/xrpc/com.atproto.server.refreshSession": return HTTPAnswer(status: 401)
            case "/xrpc/test":
                let valid = "Bearer s\(count.withLock { $0 })"
                return request.value(forHTTPHeaderField: "Authorization") == valid ? ok("{}") : HTTPAnswer(status: 401)
            default: return try await base.handler(request)
            }
        }
    }
    private let request = URLRequest(url: URL(string: "https://eurosky.social/xrpc/test")!)

    @Test func mastodonAccountAppearsOnTheOtherDevice() async throws {
        let mac = Phone(self), phone = Phone(self), server = mastodon()
        let other = phone.open(server), store = mac.open(server)
        let account = try await browserLogin(store)
        #expect(other.accounts == [account])
        #expect(try await other.session(for: account).send(URLRequest(url: URL(string: "https://social.example/api/v1/instance")!)).isSuccess)
        #expect(phone.open(server).accounts == [account], "survives a restart")
    }

    @Test func everyDeviceOpensItsOwnSession() async throws {
        let mac = Phone(self), phone = Phone(self), server = sessions()
        let other = phone.open(server), store = mac.open(server)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        #expect(other.accounts == [account])
        #expect(try await other.session(for: account).send(request).isSuccess)
        #expect(phone.own.read(atID)?.refreshToken == "r2")
        #expect(mac.own.read(atID)?.refreshToken == "r1", "the session of the Mac stays its own")
        #expect(keychain.read(atID) == Credentials(accessToken: "", appPassword: appPassword))
        #expect(mac.own.read(atID)?.appPassword == nil)
    }

    @Test func endedSessionIsReopenedWithTheAppPassword() async throws {
        let server = sessions(), store = Phone(self).open(server)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        _ = try await sessionsNewer(server)
        #expect(try await store.session(for: account).send(request).isSuccess)
        #expect(!store.accounts[0].needsLogin)
    }
    private func sessionsNewer(_ server: FakeTransport) async throws { _ = try await ATProtoLogin(transport: server).signIn(handle: "me.example", password: appPassword) }

    @Test func secretsNeverReachTheSharedList() async throws {
        let store = Phone(self).open(sessions())
        try await store.login(handle: "me.example", appPassword: appPassword)
        #expect(!cloud.values.isEmpty)
        for value in cloud.values.values {
            let text = String(decoding: value, as: UTF8.self)
            #expect(!text.contains(appPassword) && !text.contains("\"s1\"") && !text.contains("\"r1\""))
        }
    }

    @Test func removalReachesAllDevicesAndEndsTheirSessions() async throws {
        let mac = Phone(self), phone = Phone(self), server = sessions()
        let other = phone.open(server), store = mac.open(server)
        let account = try await store.login(handle: "me.example", appPassword: appPassword)
        _ = try await other.session(for: account).send(request)
        _ = try await store.remove(account)
        #expect(other.accounts.isEmpty && other.waiting.isEmpty)
        #expect(phone.own.read(atID) == nil && keychain.read(atID) == nil)
        for _ in 0..<100 where server.count("/xrpc/com.atproto.server.deleteSession") < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(server.count("/xrpc/com.atproto.server.deleteSession") == 2)
        #expect(phone.open(server).accounts.isEmpty, "stays away after a restart")
        try await other.login(handle: "me.example", appPassword: appPassword)
        #expect(store.accounts.count == 1, "can be added again")
    }

    @Test func accountWaitsForItsSignIn() async throws {
        let mac = Phone(self), phone = Phone(self), server = mastodon()
        let account = try await browserLogin(mac.open(server))
        let secret = try #require(keychain.read(account.id))
        keychain.delete(account.id)
        let other = phone.open(server)
        #expect(other.accounts.isEmpty && other.waiting == [account])
        try keychain.save(secret, for: account.id)
        other.sync()
        #expect(other.accounts == [account] && other.waiting.isEmpty)
    }

    @Test func withoutCloudNothingIsLost() async throws {
        let mac = Phone(self), server = mastodon()
        let account = try await browserLogin(mac.open(server))
        mac.storage.isOnline = false
        #expect(mac.open(server).accounts == [account], "a missing entry is not a removal")
    }

    @Test func unusableEntryRemovesNothing() async throws {
        let mac = Phone(self), server = mastodon()
        let account = try await browserLogin(mac.open(server))
        let key = SharedKey.make(SharedKey.account, account.id)
        let insecure = String(decoding: try #require(cloud.values[key]), as: UTF8.self).replacing("https:", with: "http:")
        for value in ["broken", insecure] {
            cloud.values[key] = Data(value.utf8)
            #expect(mac.open(server).accounts == [account])
        }
    }

    @Test func accountsFromBeforeTheSync() async throws {
        let mac = Phone(self), phone = Phone(self), server = mastodon(), bluesky = sessions()
        let account = try await browserLogin(mac.openOld(server))
        try mac.own.save(Credentials(accessToken: "s1", refreshToken: "r1"), for: atID)
        var list = [account]
        list.append(Account(id: atID, service: .eurosky, server: URL(string: "https://eurosky.social")!, handle: "me.example", name: "Me"))
        try JSONEncoder().encode(list).write(to: mac.file)
        let other = phone.open(server), store = mac.open(bluesky)
        #expect(store.accounts == list)
        #expect(other.accounts == [account])
        #expect(mac.own.read(account.id) == nil && keychain.read(account.id) != nil)
        #expect(store.onlyHere == [atID], "its app password is unknown")
        try await store.login(handle: "me.example", appPassword: appPassword)
        #expect(store.onlyHere.isEmpty && other.accounts.count == 2)
    }

    @Test func renewalElsewhereHelpsHere() async throws {
        let mac = Phone(self), server = mastodon()
        let account = try await browserLogin(mac.open(server))
        let picky = FakeTransport { $0.value(forHTTPHeaderField: "Authorization") == "Bearer t2" ? ok("{}") : HTTPAnswer(status: 401) }
        let store = mac.open(picky), request = URLRequest(url: URL(string: "https://social.example/x")!)
        await #expect(throws: AccountError.loginExpired) { try await store.session(for: account).send(request) }
        #expect(store.accounts[0].needsLogin)
        store.sync()
        #expect(store.accounts[0].needsLogin, "the same access is not tried again")
        try keychain.save(Credentials(accessToken: "t2"), for: account.id)
        store.sync()
        #expect(!store.accounts[0].needsLogin)
        #expect(try await store.session(for: account).send(request).isSuccess)
        #expect(cloud.values.values.allSatisfy { !String(decoding: $0, as: UTF8.self).contains(#""needsLogin":true"#) })
    }

    @Test func renewalKeepsANewerAppPassword() throws {
        let store = SyncedCredentialStore(shared: keychain, local: MemoryCredentials())
        try store.save(Credentials(accessToken: "a", refreshToken: "r", appPassword: "old"), for: atID)
        try keychain.save(Credentials(accessToken: "", appPassword: "new"), for: atID)
        try store.saveRenewed(Credentials(accessToken: "b", refreshToken: "s", appPassword: "old"), for: atID)
        #expect(try store.read(atID) == Credentials(accessToken: "b", refreshToken: "s", appPassword: "new"))
    }
}

@MainActor extension HomeStreamTests {
    private func positions(_ cloud: Cloud, _ name: String) -> SharedReadings { SharedReadings(storage: Cloud.Device(cloud), device: name) }
    private func id(_ number: Int) -> String { "https://a.example/\(number)" }

    @Test func startContinuesWhereAnotherDeviceStopped() async throws {
        let cloud = Cloud(), server = FakeServer(newest: 100), file = cacheFile(), time = Mutex(at(110))
        let (phone, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), shared: positions(cloud, "phone"), now: { time.withLock { $0 } })
        await phone.start()
        phone.read(id(90), in: .home)
        await phone.flush()

        await server.state.set(newest: 105)
        let (mac, _, _) = try setUp(["a.example": server], shared: positions(cloud, "mac"), now: { time.withLock { $0 } })
        await mac.start()
        #expect(mac.position(in: .home) == id(90), "a new device starts there too")
        #expect(mac.newCount(in: .home) == 0)
        time.withLock { $0 += 5 }
        mac.read(id(102), in: .home)
        await mac.flush()

        let (again, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), shared: positions(cloud, "phone"), now: { time.withLock { $0 } })
        await again.start()
        #expect(again.position(in: .home) == id(102), "the post was not stored here yet")
        #expect(again.newCount(in: .home) == 3)
        #expect(again.topRequest(in: .home) > 0)
    }

    @Test func newDeviceLoadsBackToThePosition() async throws {
        let cloud = Cloud(), server = FakeServer(newest: 200)
        positions(cloud, "phone").publish(Reading(postID: id(95), date: at(95)), .home)
        let (mac, _, _) = try setUp(["a.example": server], shared: positions(cloud, "mac"), now: { at(210) })
        await mac.start()
        #expect(mac.position(in: .home) == id(95))
    }

    @Test func missingPostFallsToTheNextOlderOne() async throws {
        let cloud = Cloud()
        positions(cloud, "phone").publish(Reading(postID: "https://b.example/1", date: at(80).addingTimeInterval(5)), .home)
        let (mac, _, _) = try setUp(["a.example": FakeServer(newest: 100)], shared: positions(cloud, "mac"), now: { at(110) })
        await mac.start()
        #expect(mac.position(in: .home) == id(80))
    }

    @Test func ownPositionIsNotAnAnswerFromElsewhere() async throws {
        let cloud = Cloud()
        positions(cloud, "mac").publish(Reading(postID: id(80), date: at(80)), .home)
        let (mac, _, _) = try setUp(["a.example": FakeServer(newest: 100)], shared: positions(cloud, "mac"), now: { at(110) })
        await mac.start()
        #expect(mac.position(in: .home) == id(100))
    }

    @Test func lateArrivalMovesOnlyWhoDoesNotRead() async throws {
        for isReading in [false, true] {
            let cloud = Cloud()
            let (mac, _, _) = try setUp(["a.example": FakeServer(newest: 100)], shared: positions(cloud, "mac"), now: { at(110) })
            await mac.start()
            if isReading { mac.read(id(97), in: .home) }
            positions(cloud, "phone").publish(Reading(postID: id(85), date: at(85)), .home)
            #expect(mac.position(in: .home) == id(isReading ? 97 : 85))
        }
    }

    /// Two open devices with a common clock.
    private func pair(_ server: FakeServer, _ cloud: Cloud, _ time: SharedTime) async throws -> (phone: HomeStream, mac: HomeStream) {
        let (phone, _, _) = try setUp(["a.example": server], shared: positions(cloud, "phone"), now: { time.now })
        let (mac, _, _) = try setUp(["a.example": server], shared: positions(cloud, "mac"), now: { time.now })
        await phone.start()
        await mac.start()
        return (phone, mac)
    }

    private final class SharedTime: Sendable {
        private let value = Mutex(at(110))
        var now: Date { value.withLock { $0 } }
        func pass(_ seconds: Double) { value.withLock { $0 += seconds } }
    }

    private func wait(until condition: @MainActor () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func openDevicesFollowEachOther() async throws {
        let time = SharedTime(), (phone, mac) = try await pair(FakeServer(newest: 100), Cloud(), time)
        time.pass(3600)
        phone.read(id(85), in: .home)
        await phone.flush()
        #expect(mac.position(in: .home) == id(85), "long after the start")
        time.pass(60)
        mac.read(id(90), in: .home)
        await mac.flush()
        #expect(phone.position(in: .home) == id(90), "and back")
    }

    @Test func jumpIsNotMistakenForReading() async throws {
        let time = SharedTime(), (phone, mac) = try await pair(FakeServer(newest: 100), Cloud(), time)
        time.pass(60)
        phone.read(id(85), in: .home)
        await phone.flush()
        mac.read(id(86), in: .home) // where the list came to rest
        await mac.flush()
        #expect(phone.position(in: .home) == id(85))
        time.pass(2)
        mac.read(id(88), in: .home)
        await mac.flush()
        time.pass(HomeStream.quietSeconds)
        await phone.refreshAfterReturn()
        #expect(phone.position(in: .home) == id(88))
    }

    @Test func readerIsLeftAloneUntilTheyRest() async throws {
        let time = SharedTime(), (phone, mac) = try await pair(FakeServer(newest: 100), Cloud(), time)
        time.pass(60)
        mac.read(id(95), in: .home)
        time.pass(5)
        phone.read(id(85), in: .home)
        await phone.flush()
        #expect(mac.position(in: .home) == id(95))
        time.pass(HomeStream.quietSeconds)
        try await wait { mac.position(in: .home) == id(85) }
    }

    @Test func movingListIsNotPulledAway() async throws {
        let time = SharedTime(), (phone, mac) = try await pair(FakeServer(newest: 100), Cloud(), time)
        time.pass(60)
        mac.setMoving(true, .home)
        phone.read(id(85), in: .home)
        await phone.flush()
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.position(in: .home) == id(100))
        mac.setMoving(false, .home)
        try await wait { mac.position(in: .home) == id(85) }
    }

    @Test func postsTheOtherDeviceAlreadyHasAreFetched() async throws {
        let time = SharedTime(), server = FakeServer(newest: 100), (phone, mac) = try await pair(server, Cloud(), time)
        await server.state.set(newest: 105)
        time.pass(HomeStream.secondsBetweenReturns)
        await phone.refresh(.home)
        phone.read(id(104), in: .home)
        await phone.flush()
        try await wait { mac.position(in: .home) == id(104) }
        #expect(mac.newCount(in: .home) == 1)
    }

    @Test func olderPositionFromAnOfflineDeviceLoses() async throws {
        let time = SharedTime(), cloud = Cloud(), (_, mac) = try await pair(FakeServer(newest: 100), cloud, time)
        var late = Reading(postID: id(70), date: at(70))
        late.readAt = time.now.addingTimeInterval(30)
        time.pass(60)
        mac.read(id(90), in: .home)
        await mac.flush()
        time.pass(60)
        positions(cloud, "pad").publish(late, .home)
        #expect(mac.position(in: .home) == id(90))
        #expect(positions(cloud, "pad").other(.home)?.postID == id(90), "the newer position is back for everyone")
    }

    @Test func positionReadOfflineCountsAfterward() async throws {
        let time = SharedTime(), cloud = Cloud(), (_, mac) = try await pair(FakeServer(newest: 100), cloud, time)
        time.pass(60)
        mac.read(id(90), in: .home)
        await mac.flush()
        var late = Reading(postID: id(80), date: at(80))
        late.readAt = time.now.addingTimeInterval(30)
        time.pass(60)
        positions(cloud, "pad").publish(late, .home)
        #expect(mac.position(in: .home) == id(80))
    }

    @Test func unsentPositionDoesNotReplaceANewerOne() async throws {
        let time = SharedTime(), cloud = Cloud(), (_, mac) = try await pair(FakeServer(newest: 100), cloud, time)
        time.pass(60)
        mac.read(id(95), in: .home)
        time.pass(1)
        var pad = Reading(postID: id(85), date: at(85))
        pad.readAt = time.now
        positions(cloud, "pad").publish(pad, .home)
        await mac.flush()
        #expect(positions(cloud, "another").other(.home)?.postID == id(85))
    }

    @Test func followedPositionKeepsItsTime() async throws {
        let time = SharedTime(), cloud = Cloud(), (_, mac) = try await pair(FakeServer(newest: 100), cloud, time)
        var late = Reading(postID: id(70), date: at(70)), pad = Reading(postID: id(85), date: at(85))
        late.readAt = time.now.addingTimeInterval(30)
        time.pass(60)
        pad.readAt = time.now
        positions(cloud, "pad").publish(pad, .home)
        positions(cloud, "offline").publish(late, .home)
        #expect(mac.position(in: .home) == id(85))
    }
}
