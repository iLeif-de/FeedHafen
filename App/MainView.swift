import SocialCore
import SwiftUI

enum SidebarItem: Hashable {
    case home
    case notifications
    case search
    case folder(Folder.ID)
    case list(OwnList)
    case account(Account.ID)
}

/// Where a shortcut wants the app to be (A24). The window that shows it takes the request away.
@MainActor @Observable final class Navigation {
    var request: SidebarItem?
    /// Command-F leads into the search field, also past old results.
    var wantsToType = false
}

#if os(macOS)
struct MainWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // Without a shortcut: Command-0 belongs to the text size as long as the window is there (A15).
        CommandGroup(before: .windowList) { Button("Main Window") { MainWindow.show(openWindow) } }
    }
}

@MainActor enum MainWindow {
    static var current: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(MainView.windowID) == true && ($0.isVisible || $0.isMiniaturized) } }

    static func show(_ open: OpenWindowAction) {
        // Opening it again would make a second one.
        if let current { current.makeKeyAndOrderFront(nil) } else { open(id: MainView.windowID) }
    }

    /// Command-0 opens the closed window. The menu would not do: it does not reliably follow when a shortcut moves from one item to another.
    static func listen(_ open: OpenWindowAction) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isTaken = MainActor.assumeIsolated {
                guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.charactersIgnoringModifiers == "0", current == nil else { return false }
                show(open)
                return true
            }
            return isTaken ? nil : event
        }
    }
    private static var monitor: Any?
}
#endif

/// Everything that belongs to the whole window, around the columns or the tabs.
struct MainView: View {
    static let windowID = "main"

    @Environment(\.scenePhase) private var phase
    @Environment(AccountStore.self) private var accounts
    @Environment(HomeStream.self) private var stream
    @Environment(Detail.self) private var detail
    @Environment(Reactions.self) private var reactions
    @Environment(Composer.self) private var composer
    @Environment(Speaker.self) private var speaker
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #else
    @Environment(\.openWindow) private var openWindow
    #endif

    /// Not the scene phase: on the iPhone it also changes when only the Control Center was open.
    #if os(iOS)
    private static let cameBack = UIApplication.willEnterForegroundNotification
    #else
    private static let cameBack = NSApplication.didBecomeActiveNotification
    #endif

    var body: some View {
        Group {
            #if os(iOS)
            if width == .compact { PhoneView() } else { ColumnsView() }
            #else
            ColumnsView().onAppear { MainWindow.listen(openWindow) }
            #endif
        }
        .listensToTouches()
        .alert("That Did Not Work", isPresented: Binding { reactions.failure != nil } set: { if !$0 { reactions.failure = nil } }, presenting: reactions.failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { errorText($0) }
        .showsPrompts()
        .sheet(item: Binding { composer.current } set: { if $0 == nil { composer.close() } }, onDismiss: { composer.openShared() }) { ComposeView(model: $0).scaledControls().appTextSize() }
        .task { composer.openShared() }
        .onChange(of: composer.current == nil) { _, isClosed in if !isClosed { speaker.stop() } }
        // Fetches at launch, when the app comes back, and on request (D-027).
        .task {
            async let notices: Void = detail.notices.start()
            async let preferences: Void = accounts.refreshPreferences()
            async let lists: Void = detail.browser.refreshPinned()
            await stream.start()
            await notices
            await preferences
            await lists
        }
        // And while it stays open (D-035). The clock rests while the Mac sleeps, so waking up does not fetch before the network is back.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HomeStream.secondsBetweenLooks), clock: .suspending)
                guard !Task.isCancelled else { return }
                #if os(iOS)
                // Asked anew each time; the scene phase would stay as it was when this began.
                guard UIApplication.shared.applicationState != .background else { continue }
                #endif
                // Another window may have just done it.
                let gap = HomeStream.secondsBetweenLooks - 5
                async let notices: Void = detail.notices.refreshAfterReturn(after: gap)
                await stream.refreshAfterReturn(after: gap)
                await notices
                await accounts.refreshPreferences()
            }
        }
        // Something may have arrived from the other devices (A20).
        .onChange(of: phase) { if phase == .active { accounts.sync() } }
        .onReceive(NotificationCenter.default.publisher(for: Self.cameBack)) { _ in
            composer.openShared()
            Task { await stream.refreshAfterReturn() }
            Task { await detail.notices.refreshAfterReturn() }
            Task { await accounts.refreshPreferences() }
            Task { await detail.browser.refreshPinned() }
        }
        .onChange(of: accounts.accounts) { old, new in
            stream.accountsChanged()
            detail.accountsChanged()
            composer.openShared()
            Task { await accounts.refreshPreferences() }
            Task { await detail.browser.refreshPinned() }
            // Added or signed in again: load right away.
            let usable = { (list: [Account]) in Set(list.filter { !$0.needsLogin }.map(\.id)) }
            for id in usable(new).subtracting(usable(old)) { Task { await stream.refresh(.account(id)) }
                Task { await detail.notices.refresh(id) }
            }
        }
    }
}

/// Three columns: accounts, stream, conversation.
private struct ColumnsView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    @Environment(Composer.self) private var composer
    @Environment(KeyNavigator.self) private var keys
    @Environment(Navigation.self) private var navigation
    @State private var selection: SidebarItem? = .home
    @AppStorage(SidebarView.showsAccounts) private var showsAccounts = true
    @AppStorage(SidebarView.showsFolders) private var showsFolders = true
    @AppStorage(SidebarView.showsLists) private var showsLists = true
    /// Not chosen with the mouse, so the keys already are where they belong.
    @State private var ownChoice: SidebarItem?

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 180, ideal: 230)
                .background { SidebarProbe(keys: keys) }
                .background { TouchArea(place: .column(.sidebar)) }
        } content: {
            Group {
                switch selection {
                case .notifications:
                    NotificationsView().pageTitle(Text("Notifications"))
                case .search:
                    SearchView().pageTitle(Text("Search"))
                case .folder(let id):
                    if let folder = detail.folders[id] { FolderView(folder: folder).id(id).pageTitle(Text(verbatim: folder.name)) }
                case .list(let list):
                    BrowseView(model: detail.browser.model(list.timeline, of: list.accountID)).id(list).pageTitle(list.timeline.title)
                case .home, nil:
                    StreamView(timeline: .home).pageTitle(Text("Home"))
                case .account(let id):
                    if let account = accounts.accounts.first(where: { $0.id == id }) { AccountView(account: account).id(id).pageTitle(Text(verbatim: account.name)) }
                }
            }
            .navigationSplitViewColumnWidth(min: 320, ideal: 460)
            .environment(\.offersNewPost, true)
        } detail: {
            DetailView()
        }
        .background {
            // Command-F works from everywhere in the window.
            Button("Search") { keys.leaveSidebar(); choose(.search); navigation.wantsToType = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
        .listensToKeys()
        .focusedSceneValue(\.keys, keys)
        .onChange(of: navigation.request, initial: true) {
            guard let place = navigation.request else { return }
            navigation.request = nil
            keys.leaveSidebar()
            choose(place)
        }
        .onAppear { (keys.stepInSidebar, keys.sidebarSays) = (step, says) }
        .onDisappear { (keys.stepInSidebar, keys.sidebarSays) = (nil, nil) }
        .onChange(of: selection) {
            if selection != ownChoice { keys.clicked(.sidebar) }
            ownChoice = nil
            composer.preferredAccountID = switch selection {
            case .account(let id): id
            case .list(let list): list.accountID
            default: nil
            }
        }
        // Perhaps on another device.
        .onChange(of: detail.folders.all) { _, new in
            if case .folder(let id) = selection, !new.contains(where: { $0.id == id }) { choose(.home) }
        }
        // A list may have been renamed or deleted at the service.
        .onChange(of: detail.browser.lists) {
            guard case .list(let old) = selection else { return }
            if let list = detail.browser.present(old) { choose(.list(list)) } else {
                choose(accounts.accounts.contains { $0.id == old.accountID } ? .account(old.accountID) : .home)
            }
        }
        .onChange(of: accounts.accounts) { _, new in
            if case .account(let id) = selection, !new.contains(where: { $0.id == id }) { choose(.home) }
        }
    }

    private func says() -> [SpokenPiece] {
        switch selection {
        case .home, nil: .label("Home")
        case .notifications: .label("Notifications")
        case .search: .label("Search")
        case .folder(let id): detail.folders[id].map { [.init($0.name)] } ?? []
        case .list(let list): switch list.timeline {
            case .list(_, let name), .ownList(_, let name): [.init(name)]
            default: []
            }
        case .account(let id): accounts.accounts.first { $0.id == id }.map { [.init("\($0.name), \($0.service.name)")] } ?? []
        }
    }

    private func step(_ distance: Int) {
        let folders = detail.folders.all.map { SidebarItem.folder($0.id) }, lists = detail.browser.lists.map(SidebarItem.list), own = accounts.accounts.map { SidebarItem.account($0.id) }
        let next = KeyNavigator.next(after: selection, by: distance, in: [.home, .notifications, .search] + folders + lists + own) { item in
            switch item {
            case .folder: showsFolders
            case .list: showsLists
            case .account: showsAccounts
            default: true
            }
        }
        if let next { choose(next) }
    }

    private func choose(_ item: SidebarItem) {
        guard item != selection else { return }
        (ownChoice, selection) = (item, item)
    }
}

extension EnvironmentValues {
    /// True in the middle column; tabs have a button of their own above the list.
    @Entry var offersNewPost = false
}

extension View {
    /// In the middle column, because the sidebar may be hidden. Goes before all other toolbars of a view:
    /// the first one ends up at the edge, where nothing moves it.
    func newPostButton() -> some View { modifier(NewPostButton()) }
}

private struct NewPostButton: ViewModifier {
    @Environment(\.offersNewPost) private var isOffered
    @Environment(AccountStore.self) private var accounts
    @Environment(Composer.self) private var composer

    func body(content: Content) -> some View {
        content.toolbar {
            if isOffered {
                Button("New Post", systemImage: "square.and.pencil") { composer.startNew() }.disabled(accounts.accounts.isEmpty)
            }
        }
    }
}
