#if os(iOS)
import SocialCore
import SwiftUI

/// Narrow windows: tabs at the bottom, pages slide over the lists (A19).
struct PhoneView: View {
    enum Tab: String, CaseIterable { case home, notifications, discover, accounts }

    /// What lies above the list of a tab.
    enum Page: Hashable {
        case account(Account.ID), timeline(BrowseTimeline, Account.ID), search, folder(Folder.ID), detail(Detail.Page)
    }

    @Environment(AccountStore.self) private var store
    @Environment(HomeStream.self) private var stream
    @Environment(Detail.self) private var detail
    @Environment(Composer.self) private var composer
    @Environment(Navigation.self) private var navigation
    @State private var tab = Tab.home
    /// What lies above the list of each tab: first lists, above them the pages of `Detail`.
    /// Stored, because a navigation stack loses a computed path when the tab changes.
    @State private var paths: [Tab: [Page]] = [:]

    var body: some View {
        TabView(selection: $tab) {
            SwiftUI.Tab("Home", systemImage: "house", value: Tab.home) {
                page(.home) { StreamView(timeline: .home).pageTitle(Text("Home")) }
            }
            .badge(stream.newCount(in: .home))
            SwiftUI.Tab("Notifications", systemImage: "bell", value: Tab.notifications) {
                page(.notifications) { NotificationsView().pageTitle(Text("Notifications")) }
            }
            .badge(detail.notices.newCount)
            SwiftUI.Tab("Discover", systemImage: "safari", value: Tab.discover) {
                page(.discover) { DiscoverView().pageTitle(Text("Discover")) }
            }
            SwiftUI.Tab("Accounts", systemImage: "person.2", value: Tab.accounts) {
                page(.accounts) { AccountList().pageTitle(Text("Accounts")) }
            }
        }
        .onAppear { detail.show(tab.rawValue) }
        .onChange(of: navigation.request, initial: true) { if let place = navigation.request { go(to: place) } }
        .onChange(of: tab) { detail.show(tab.rawValue) }
        .onChange(of: paths[tab]) { composer.preferredAccountID = currentAccount }
        .onChange(of: tab) { composer.preferredAccountID = currentAccount }
        .onChange(of: store.accounts.map(\.id)) { _, ids in
            for key in paths.keys {
                paths[key]?.removeAll { page in
                    switch page {
                    case .account(let id), .timeline(_, let id): !ids.contains(id)
                    case .search, .folder, .detail: false
                    }
                }
            }
        }
        // Perhaps on another device.
        .onChange(of: detail.folders.all.map(\.id)) { _, ids in
            for key in paths.keys { paths[key]?.removeAll { if case .folder(let id) = $0 { !ids.contains(id) } else { false } } }
        }
    }

    /// Leaves what lies above the list of that tab.
    private func go(to place: SidebarItem) {
        navigation.request = nil
        let (new, page): (Tab, Page?) = switch place {
        case .home: (.home, nil)
        case .notifications: (.notifications, nil)
        case .search: (.discover, .search)
        case .folder(let id): (.discover, .folder(id))
        case .list(let list): (.discover, .timeline(list.timeline, list.accountID))
        case .account(let id): (.accounts, .account(id))
        }
        detail.goBack(to: 0, in: new.rawValue)
        paths[new] = page.map { [$0] } ?? []
        tab = new
    }

    private var currentAccount: Account.ID? {
        switch lists(tab).last { case .account(let id), .timeline(_, let id): id; default: nil }
    }

    private func lists(_ tab: Tab) -> [Page] {
        (paths[tab] ?? []).filter { if case .detail = $0 { false } else { true } }
    }

    private func path(_ tab: Tab) -> Binding<[Page]> {
        Binding { paths[tab] ?? [] } set: { new in
            paths[tab] = new
            // Pages are only opened through `Detail`; here they can only be left.
            detail.goBack(to: new.count - lists(tab).count, in: tab.rawValue)
        }
    }

    private func page(_ tab: Tab, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack(path: path(tab)) {
            root()
                .overlay(alignment: .bottomTrailing) { writeButton }
                .navigationDestination(for: Page.self) { page in
                    switch page {
                    case .account(let id):
                        if let account = store.accounts.first(where: { $0.id == id }) {
                            AccountView(account: account).pageTitle(Text(verbatim: account.name)).overlay(alignment: .bottomTrailing) { writeButton }
                        }
                    case .timeline(let timeline, let id):
                        BrowseView(model: detail.browser.model(timeline, of: id)).pageTitle(timeline.title).overlay(alignment: .bottomTrailing) { writeButton }
                    case .search:
                        SearchView().pageTitle(Text("Search")).overlay(alignment: .bottomTrailing) { writeButton }
                    case .folder(let id):
                        if let folder = detail.folders[id] { FolderView(folder: folder).pageTitle(Text(verbatim: folder.name)).overlay(alignment: .bottomTrailing) { writeButton } }
                    case .detail(let page):
                        DetailPageView(page: page)
                            .pageTitle(page.title)
                            .toolbar { Button("Reload", systemImage: "arrow.clockwise") { detail.reload() }.disabled(detail.isLoading) }
                    }
                }
        }
        .onChange(of: detail.pages(in: tab.rawValue), initial: true) { _, pages in paths[tab] = lists(tab) + pages.map(Page.detail) }
    }

    @ViewBuilder private var writeButton: some View {
        if !store.accounts.isEmpty {
            Button { composer.startNew() } label: {
                Image(systemName: "square.and.pencil").font(.title2).frame(width: 34, height: 40)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.circle)
            .padding(.trailing, 16).padding(.bottom, 12)
            .accessibilityLabel("New Post")
        }
    }
}

private extension Detail.Page {
    var title: Text {
        switch self {
        case .conversation: Text("Conversation")
        case .profile: Text("Profile")
        case .people: Text("People")
        case .tag(let model): model.timeline.title
        case .foundTag(let model): model.title
        }
    }
}

/// Public timelines and feeds of all accounts (A12).
private struct DiscoverView: View {
    @Environment(AccountStore.self) private var store
    @Environment(Detail.self) private var detail
    @State private var request: FolderRequest?

    var body: some View {
        List {
            if !store.accounts.isEmpty {
                NavigationLink(value: PhoneView.Page.search) { Label("Search", systemImage: "magnifyingglass") }
                Section {
                    ForEach(detail.folders.all) { folder in
                        NavigationLink(value: PhoneView.Page.folder(folder.id)) { Label { Text(verbatim: folder.name) } icon: { Image(systemName: "folder") } }
                            .contextMenu { FolderCommands(folder: folder, request: $request) }
                    }
                    Button("New Folder…", systemImage: "plus") { request = .edit(Folder()) }
                } header: { Text("Folders").textCase(nil) }
            }
            ForEach(store.accounts) { account in
                let timelines = detail.browser.timelines(of: account)
                Section {
                    ForEach(timelines, id: \.self) { timeline in
                        NavigationLink(value: PhoneView.Page.timeline(timeline, account.id)) {
                            Label { timeline.title } icon: { Image(systemName: timeline.symbol) }
                        }
                    }
                    if detail.browser.couldNotLoad(account) {
                        Text("Your feeds could not be loaded.").foregroundStyle(.secondary)
                        Button("Try Again") { Task { await detail.browser.loadPinned(of: account, again: true) } }
                    } else if timelines.isEmpty {
                        Text("This account offers no other timelines.").foregroundStyle(.secondary)
                    }
                } header: { Text(verbatim: "\(account.service.name) · \(account.handle)").textCase(nil) }
                .task { await detail.browser.loadPinned(of: account) }
            }
        }
        .managesFolders($request)
        .contentMargins(.bottom, 80, for: .scrollContent)
        .overlay { if store.accounts.isEmpty { ContentUnavailableView("No accounts yet", systemImage: "person.2") } }
    }
}

private struct AccountList: View {
    @Environment(AccountStore.self) private var store
    @Environment(HomeStream.self) private var stream
    @State private var request: AccountRequest?
    @State private var isShowingSettings = false

    var body: some View {
        List {
            ForEach(store.accounts) { account in
                NavigationLink(value: PhoneView.Page.account(account.id)) { AccountRow(account: account, problem: stream.problems[account.id]) }
                    .badge(stream.newCount(in: .account(account.id)))
                    .contextMenu { AccountCommands(account: account, request: $request) }
            }
            Button("Add Account…", systemImage: "plus") { request = .add }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .toolbar { Button("Settings", systemImage: "gearshape") { isShowingSettings = true } }
        .sheet(isPresented: $isShowingSettings) { SettingsSheet().scaledControls().appTextSize() }
        .managesAccounts($request)
    }
}
#endif
