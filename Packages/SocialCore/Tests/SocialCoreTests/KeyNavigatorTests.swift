import Foundation
@testable import SocialCore
import Testing

/// Moving with the keyboard (A28).
@MainActor struct KeyNavigatorTests {
    @MainActor final class Setup {
        let detail: Detail, keys: KeyNavigator, owner = UUID()
        var ids = ["a", "b", "c", "d"], shown: [String] = [], opened: [String] = [], steps: [Int] = []

        init(sidebar: Bool = true) throws {
            let file = URL.temporaryDirectory.appending(path: "feedhafen-tests/\(UUID().uuidString)/accounts.json")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode([Account(id: atID, service: .bluesky, server: URL(string: "https://b.example")!, handle: "me", name: "Me")]).write(to: file)
            let store = AccountStore(file: file, credentials: MemoryCredentials(), transport: FakeTransport { _ in ok("{}") })
            detail = Detail(accounts: store, stream: HomeStream(store: store, cache: nil))
            keys = KeyNavigator(detail: detail)
            if sidebar { keys.stepInSidebar = { [unowned self] in steps.append($0) } }
            keys.register(rows(), as: .list, owner: owner)
        }

        func rows() -> KeyNavigator.Rows {
            .init { [unowned self] in ids } copies: { [unowned self] in copies($0) } show: { [unowned self] in shown.append($0) } open: { [unowned self] id in
                opened.append(id)
                open(id, startsOver: true)
            }
        }

        func open(_ id: String, startsOver: Bool) {
            let post = Post(id: id, reference: .atProto(uri: id, cid: "c"), author: Author(id: "x", name: "X", handle: "x"), createdAt: .now, text: "t", visibility: .everyone)
            detail.open(post, through: atID, startsOver: startsOver)
        }

        func copies(_ id: String) -> [StreamItem.Copy] {
            [.init(accountID: atID, post: Post(id: id, reference: .atProto(uri: id, cid: "c"), author: Author(id: "x", name: "X", handle: "x"), createdAt: .now, text: "t", visibility: .everyone))]
        }

        var target: String? { keys.target?.copies.first?.post.id }

        /// What the right column does when a page appears.
        func showPage(_ ids: [String], start: String?, owner: UUID = UUID()) {
            keys.register(.init(ids: { ids }, start: start, copies: { [unowned self] in copies($0) }, show: { _ in }, open: { [unowned self] in open($0, startsOver: false) }), as: .page, owner: owner)
        }

        var marked: String? { ids.first { keys.isMarked($0, in: .list) } }
    }

    @Test func stepsThroughTheListAndStopsAtItsEnds() throws {
        let setup = try Setup()
        #expect(setup.marked == nil, "nothing is marked before a key is used")
        setup.keys.press(.down)
        #expect(setup.marked == "a", "the first key only marks")
        for _ in 0..<5 { setup.keys.press(.down) }
        #expect(setup.marked == "d")
        #expect(setup.shown == ["b", "c", "d", "d", "d"])
        for _ in 0..<5 { setup.keys.press(.up) }
        #expect(setup.marked == "a")
    }

    @Test func startsWithTheFirstVisibleRow() throws {
        let setup = try Setup()
        setup.keys.saw(["c", "d"], in: .list, owner: setup.owner)
        setup.keys.press(.up)
        #expect(setup.marked == "c")
        setup.keys.press(.down)
        #expect(setup.marked == "d")
        // Scrolled away in the meantime.
        setup.keys.saw(["a", "b"], in: .list, owner: setup.owner)
        setup.keys.press(.down)
        #expect(setup.marked == "a")
    }

    @Test func newPostsAboveDoNotMoveTheMark() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.press(.down)
        setup.ids.insert("new", at: 0)
        setup.keys.press(.down)
        #expect(setup.marked == "c")
        setup.ids.removeAll { $0 == "c" }
        setup.keys.press(.down)
        #expect(setup.marked == "new", "a mark on a deleted post is gone")
    }

    @Test func rightOpensAndLeftLeadsBackStepByStep() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.press(.down)
        setup.keys.press(.right)
        setup.keys.pageChanged()
        #expect(setup.opened == ["b"])
        #expect(setup.keys.column == .page)
        #expect(setup.marked == nil, "only the column in use shows its mark")

        setup.showPage(["parent", "b", "reply"], start: "b")
        #expect(setup.keys.isMarked("b", in: .page))
        setup.keys.press(.down)
        #expect(setup.keys.isMarked("reply", in: .page))
        setup.keys.press(.right)
        setup.keys.pageChanged()
        #expect(setup.detail.pages.count == 2)
        #expect(setup.keys.column == .page)

        setup.keys.press(.left)
        setup.keys.pageChanged()
        #expect(setup.detail.pages.count == 1)
        #expect(setup.keys.column == .page, "first one page back")
        setup.keys.press(.left)
        #expect(setup.keys.column == .list)
        #expect(setup.marked == "b")
        #expect(setup.detail.page != nil, "the page stays open")
    }

    @Test func sidebarIsTheLastColumn() throws {
        let setup = try Setup()
        #expect(setup.keys.press(.left))
        #expect(setup.keys.column == .sidebar)
        setup.keys.press(.down)
        setup.keys.press(.up)
        #expect(setup.steps == [1, -1])
        #expect(!setup.keys.press(.left))
        setup.keys.press(.right)
        #expect(setup.keys.column == .list)
        #expect(setup.marked == "a")
        #expect(setup.opened.isEmpty)
    }

    @Test func hiddenSidebarIsLeftOut() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.sidebarIsVisible = { false }
        #expect(!setup.keys.press(.left))
        #expect(setup.marked == "a")
        setup.keys.sidebarIsVisible = { true }
        setup.keys.press(.left)
        setup.keys.sidebarIsVisible = { false } // hidden while the keys were there
        setup.keys.press(.down)
        #expect(setup.steps.isEmpty)
        #expect(setup.marked == "b")
    }

    @Test func keysContinueWhereTheMouseClicked() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.open("c", startsOver: true)
        setup.keys.pageChanged()
        #expect(setup.marked == nil, "the mouse needs no mark")
        setup.keys.press(.down)
        #expect(setup.marked == "d")

        setup.open("deeper", startsOver: false)
        setup.keys.pageChanged()
        #expect(setup.keys.column == .page)
        setup.detail.goBack()
        setup.keys.pageChanged()
        #expect(setup.keys.column == .list)
    }

    @Test func openingWhatIsOpenDoesNotSwallowTheNextClick() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.press(.right)
        setup.keys.pageChanged()
        setup.keys.press(.left)
        setup.keys.press(.right)
        #expect(setup.keys.column == .page)
        setup.open("c", startsOver: true)
        setup.keys.pageChanged()
        #expect(setup.keys.column == .list)
    }

    @Test func replacedListLeavesLate() throws {
        let setup = try Setup()
        let new = UUID()
        setup.ids = ["x", "y"]
        setup.keys.register(setup.rows(), as: .list, owner: new)
        setup.keys.unregister(.list, owner: setup.owner)
        setup.keys.saw(["y"], in: .list, owner: setup.owner)
        setup.keys.press(.down)
        #expect(setup.marked == "x")
        setup.keys.unregister(.list, owner: new)
        #expect(!setup.keys.press(.down))
    }

    // MARK: Space, Return, Tab and Escape

    @Test func spaceShowsAndStaysInTheList() throws {
        let setup = try Setup()
        setup.keys.press(.show)
        #expect(setup.marked == "a" && setup.opened.isEmpty, "the first key only marks")
        setup.keys.press(.show)
        setup.keys.pageChanged()
        #expect(setup.opened == ["a"])
        #expect(setup.keys.column == .list)
        setup.keys.press(.down)
        #expect(setup.marked == "b", "and goes on from there")
        setup.keys.press(.open)
        setup.keys.pageChanged()
        #expect(setup.opened == ["a", "b"])
        #expect(setup.keys.column == .page)
    }

    @Test func tabLeadsThroughTheColumns() throws {
        let setup = try Setup()
        setup.keys.press(.previous)
        #expect(setup.keys.column == .sidebar)
        #expect(setup.keys.isMovingInSidebar)
        setup.keys.press(.previous)
        #expect(setup.keys.column == .sidebar)
        setup.keys.press(.next)
        #expect(setup.keys.column == .list && setup.marked == "a")
        setup.keys.press(.next)
        #expect(setup.keys.column == .list, "nothing is open on the right")
        setup.keys.press(.show)
        setup.keys.pageChanged()
        setup.showPage(["a", "reply"], start: "a")
        setup.keys.press(.next)
        #expect(setup.keys.isMarked("a", in: .page) && setup.keys.part == nil)
        setup.keys.press(.previous)
        #expect(setup.keys.column == .list)
        for move in [KeyNavigator.Move.open, .show] {
            setup.keys.press(.left)
            setup.keys.press(move)
            #expect(setup.keys.column == .list && setup.opened == ["a"], "from the sidebar both only lead to the list")
        }
    }

    @Test func tabLeadsThroughThePartsOfAPost() throws {
        let setup = try Setup(), owner = UUID()
        var used: [String] = []
        setup.keys.press(.down)
        setup.keys.press(.open)
        setup.keys.pageChanged()
        setup.showPage(["a", "reply"], start: "a")
        setup.keys.offer(.quote, of: "a", owner: owner) { used.append("quote") }
        setup.keys.offer(.author, of: "a", owner: owner) { used.append("author") }
        setup.keys.offer(.link(1), of: "a", owner: owner) { used.append("second link") }
        setup.keys.offer(.link(0), of: "a", owner: owner) { used.append("first link") }
        setup.keys.offer(.card, of: "reply", owner: owner) { used.append("other post") }
        for part in [KeyNavigator.Part.author, .link(0), .link(1), .quote] {
            setup.keys.press(.next)
            #expect(setup.keys.isMarked(part, of: "a") && !setup.keys.isMarked(part, of: "reply"))
        }
        setup.keys.press(.open)
        setup.keys.press(.previous)
        setup.keys.press(.show)
        #expect(used == ["quote", "second link"])
        #expect(setup.detail.pages.count == 1 && setup.opened == ["a"], "the post around it stays closed")
        setup.keys.press(.next)
        setup.keys.press(.next)
        #expect(setup.keys.part == nil && setup.keys.isMarked("a", in: .page), "after the last one the whole post")
        setup.keys.press(.next)
        #expect(setup.keys.press(.escape))
        #expect(setup.keys.part == nil && setup.keys.column == .page)
        #expect(!setup.keys.press(.escape))
        setup.keys.press(.next)
        setup.keys.press(.down)
        #expect(setup.keys.part == nil && setup.keys.isMarked("reply", in: .page))
    }

    @Test func partThatOpensAPageStartsOver() throws {
        let setup = try Setup(), owner = UUID()
        setup.keys.press(.down)
        setup.keys.press(.open)
        setup.keys.pageChanged()
        setup.showPage(["a"], start: "a")
        setup.keys.offer(.quote, of: "a", owner: owner) { setup.open("quoted", startsOver: false) }
        setup.keys.press(.next)
        setup.keys.press(.open)
        setup.keys.pageChanged()
        #expect(setup.keys.part == nil && setup.keys.column == .page)
        setup.showPage(["quoted"], start: "quoted")
        #expect(setup.keys.isMarked("quoted", in: .page))
    }

    @Test func partThatVanishesKeepsThePlace() throws {
        let setup = try Setup(), owner = UUID()
        setup.keys.press(.down)
        setup.keys.press(.open)
        setup.keys.pageChanged()
        setup.showPage(["a"], start: "a")
        setup.keys.offer(.author, of: "a", owner: owner) {}
        setup.keys.offer(.sensitive, of: "a", owner: owner) {}
        setup.keys.press(.next)
        setup.keys.press(.next)
        #expect(setup.keys.part == .sensitive)
        setup.keys.offer(.sensitive, of: "a", owner: UUID()) {}
        setup.keys.withdraw(.sensitive, of: "a", owner: owner)
        setup.keys.press(.previous)
        setup.keys.press(.next)
        #expect(setup.keys.part == .sensitive, "a view that leaves late takes nothing from the new one")
        setup.keys.offer(.sensitive, of: "a", owner: owner) {}
        setup.keys.withdraw(.sensitive, of: "a", owner: owner)
        setup.keys.offer(.media(0), of: "a", owner: owner) {}
        setup.keys.press(.open)
        #expect(setup.detail.pages.count == 1)
        setup.keys.press(.next)
        #expect(setup.keys.part == .media(0))
    }

    // MARK: Mouse, menu and sidebar

    @Test func clickMovesTheKeys() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.clicked(.sidebar)
        #expect(setup.marked == nil && !setup.keys.isMovingInSidebar)
        setup.keys.press(.down)
        #expect(setup.steps == [1] && setup.keys.isMovingInSidebar)
        setup.keys.clicked(.page)
        #expect(setup.keys.column == .sidebar, "nothing is open there")
        setup.keys.clicked(.list)
        setup.keys.press(.down)
        #expect(setup.marked == "b")
    }

    @Test func menuAppliesToWhatCanBeSeen() throws {
        let setup = try Setup()
        #expect(setup.target == nil)
        setup.keys.press(.down)
        #expect(setup.target == "a" && setup.keys.target?.isInList == true)
        setup.keys.saw(["c", "d"], in: .list, owner: setup.owner)
        #expect(setup.target == nil, "scrolled away")
        setup.keys.saw(["a", "b"], in: .list, owner: setup.owner)
        #expect(setup.target == "a")
        setup.keys.press(.left)
        #expect(setup.target == nil, "the sidebar has no post")

        // With the mouse nothing is marked, so it is the open post.
        setup.keys.clicked(.list)
        #expect(setup.target == nil)
        setup.open("c", startsOver: true)
        setup.keys.pageChanged()
        setup.showPage(["parent", "c"], start: "c")
        #expect(setup.target == "c" && setup.keys.target?.isInList == false)
        setup.keys.press(.next)
        setup.keys.press(.next)
        setup.keys.press(.up)
        #expect(setup.target == "parent")
    }

    @Test func commandsFromTheMenuKeepTheMark() throws {
        let setup = try Setup()
        setup.keys.press(.down)
        setup.keys.keepingPlace { setup.open("b", startsOver: true) }
        setup.keys.pageChanged()
        #expect(setup.marked == "a" && setup.keys.column == .list)
        // The next change comes from the mouse again.
        setup.open("c", startsOver: true)
        setup.keys.pageChanged()
        #expect(setup.marked == nil)

        let other = try Setup()
        other.keys.keepingPlace { other.open("b", startsOver: true) }
        other.keys.pageChanged()
        other.keys.press(.down)
        #expect(other.marked == "c", "without a mark, the keys continue at the opened post")
    }

    @Test func readsWhatHasTheFocus() throws {
        let setup = try Setup(), row = UUID()
        #expect(setup.keys.focus == nil)
        setup.keys.press(.down)
        #expect(setup.keys.focus?.post?.id == "a")
        setup.keys.press(.open)
        setup.keys.pageChanged()
        setup.showPage(["a"], start: "a")
        setup.keys.offer(.author, of: "a", owner: row, says: { [.init("Ann")] }) {}
        #expect(setup.keys.focus?.post?.id == "a")
        setup.keys.press(.next)
        #expect(setup.keys.focus?.pieces == [.init("Ann")] && setup.keys.focus?.post == nil, "only the part")

        setup.keys.sidebarSays = { [.init("Home")] }
        setup.keys.press(.previous)
        setup.keys.press(.left)
        setup.keys.press(.left)
        #expect(setup.keys.focus?.pieces == [.init("Home")])
        setup.keys.clicked(.list)
        #expect(setup.keys.focus?.post?.id == "a", "without a mark, the post on the right")

        // People and hashtags have no post, notifications have words before it.
        setup.keys.register(.init(ids: { ["p", "n", "x"] }, copies: { $0 == "n" ? setup.copies("n") : [] }, says: { $0 == "x" ? [] : [.init($0)] }, show: { _ in }, open: { _ in }), as: .list, owner: UUID())
        setup.keys.press(.down)
        #expect(setup.keys.focus?.pieces == [.init("p")] && setup.keys.focus?.post == nil)
        setup.keys.press(.down)
        #expect(setup.keys.focus?.pieces == [.init("n")] && setup.keys.focus?.post?.id == "n")
        setup.keys.press(.down)
        #expect(setup.keys.focus == nil)
    }

    @Test func movingOnStopsReading() throws {
        let setup = try Setup()
        var isReading = true, stops = 0
        setup.keys.stopReading = { defer { isReading = false }; if isReading { stops += 1 }; return isReading }
        func stopped(_ move: KeyNavigator.Move) -> Bool { (isReading, stops) = (true, 0); setup.keys.press(move); return stops == 1 }
        #expect(stopped(.down))
        #expect(!stopped(.show) && !stopped(.open), "still the same post")
        setup.keys.pageChanged()
        setup.showPage(["a", "b"], start: "a")
        #expect(stopped(.down) && stopped(.next) && stopped(.open))
        setup.keys.offer(.author, of: "b", owner: UUID()) {}
        setup.keys.press(.next)
        #expect(setup.keys.part == .author)
        #expect(stopped(.escape) && setup.keys.part == .author, "the first Escape only stops")
        isReading = false
        setup.keys.press(.escape)
        #expect(setup.keys.part == nil)
    }

    @Test func firstTabMarksTheFirstVisiblePost() throws {
        let setup = try Setup()
        #expect(setup.marked == nil && !setup.keys.isMovingInSidebar, "nothing is marked at the start")
        setup.keys.saw(["b", "c"], in: .list, owner: setup.owner)
        setup.keys.press(.next)
        #expect(setup.marked == "b" && setup.keys.column == .list)

        // Scrolled away with something open on the right: first back to what can be seen.
        setup.keys.press(.show)
        setup.showPage(["b"], start: "b")
        setup.keys.saw(["c"], in: .list, owner: setup.owner)
        setup.keys.press(.next)
        #expect(setup.marked == "c" && setup.keys.column == .list)
        setup.keys.press(.next)
        #expect(setup.keys.column == .page)
    }

    @Test func leavingTheSearchField() throws {
        let setup = try Setup()
        setup.keys.leaveField()
        #expect(setup.keys.column == .list && setup.marked == "a")
        setup.ids = []
        setup.keys.leaveField()
        #expect(setup.keys.isMovingInSidebar, "without results")
    }

    @Test func foldedEntriesAreSkipped() {
        let all = [1, 2, 3, 4, 5], isVisible = { (n: Int) in n != 3 && n != 4 }
        #expect(KeyNavigator.next(after: 2, by: 1, in: all, isVisible: isVisible) == 5)
        #expect(KeyNavigator.next(after: 3, by: 1, in: all, isVisible: isVisible) == 5, "the chosen one is folded away")
        #expect(KeyNavigator.next(after: 4, by: -1, in: all, isVisible: isVisible) == 2)
        #expect(KeyNavigator.next(after: 5, by: 1, in: all, isVisible: isVisible) == nil)
        #expect(KeyNavigator.next(after: nil, by: 1, in: all, isVisible: isVisible) == 1)
    }
}
