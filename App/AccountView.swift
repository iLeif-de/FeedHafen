import SocialCore
import SwiftUI

/// One account: its home timeline, and the other timelines it offers (A12).
struct AccountView: View {
    @Environment(Detail.self) private var detail
    let account: Account
    /// nil is the home timeline.
    @State private var choice: BrowseTimeline?

    var body: some View {
        let others = detail.browser.timelines(of: account)
        Group {
            if let choice {
                BrowseView(model: detail.browser.model(choice, of: account.id)).id(choice)
            } else {
                StreamView(timeline: .account(account.id), showsCounter: false)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !others.isEmpty || detail.browser.couldNotLoad(account) {
                VStack(spacing: 0) {
                    Group {
                        if others.isEmpty {
                            HStack {
                                Text("Your feeds could not be loaded.").foregroundStyle(.secondary)
                                Button("Try Again") { Task { await detail.browser.loadPinned(of: account, again: true) } }
                            }
                        } else if others.count <= 3, account.service.network == .activityPub {
                            picker(others).pickerStyle(.segmented)
                        } else {
                            // Feeds and lists have long names and there may be many.
                            picker(others).pickerStyle(.menu)
                        }
                    }
                    .labelsHidden().padding(.horizontal, 14).padding(.vertical, 8)
                    Divider()
                }
                .background(.background)
            }
        }
        .toolbar {
            Button("My Profile", systemImage: "person.crop.circle") { detail.openOwnProfile(account) }
        }
        .toolbar { if choice == nil { AboveCounter(timeline: .account(account.id)) } }
        .task { await detail.browser.loadPinned(of: account) }
        // A list may have been renamed or deleted at the service.
        .onChange(of: others) { if let old = choice { choice = detail.browser.present(old, of: account) } }
    }

    private func picker(_ others: [BrowseTimeline]) -> some View {
        Picker("Timeline", selection: $choice) {
            Text("Home").tag(BrowseTimeline?.none)
            ForEach(others, id: \.self) { $0.title.tag(Optional($0)) }
        }
    }
}

extension BrowseTimeline {
    var title: Text {
        switch self {
        case .explore: Text("Explore")
        case .server: Text("Server")
        case .world: Text("World")
        case .feed(_, let name), .list(_, let name), .ownList(_, let name): Text(verbatim: name)
        case .tag(let name): Text(verbatim: "#\(name)")
        }
    }

    var symbol: String {
        switch self {
        case .explore: "sparkles"
        case .server: "building.2"
        case .world: "globe"
        case .feed, .tag: "number"
        case .list, .ownList: "list.bullet"
        }
    }
}

struct BrowseView: View {
    @Environment(Detail.self) private var detail
    let model: BrowseModel

    var body: some View {
        Group {
            if model.entries.isEmpty, model.isLoading {
                ProgressView("Loading Posts…")
            } else if model.entries.isEmpty, model.problem == nil {
                ContentUnavailableView("No Posts", systemImage: "text.bubble")
            } else if model.entries.isEmpty, model.problem == .timelineUnavailable {
                ContentUnavailableView { Label("No Posts", systemImage: "text.bubble") } description: { errorText(AccountError.timelineUnavailable) }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.entries) { entry in
                                EntryRow(entry: entry, accountID: model.accountID, isInStream: true)
                                Divider()
                            }
                            ListFooter(isLoading: model.isLoading, problem: model.problem, hasMore: model.hasMore, count: model.entries.count) { model.loadMore() } reload: { model.reload() }
                        }
                        .scrollTargetLayout()
                    }
                    .takesKeys(as: .list, .init { model.entries.map(\.id) } copies: { id in model.entries.first { $0.id == id }.map { [.init(accountID: model.accountID, post: $0.post)] } ?? [] } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                        if let entry = model.entries.first(where: { $0.id == id }) { detail.open(entry.post, through: model.accountID, sharer: entry.repostedBy, startsOver: true) }
                    })
                    .pullToRefresh(isRefreshing: model.isLoading && !model.entries.isEmpty) { model.reload() }
                    .id(model.reloads)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .newPostButton()
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { model.reload() }
                .keyboardShortcut("r")
                .disabled(model.isLoading)
        }
    }
}

/// A post in a timeline or profile that belongs to one account.
struct EntryRow: View {
    @Environment(Detail.self) private var detail
    let entry: TimelineEntry
    let accountID: Account.ID
    /// In the middle column, where a click starts the right one over.
    let isInStream: Bool

    var body: some View {
        PostView(post: entry.post, sharer: entry.repostedBy, shareDate: entry.repostedBy == nil ? nil : entry.date,
                 copies: [.init(accountID: accountID, post: entry.post)], showsOrigin: false, isInStream: isInStream)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(isInStream && detail.rootPostID == entry.post.id ? Color.accentColor.opacity(0.12) : .clear)
            .keyMark(entry.id, in: isInStream ? .list : .page, post: entry.post.id)
            .onRowTap { open() }
            .accessibilityAction(named: Text("Show Conversation")) { open() }
    }

    private func open() { detail.open(entry.post, through: accountID, sharer: entry.repostedBy, startsOver: isInStream) }
}
