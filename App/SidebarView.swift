import SocialCore
import SwiftUI

struct SidebarView: View {
    @Environment(AccountStore.self) private var store
    @Environment(HomeStream.self) private var stream
    @Environment(Detail.self) private var detail
    @Binding var selection: SidebarItem?

    @State private var request: AccountRequest?
    @State private var folderRequest: FolderRequest?
    @AppStorage(Self.showsAccounts) private var showsAccounts = true
    static let showsAccounts = "sidebarShowsAccounts"
    @AppStorage(Self.showsFolders) private var showsFolders = true
    static let showsFolders = "sidebarShowsFolders"
    @AppStorage(Self.showsLists) private var showsLists = true
    static let showsLists = "sidebarShowsLists"
    #if os(iOS)
    @State private var isShowingSettings = false
    #endif

    var body: some View {
        #if os(iOS)
        // The system would mark the chosen entry a second time, in blue, and move it with the arrows.
        list.focusable(false)
        #else
        list
        #endif
    }

    private var list: some View {
        List {
            Section("All Accounts") {
                SidebarRow(item: .home, selection: $selection, count: stream.newCount(in: .home)) { entry("Home", "house") }
                SidebarRow(item: .notifications, selection: $selection, count: detail.notices.newCount) { entry("Notifications", "bell") }
                SidebarRow(item: .search, selection: $selection) { entry("Search", "magnifyingglass") }
            }
            Section("Folders", isExpanded: $showsFolders) {
                ForEach(detail.folders.all) { folder in
                    SidebarRow(item: .folder(folder.id), selection: $selection) { Label { Text(verbatim: folder.name).lineLimit(1).scaledFont(.body) } icon: { SidebarIcon(name: "folder") } }
                        .contextMenu { FolderCommands(folder: folder, request: $folderRequest) }
                }
                Button { folderRequest = .edit(Folder()) } label: { entry("New Folder…", "plus") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(store.accounts.isEmpty)
            }
            // Made at the service, so there is nothing to add here.
            if !detail.browser.lists.isEmpty {
                Section("Lists", isExpanded: $showsLists) {
                    ForEach(detail.browser.lists) { list in
                        SidebarRow(item: .list(list), selection: $selection) { ListRow(list: list, account: store.accounts.first { $0.id == list.accountID }) }
                    }
                }
            }
            Section("Accounts", isExpanded: $showsAccounts) {
                ForEach(store.accounts) { account in
                    SidebarRow(item: .account(account.id), selection: $selection, count: stream.newCount(in: .account(account.id))) { AccountRow(account: account, problem: stream.problems[account.id]) }
                        .contextMenu { AccountCommands(account: account, request: $request) }
                }
                Button { request = .add } label: { entry("Add Account…", "plus") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .managesAccounts($request)
        .managesFolders($folderRequest)
        #if os(iOS)
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Settings", systemImage: "gearshape") { isShowingSettings = true } } }
        .sheet(isPresented: $isShowingSettings) { SettingsSheet().scaledControls().appTextSize() }
        .pageTitle(Text(verbatim: "FeedHafen"))
        #endif
    }

    /// The sidebar gives labels its own font, unless their parts bring one.
    private func entry(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label { Text(title).scaledFont(.body) } icon: { SidebarIcon(name: icon) }
    }
}

/// The chosen entry always has the accent color. The system would only show it while its own focus is there,
/// and that is somewhere else as soon as a list or a post is used (A28).
private struct SidebarRow<Content: View>: View {
    @Environment(KeyNavigator.self) private var keys
    let item: SidebarItem
    @Binding var selection: SidebarItem?
    var count = 0
    @ViewBuilder let content: Content

    private var isChosen: Bool { selection == item }

    #if os(macOS)
    private static var margins: EdgeInsets { EdgeInsets(top: 4, leading: 7, bottom: 4, trailing: 8) }
    private static var shape: AnyShape { AnyShape(.rect(cornerRadius: 8)) }
    /// The row is a little wider than the place it gives its content.
    private static var overhang: CGFloat { 6 }
    #else
    private static var margins: EdgeInsets { EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 14) }
    private static var shape: AnyShape { AnyShape(.capsule) }
    private static var overhang: CGFloat { 0 }
    #endif

    var body: some View {
        Button { selection = item } label: {
            HStack(spacing: 6) {
                content.frame(maxWidth: .infinity, alignment: .leading)
                if count > 0 { Text(count, format: .number).monospacedDigit().scaledFont(.small).modifier(SidebarDetail()) }
            }
            .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .environment(\.backgroundProminence, isChosen ? .increased : .standard)
            .padding(Self.margins)
            .frame(maxHeight: .infinity)
            .background { if isChosen { Self.shape.fill(Color.accentColor) } }
            // The keys are here.
            .overlay { if isChosen, keys.isMovingInSidebar { Self.shape.stroke(.white, lineWidth: 1.5).padding(3) } }
            .contentShape(.rect)
            .transaction { $0.animation = nil } // dark letters on the color for a moment
        }
        .buttonStyle(SteadyStyle())
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .listRowInsets(EdgeInsets(top: 0, leading: -Self.overhang, bottom: 0, trailing: -Self.overhang))
    }
}

private struct SteadyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// The list would color it itself, but not know of the chosen entry.
private struct SidebarIcon: View {
    @Environment(\.backgroundProminence) private var prominence
    let name: String

    var body: some View { Image(systemName: name).foregroundStyle(prominence == .increased ? Color.white : .accentColor) }
}

/// The usual gray would be hard to read on the accent color.
private struct SidebarDetail: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View { content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary)) }
}

/// Two accounts may have lists of the same name.
private struct ListRow: View {
    let list: OwnList
    let account: Account?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                list.timeline.title.lineLimit(1).scaledFont(.body)
                if let account {
                    Text(verbatim: "\(account.service.name) · \(account.handle)")
                        .scaledFont(.small).modifier(SidebarDetail()).lineLimit(1).truncationMode(.middle)
                }
            }
        } icon: { SidebarIcon(name: list.timeline.symbol) }
        .accessibilityElement(children: .combine)
    }
}

struct AccountRow: View {
    let account: Account
    let problem: AccountError?

    private var warning: Text? {
        if account.needsLogin { return Text("Sign-in needed") }
        return problem.map(errorText)
    }

    var body: some View {
        HStack(spacing: 8) {
            AsyncImage(url: account.avatarURL) { $0.resizable().scaledToFill() } placeholder: {
                Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.tertiary)
            }
            .frame(width: 26, height: 26)
            .clipShape(.circle)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: account.name).lineLimit(1)
                Text(verbatim: "\(account.service.name) · \(account.handle)")
                    .scaledFont(.small).modifier(SidebarDetail()).lineLimit(1).truncationMode(.middle)
            }
            if let warning {
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(warning)
                    .accessibilityLabel(warning)
            }
        }
        .scaledFont(.body)
        .accessibilityElement(children: .combine)
    }
}
