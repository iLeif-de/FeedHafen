import Foundation
@testable import SocialCore
import Synchronization
import Testing

private func at(_ minute: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60) }

private func entry(_ id: String, _ minute: Int, sharedBy: String? = nil) -> TimelineEntry {
    let author = Author(id: "a", name: "A", handle: "a.example")
    let post = Post(id: id, reference: .mastodon(id: id), author: author, createdAt: at(minute), text: AttributedString(id), visibility: .everyone)
    return TimelineEntry(id: sharedBy.map { "\(id)-by-\($0)" } ?? id, post: post,
                         repostedBy: sharedBy.map { Author(id: $0, name: $0, handle: $0) }, date: at(minute))
}
private func page(_ entries: [TimelineEntry], next: String? = "next") -> TimelinePage { TimelinePage(entries: entries, nextCursor: next, unreadable: 0) }
private func feed(_ entries: [TimelineEntry], next: String? = "next") -> LoadedFeed {
    var feed = LoadedFeed()
    feed.prepend([page(entries, next: next)], connected: false, batch: 1)
    return feed
}

struct LoadedFeedTests {
    @Test func oldOutlierDoesNotDragLaterPostsDown() {
        let feed = feed([entry("a", 50), entry("late", 1), entry("b", 48)])
        #expect(feed.entries.map(\.position) == [at(50), at(48), at(48)])
    }

    @Test func olderPagesNeverMoveWhatIsShown() {
        var feed = feed([entry("a", 50), entry("b", 40)])
        feed.appendOlder(page([entry("c", 45), entry("d", 30)]), batch: 3)
        #expect(feed.entries.map(\.entry.id) == ["a", "b", "c", "d"])
        #expect(feed.entries.map(\.position) == [at(50), at(40), at(40), at(30)])
    }

    @Test func shortPageIsNotTheEndButEmptyPageIs() {
        var feed = feed([entry("a", 50)])
        #expect(!feed.reachedEnd)
        feed.appendOlder(page([], next: "more"), batch: 3)
        #expect(feed.reachedEnd)
    }

    @Test func repeatedEntriesAppearOnce() {
        var feed = feed([entry("a", 50), entry("b", 40)])
        feed.appendOlder(page([entry("b", 40), entry("c", 30)]), batch: 3)
        #expect(feed.entries.map(\.entry.id) == ["a", "b", "c"])
    }

    @Test func gapDropsOlderPart() {
        var feed = feed([entry("a", 50)], next: "old")
        feed.prepend([page([entry("z", 90)], next: "new")], connected: false, batch: 2)
        #expect(feed.entries.map(\.entry.id) == ["z"])
        #expect(feed.cursor == "new")
    }

    @Test func refreshKeepsCursorAndUpdatesCounters() {
        var feed = feed([entry("a", 50)], next: "old")
        var changed = entry("a", 50)
        changed.post.counts.likes = 9
        feed.prepend([page([entry("b", 60), changed], next: "top")], connected: true, batch: 2)
        #expect(feed.entries.map(\.entry.id) == ["b", "a"])
        #expect(feed.entries[1].entry.post.counts.likes == 9)
        #expect(feed.cursor == "old")
    }

    @Test func missingPostsWereDeleted() {
        var feed = feed([entry("a", 50), entry("b", 40), entry("c", 30), entry("d", 20)])
        feed.prepend([page([entry("n", 60), entry("b", 40), entry("c", 30)])], connected: true, batch: 2)
        #expect(feed.entries.map(\.entry.id) == ["n", "b", "c", "d"], "d lies below the page and proves nothing")
    }

    @Test func unreadablePostsAreNotTakenForDeleted() {
        var feed = feed([entry("a", 50), entry("b", 40)])
        feed.prepend([TimelinePage(entries: [entry("b", 40)], nextCursor: "x", unreadable: 1)], connected: true, batch: 2)
        #expect(feed.entries.map(\.entry.id) == ["a", "b"])
    }

    @Test func trimmingCutsAtPagesAndCanContinue() {
        var feed = feed([entry("a", 90), entry("b", 80)], next: "p1")
        feed.appendOlder(page([entry("c", 70), entry("d", 60)], next: "p2"), batch: 2)
        feed.appendOlder(page([entry("e", 50)], next: nil), batch: 3)
        feed.trim(olderThan: at(65))
        #expect(feed.entries.map(\.entry.id) == ["a", "b", "c", "d"], "d stays, its page is still needed")
        #expect(feed.cursor == "p2")
        #expect(!feed.reachedEnd)
        feed.trim(olderThan: at(500))
        #expect(feed.entries.map(\.entry.id) == ["a", "b"], "never empty, so a refresh can connect")
        #expect(feed.cursor == "p1")
    }
}

struct StreamMergerTests {
    @Test func mixesByTimeAndStopsAtTheHorizon() {
        var merger = StreamMerger()
        let quiet = feed([entry("q1", 55), entry("q2", 10)]), busy = feed([entry("b1", 60), entry("b2", 50), entry("b3", 40)])
        #expect(merger.merge([("q", quiet, true), ("b", busy, true)]).map(\.id) == ["b1", "q1", "b2", "b3"], "q2 waits for the busy account")
        #expect(merger.merge([("q", quiet, true), ("b", busy, false)]).map(\.id) == ["b1", "q1", "b2", "b3", "q2"], "a failed account holds nobody back")
    }

    @Test func finishedAccountHoldsNobodyBack() {
        var merger = StreamMerger()
        let ended = feed([entry("e", 60)], next: nil), other = feed([entry("o", 10)])
        #expect(merger.merge([("e", ended, true), ("o", other, true)]).map(\.id) == ["e", "o"])
    }

    @Test func samePostAppearsOnceWithAllAccounts() {
        var merger = StreamMerger()
        let items = merger.merge([("1", feed([entry("x", 50)]), true), ("2", feed([entry("x", 50)]), true), ("3", feed([entry("y", 50)]), true)])
        #expect(items.map(\.id) == ["x", "y"])
        #expect(items[0].copies.map(\.accountID) == ["1", "2"])
        #expect(items[1].copies.map(\.accountID) == ["3"])
    }

    @Test func laterShareDoesNotMoveAShownPost() {
        var merger = StreamMerger()
        var first = feed([entry("x", 50), entry("w", 40)])
        _ = merger.merge([("1", first, true)])
        first.prepend([page([entry("x", 90, sharedBy: "bob"), entry("n", 80), entry("x", 50)])], connected: true, batch: 2)
        let items = merger.merge([("1", first, true)])
        #expect(items.map(\.id) == ["n", "x", "w"])
        #expect(items[1].entry.repostedBy == nil)
    }

    @Test func firstLoadedCopyKeepsItsPlaceAfterRestart() {
        var first = feed([entry("x", 50), entry("w", 40)])
        first.prepend([page([entry("x", 90, sharedBy: "bob"), entry("x", 50)])], connected: true, batch: 2)
        var merger = StreamMerger() // knows nothing from before
        #expect(merger.merge([("1", first, true)]).map(\.entry.id) == ["x", "w"])
    }

    @Test func equalTimesKeepServerOrder() {
        var merger = StreamMerger()
        let list = (0..<30).map { entry("p\($0)", 50) }
        #expect(merger.merge([("1", feed(list), true)]).map(\.id) == list.map(\.id))
    }
}

struct LinkHeaderTests {
    @Test(arguments: [
        (#"<https://x.example/api?limit=40&max_id=42>; rel="next", <https://x.example/api?min_id=99>; rel="prev""#, "42"),
        (#"<https://x.example/api?min_id=99>; rel="prev""#, nil), ("broken", nil), (nil, nil),
    ] as [(String?, String?)])
    func findsNextPage(header: String?, expected: String?) { #expect(HomeFeed.nextCursor(header) == expected) }
}

/// A Mastodon server with numbered posts; 100 is one minute after 99.
final class FakeServer: Sendable {
    let state: Mutexed
    init(newest: Int, oldest: Int = 1) { state = Mutexed(newest: newest, oldest: oldest) }
    actor Mutexed {
        var newest: Int, oldest: Int, status = 200, delay = Duration.zero
        init(newest: Int, oldest: Int) { self.newest = newest; self.oldest = oldest }
        func set(newest: Int? = nil, status: Int? = nil, delay: Duration? = nil) {
            if let newest { self.newest = newest }
            if let status { self.status = status }
            if let delay { self.delay = delay }
        }
    }
    func answer(_ request: URLRequest) async throws -> HTTPAnswer {
        let delay = await state.delay
        if delay > .zero { try await Task.sleep(for: delay) }
        let status = await state.status
        guard status == 200 else { return HTTPAnswer(status: status) }
        let host = request.url!.host()!
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        let limit = query.first { $0.name == "max_id" }?.value.flatMap(Int.init) ?? Int.max
        let top = min(await state.newest, limit - 1), bottom = max(top - 39, await state.oldest)
        let posts = top < bottom ? [] : (bottom...top).reversed().map { number in
            #"{"id":"\#(number)","uri":"https://\#(host)/\#(number)","created_at":"\#(at(number).ISO8601Format())","account":{"id":"1","acct":"a"},"content":"x"}"#
        }
        let link = posts.isEmpty ? [:] : ["link": #"<https://\#(host)/api/v1/timelines/home?max_id=\#(bottom)>; rel="next""#]
        return HTTPAnswer(status: 200, headers: link, body: Data("[\(posts.joined(separator: ","))]".utf8))
    }
}

@MainActor struct HomeStreamTests {
    func setUp(_ servers: [String: FakeServer], cache: (any StreamCaching)? = nil, shared: SharedReadings? = nil, now: @escaping () -> Date = Date.init) throws -> (HomeStream, AccountStore, FakeTransport) {
        let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
        let accounts = servers.keys.sorted().map { Account(id: $0, service: .mastodon, server: URL(string: "https://\($0)")!, handle: "me@\($0)", name: "Me") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(accounts).write(to: file)
        let secrets = MemoryCredentials()
        for account in accounts { try secrets.save(Credentials(accessToken: "t"), for: account.id) }
        let transport = FakeTransport { request in
            guard request.url!.path() == "/api/v1/timelines/home" else { return HTTPAnswer(status: 404) }
            return try await servers[request.url!.host()!]!.answer(request)
        }
        let store = AccountStore(file: file, credentials: secrets, transport: transport)
        return (HomeStream(store: store, cache: cache, shared: shared, now: now), store, transport)
    }
    private func numbers(_ items: [StreamItem]) -> [Int] { items.map { Int($0.id.split(separator: "/").last!)! } }

    @Test func scrollingBackLosesAndDoublesNothing() async throws {
        let (stream, _, _) = try setUp(["a.example": FakeServer(newest: 200), "b.example": FakeServer(newest: 130, oldest: 100)])
        await stream.refresh(.home)
        var before = stream.items(in: .home).map(\.id)
        for _ in 0..<20 where stream.hasOlder(in: .home) {
            await stream.loadOlder(.home)
            #expect(Array(stream.items(in: .home).map(\.id).prefix(before.count)) == before, "nothing slips in above")
            before = stream.items(in: .home).map(\.id)
        }
        #expect(!stream.hasOlder(in: .home))
        #expect(stream.items(in: .home).count == 200 + 31)
        #expect(numbers(stream.items(in: .home)) == numbers(stream.items(in: .home)).sorted(by: >))
    }

    @Test func refreshClosesTheGap() async throws {
        let server = FakeServer(newest: 100)
        let (stream, _, _) = try setUp(["a.example": server])
        await stream.refresh(.home)
        await server.state.set(newest: 210)
        await stream.refresh(.home)
        #expect(numbers(stream.items(in: .home)) == Array((61...210).reversed()))
    }

    @Test func tooLargeGapStartsOver() async throws {
        let server = FakeServer(newest: 100)
        let (stream, _, transport) = try setUp(["a.example": server])
        await stream.refresh(.home)
        await server.state.set(newest: 9000)
        await stream.refresh(.home)
        #expect(transport.paths.count == 1 + HomeStream.maximumCatchUpPages)
        #expect(numbers(stream.items(in: .home)) == Array((8201...9000).reversed()), "no hidden hole")
    }

    @Test func failingAccountIsMarkedAndRecovers() async throws {
        let bad = FakeServer(newest: 50)
        await bad.state.set(status: 503)
        let (stream, _, _) = try setUp(["a.example": FakeServer(newest: 100), "b.example": bad])
        await stream.refresh(.home)
        #expect(stream.problems == ["b.example": .serverProblem(status: 503)])
        #expect(stream.items(in: .home).count == 40)
        await bad.state.set(status: 200)
        await stream.refresh(.home)
        #expect(stream.problems.isEmpty)
    }

    @Test func slowAccountDoesNotDelayOthers() async throws {
        let slow = FakeServer(newest: 100)
        await slow.state.set(delay: .seconds(20))
        let (stream, _, _) = try setUp(["a.example": FakeServer(newest: 100), "b.example": slow])
        let refresh = Task { await stream.refresh(.home) }
        for _ in 0..<200 where stream.items(in: .home).isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(stream.items(in: .home).count == 40)
        refresh.cancel()
    }

    @Test func rateLimitedAccountPauses() async throws {
        let server = FakeServer(newest: 100)
        await server.state.set(status: 429)
        nonisolated(unsafe) var time = at(0)
        let (stream, _, transport) = try setUp(["a.example": server], now: { time })
        await stream.refresh(.home)
        await stream.refresh(.home)
        #expect(transport.paths.count == 1)
        time = at(6)
        await server.state.set(status: 200)
        await stream.refresh(.home)
        #expect(stream.items(in: .home).count == 40)
    }

    @Test func expiredAccountIsNotAskedAgain() async throws {
        let server = FakeServer(newest: 100)
        await server.state.set(status: 401)
        let (stream, store, transport) = try setUp(["a.example": server])
        await stream.refresh(.home)
        #expect(store.accounts[0].needsLogin)
        let count = transport.paths.count
        await stream.refresh(.home)
        #expect(transport.paths.count == count)
    }

    @Test func removedAccountLeavesTheStream() async throws {
        let (stream, store, _) = try setUp(["a.example": FakeServer(newest: 100), "b.example": FakeServer(newest: 100)])
        await stream.refresh(.home)
        _ = try await store.remove(store.accounts[1])
        stream.accountsChanged()
        #expect(stream.items(in: .home).count == 40)
        #expect(stream.items(in: .account("b.example")).isEmpty)
    }

    // MARK: Reading position (A7)

    @Test func firstFillingStartsAtTheTopWithNothingNew() async throws {
        let (stream, _, _) = try setUp(["a.example": FakeServer(newest: 100), "b.example": FakeServer(newest: 90)])
        await stream.start()
        #expect(stream.position(in: .home) == "https://a.example/100")
        #expect(stream.newCount(in: .home) == 0)
        #expect(stream.topRequest(in: .home) == 1)
    }

    @Test func newPostsLeaveTheReaderInPlaceAndCount() async throws {
        let server = FakeServer(newest: 100)
        let (stream, _, _) = try setUp(["a.example": server])
        await stream.start()
        stream.read("https://a.example/80", in: .home)
        #expect(stream.newCount(in: .home) == 0, "scrolling down makes nothing new")
        await server.state.set(newest: 105)
        await stream.refresh(.home)
        #expect(stream.position(in: .home) == "https://a.example/80")
        #expect(stream.newCount(in: .home) == 5, "101 to 105, not 81 to 100")
        stream.read("https://a.example/103", in: .home)
        #expect(stream.newCount(in: .home) == 2)
        stream.read("https://a.example/70", in: .home)
        #expect(stream.newCount(in: .home) == 2, "going back down does not raise it")
        #expect(stream.aboveCount(in: .home) == 35, "106 minus 71: everything above, read or not")
        stream.read("https://a.example/105", in: .home)
        #expect(stream.aboveCount(in: .home) == 0)
        #expect(stream.topRequest(in: .home) == 1)
    }

    // MARK: Two places to jump to (D-036)

    /// 101 to 105 are new, the reader is at `place`.
    private func withNewPosts(readerAt place: Int) async throws -> (HomeStream, FakeServer) {
        let server = FakeServer(newest: 100)
        let (stream, _, _) = try setUp(["a.example": server])
        await stream.start()
        stream.read("https://a.example/\(place)", in: .home)
        await server.state.set(newest: 105)
        await stream.refresh(.home)
        return (stream, server)
    }
    private func place(_ id: String?) -> Int? { id.flatMap { Int($0.split(separator: "/").last!) } }

    @Test func firstToTheNewPostsThenToTheTop() async throws {
        let (stream, _) = try await withNewPosts(readerAt: 80)
        #expect(place(stream.newStart(in: .home)) == 101)
        #expect(stream.stopsAtNew(in: .home))
        stream.goUp(in: .home)
        #expect(place(stream.position(in: .home)) == 101)
        #expect(stream.newCount(in: .home) == 4 && stream.aboveCount(in: .home) == 4)
        #expect(stream.topRequest(in: .home) == 2)
        #expect(!stream.canGoToNew(in: .home), "already there")
        #expect(!stream.stopsAtNew(in: .home))
        stream.goUp(in: .home)
        #expect(place(stream.position(in: .home)) == 105)
    }

    @Test func whoeverStandsBelowTheNewPostsGoesStraightToTheTop() async throws {
        let (stream, _) = try await withNewPosts(readerAt: 100)
        #expect(!stream.stopsAtNew(in: .home))
        #expect(stream.canGoToNew(in: .home))
        stream.goUp(in: .home)
        #expect(place(stream.position(in: .home)) == 105)
    }

    @Test func partlyReadPostsAreNotTheAim() async throws {
        let (stream, _) = try await withNewPosts(readerAt: 80)
        stream.read("https://a.example/103", in: .home)
        stream.read("https://a.example/70", in: .home)
        stream.goUp(in: .home)
        #expect(place(stream.position(in: .home)) == 104, "101 to 103 were read")
        #expect(place(stream.newStart(in: .home)) == 101, "the line stays where it was")
    }

    @Test func withoutNewPostsThereIsOnlyTheTop() async throws {
        let (stream, _, _) = try setUp(["a.example": FakeServer(newest: 100)])
        await stream.start()
        stream.read("https://a.example/80", in: .home)
        #expect(stream.newStart(in: .home) == nil && !stream.canGoToNew(in: .home))
        stream.goUp(in: .home)
        #expect(stream.aboveCount(in: .home) == 0)
        #expect(!stream.hasSkipped(in: .home), "nothing new was passed by")
    }

    @Test func jumpingOverNewPostsKeepsAWayBack() async throws {
        let (stream, server) = try await withNewPosts(readerAt: 100)
        stream.read("https://a.example/102", in: .home)
        stream.goToTop(of: .home)
        #expect(stream.hasSkipped(in: .home))
        #expect(place(stream.newStart(in: .home)) == 103, "where reading stopped")
        await server.state.set(newest: 108)
        await stream.refresh(.home)
        #expect(stream.newCount(in: .home) == 3)
        stream.goToTop(of: .home)
        #expect(place(stream.newStart(in: .home)) == 103, "newer posts and jumps do not move it")
        stream.goToNew(in: .home)
        #expect(place(stream.position(in: .home)) == 103)
        #expect(!stream.hasSkipped(in: .home))
        await server.state.set(newest: 110)
        await stream.refresh(.home)
        #expect(place(stream.newStart(in: .home)) == 109, "from now on the usual way")
    }

    @Test func theLastStepPassesNothingBy() async throws {
        let (stream, _) = try await withNewPosts(readerAt: 100)
        stream.read("https://a.example/104", in: .home)
        stream.goToTop(of: .home)
        #expect(!stream.hasSkipped(in: .home))
        #expect(place(stream.newStart(in: .home)) == 101)
    }

    @Test func fromFurtherDownTheWayUpLeadsToTheSkippedPosts() async throws {
        let (stream, server) = try await withNewPosts(readerAt: 100)
        stream.goToTop(of: .home)
        await server.state.set(newest: 107)
        await stream.refresh(.home)
        var reading = Reading(postID: "p9", date: at(9))
        let items = stream.items(in: .home)
        reading.move(to: 20, in: items)
        reading.newFrom = items[6].id
        reading.unseen = [items[0].id]
        reading.hasSkipped = true
        #expect(reading.stop(in: items) == 6)
        reading.hasSkipped = nil
        #expect(reading.stop(in: items) == 0)
    }

    @Test func seenNewPostsMakeRoomForTheNextOnes() async throws {
        let (stream, server) = try await withNewPosts(readerAt: 100)
        stream.read("https://a.example/105", in: .home)
        #expect(!stream.hasSkipped(in: .home))
        #expect(place(stream.newStart(in: .home)) == 101)
        await server.state.set(newest: 108)
        await stream.refresh(.home)
        #expect(place(stream.newStart(in: .home)) == 106)
        await server.state.set(newest: 109)
        await stream.refresh(.home)
        #expect(place(stream.newStart(in: .home)) == 106, "not all were reached yet")
    }

    @Test func slowAccountMovesTheLineDown() async throws {
        let a = FakeServer(newest: 100), b = FakeServer(newest: 100)
        let (stream, _, _) = try setUp(["a.example": a, "b.example": b])
        await stream.start()
        await a.state.set(newest: 110)
        await stream.refresh(.account("a.example"))
        #expect(place(stream.newStart(in: .home)) == 101)
        stream.read("https://a.example/90", in: .home)
        await b.state.set(newest: 105)
        await stream.refresh(.account("b.example"))
        let items = stream.items(in: .home), start = try #require(items.firstIndex { $0.id == stream.newStart(in: .home) })
        #expect(items[(start + 1)...].allSatisfy { place($0.id)! <= 100 }, "all new ones are above the line")
        #expect(place(items[start].id) == 101)
    }

    @Test func deletedPostHandsTheLineOn() async throws {
        let (stream, _) = try await withNewPosts(readerAt: 80)
        stream.postDeleted("https://a.example/101")
        #expect(place(stream.newStart(in: .home)) == 102)
        stream.goToTop(of: .home)
        stream.postDeleted("https://a.example/102")
        #expect(stream.newStart(in: .home) == nil && !stream.hasSkipped(in: .home), "nothing left to go back to")
        var reading = Reading(postID: "https://a.example/105", date: at(105))
        reading.newFrom = "https://a.example/102"
        reading.hasSkipped = true
        reading.update(from: [], to: stream.items(in: .home), countingNew: false)
        #expect(reading.newFrom == nil && reading.hasSkipped == nil, "the next new posts get a line of their own")
    }

    @Test func readingsStoredEarlierStayReadable() throws {
        let old = Data(#"{"postID":"a","date":0,"unseen":["b"]}"#.utf8)
        let reading = try JSONDecoder().decode(Reading.self, from: old)
        #expect(reading.unseen == ["b"] && reading.newFrom == nil && reading.hasSkipped == nil)
        var kept = reading
        kept.newFrom = "b"
        kept.hasSkipped = true
        #expect(try JSONDecoder().decode(Reading.self, from: JSONEncoder().encode(kept)) == kept)
    }

    @Test func everyTimelineIsReadAndFetchedOnItsOwn() async throws {
        let a = FakeServer(newest: 100), b = FakeServer(newest: 100)
        let (stream, _, transport) = try setUp(["a.example": a, "b.example": b])
        await stream.start()
        stream.read("https://a.example/90", in: .account("a.example"))
        #expect(stream.position(in: .home) == "https://a.example/100")
        await a.state.set(newest: 103)
        await b.state.set(newest: 104)
        let before = transport.paths.count
        await stream.refresh(.account("a.example"))
        #expect(transport.paths.count == before + 1, "only this account is asked")
        #expect(stream.newCount(in: .account("a.example")) == 3)
        #expect(stream.newCount(in: .account("b.example")) == 0)
        #expect(stream.newCount(in: .home) == 3, "the posts are part of the common stream, too")
        stream.read("https://a.example/103", in: .account("a.example"))
        #expect(stream.newCount(in: .home) == 3)
    }

    @Test func comingBackFetchesWithoutMovingTheReader() async throws {
        let server = FakeServer(newest: 100), clock = Mutex(at(1000))
        let (stream, _, transport) = try setUp(["a.example": server], now: { clock.withLock { $0 } })
        await stream.refreshAfterReturn()
        #expect(transport.paths.isEmpty, "the start does the first fetching")
        await stream.start()
        stream.read("https://a.example/80", in: .home)
        await server.state.set(newest: 105)
        clock.withLock { $0 += 59 }
        await stream.refreshAfterReturn()
        #expect(transport.paths.count == 1, "too soon")
        clock.withLock { $0 += 1 }
        await stream.refreshAfterReturn(after: 115)
        #expect(transport.paths.count == 1)
        await stream.refreshAfterReturn()
        #expect(stream.position(in: .home) == "https://a.example/80")
        #expect(stream.newCount(in: .home) == 5)
        #expect(stream.topRequest(in: .home) == 1, "nothing asks the list to move")
        stream.goToTop(of: .home)
        #expect(stream.aboveCount(in: .home) == 0 && stream.newCount(in: .home) == 0)
        #expect(stream.topRequest(in: .home) == 2)
    }

    @Test func postsWaitWhileTheListMoves() async throws {
        let server = FakeServer(newest: 100)
        let (stream, _, transport) = try setUp(["a.example": server])
        await stream.start()
        await server.state.set(newest: 105)
        stream.setMoving(true, .home)
        let refresh = Task { await stream.refresh(.home) }
        while transport.paths.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(stream.items(in: .home).first?.id == "https://a.example/100")
        stream.setMoving(false, .home)
        await refresh.value
        #expect(stream.items(in: .home).first?.id == "https://a.example/105")
    }

    @Test func startFetchesOnlyOnce() async throws {
        let (stream, _, transport) = try setUp(["a.example": FakeServer(newest: 100)])
        await stream.start()
        await stream.start()
        #expect(transport.paths.count == 1)
    }

    @Test func deletedReadingPositionFallsToTheNextOlderPost() throws {
        var merger = StreamMerger()
        let old = merger.merge([("1", feed([entry("a", 50), entry("b", 40), entry("c", 30)]), true)])
        var reading = Reading(at: old[0])
        reading.move(to: 1, in: old)
        let new = merger.merge([("1", feed([entry("a", 50), entry("c", 30)]), true)])
        #expect(reading.index(in: new) == 1)
    }

    // MARK: Storage (D-005)

    func cacheFile() -> URL { URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/stream.store") }

    @Test func restartContinuesWhereReadingStoppedEvenOffline() async throws {
        let file = cacheFile(), server = FakeServer(newest: 100)
        let time = { at(110) }
        let (first, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), now: time)
        await first.start()
        await first.loadOlder(.home)
        first.read("https://a.example/80", in: .home)
        await first.flush()

        await server.state.set(newest: 104, status: 503)
        let (offline, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), now: time)
        await offline.start()
        #expect(offline.items(in: .home) == first.items(in: .home))
        #expect(offline.position(in: .home) == "https://a.example/80")
        #expect(offline.problems.count == 1)
        await offline.flush()

        await server.state.set(status: 200)
        let (online, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), now: time)
        await online.start()
        #expect(online.newCount(in: .home) == 4)
        #expect(online.position(in: .home) == "https://a.example/80")
        await online.loadOlder(.home)
        #expect(numbers(online.items(in: .home)) == Array((1...104).reversed()).prefix(online.items(in: .home).count).map { $0 })
        #expect(online.items(in: .home).count > 84)
    }

    @Test func postsOlderThanAWeekAreDropped() async throws {
        let file = cacheFile(), server = FakeServer(newest: 100)
        let (first, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), now: { at(110) })
        await first.start()
        await first.loadOlder(.home)
        await first.flush()
        #expect(first.items(in: .home).count == 80)
        await server.state.set(status: 503)
        let (later, _, _) = try setUp(["a.example": server], cache: SwiftDataStreamCache.open(at: file), now: { at(110 + 8 * 24 * 60) })
        await later.start()
        #expect(later.items(in: .home).count == 40, "the newest page stays as connection")
    }

    @Test func removedAccountLeavesNothingInStorage() async throws {
        let file = cacheFile()
        let cache = try #require(SwiftDataStreamCache.open(at: file))
        let (stream, store, _) = try setUp(["a.example": FakeServer(newest: 100), "b.example": FakeServer(newest: 100)], cache: cache)
        await stream.start()
        _ = try await store.remove(store.accounts[1])
        stream.accountsChanged()
        await stream.flush()
        let stored = try await cache.load()
        #expect(Array(stored.feeds.keys) == ["a.example"])
        #expect(Set(stored.readings.keys) == ["home", "account:a.example"])
    }

    @Test func damagedStorageIsReplaced() async throws {
        let file = cacheFile()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 9000).write(to: file)
        let cache = try #require(SwiftDataStreamCache.open(at: file))
        #expect(try await cache.load().feeds.isEmpty)
    }
}
