import SocialCore
import SwiftUI

/// The common stream, or the posts of one account.
struct StreamView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(HomeStream.self) private var stream
    @Environment(Detail.self) private var detail
    let timeline: TimelineID
    /// False if the surrounding view shows the counter before buttons of its own.
    var showsCounter = true

    var body: some View {
        let items = stream.items(in: timeline)
        Group {
            if !items.isEmpty {
                StreamList(timeline: timeline, items: items, start: stream.position(in: timeline))
            } else if accounts.accounts.isEmpty {
                ContentUnavailableView("No Posts", systemImage: "text.bubble", description: Text("Add an account to see its posts here."))
            } else if stream.isRestoring || stream.isRefreshing(timeline) {
                ProgressView("Loading Posts…")
            } else {
                ContentUnavailableView("No Posts", systemImage: "text.bubble")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .newPostButton()
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { refresh(timeline, stream, detail) }
                .keyboardShortcut("r")
                .disabled(stream.isRefreshing(timeline))
        }
        .toolbar { if showsCounter { AboveCounter(timeline: timeline) } }
    }
}

/// How many posts are above and how many of them are new; blue as long as there are new ones (A7). In the bar, so it covers
/// no post, and before the other buttons, so they keep their places when it comes and goes.
struct AboveCounter: View {
    @Environment(HomeStream.self) private var stream
    let timeline: TimelineID

    var body: some View {
        let count = stream.aboveCount(in: timeline), new = stream.newCount(in: timeline)
        if count > 0 {
            let stopsAtNew = stream.stopsAtNew(in: timeline)
            // Not a label: the bar would show its symbol only.
            let numbers = HStack(spacing: 4) {
                if new > 0, new < count { Text("\(new) new").monospacedDigit(); Text(verbatim: "·") }
                Image(systemName: "arrow.up")
                Text(count, format: .number).monospacedDigit()
            }
            .padding(.horizontal, 4)
            let button = Button { stream.goUp(in: timeline) } label: { numbers }
            #if os(macOS)
            // In the bar, a right-click brings the menu of the bar itself.
            if stream.canGoToNew(in: timeline) {
                Menu { menu } label: { Image(systemName: "chevron.down") }.menuIndicator(.hidden)
                    .help("Choose where to go").accessibilityLabel("Choose where to go")
            }
            #endif
            Group {
                if new > 0 { button.buttonStyle(.glassProminent).tint(Color(red: 0.1, green: 0.35, blue: 0.75)) } else { button }
            }
            .help(stopsAtNew ? "Go to the first new post" : "Go to the newest post")
            .accessibilityLabel(Text("\(count) posts above"))
            .accessibilityValue(new > 0 ? Text("\(new) new posts") : Text(verbatim: ""))
            .accessibilityHint(stopsAtNew ? Text("Go to the first new post") : Text("Go to the newest post"))
            #if os(iOS)
            .contextMenu { menu }
            #endif
        } else if stream.hasSkipped(in: timeline) {
            Button { stream.goToNew(in: timeline) } label: { Image(systemName: "arrow.uturn.down").padding(.horizontal, 4) }
                .help("Back to where you stopped reading").accessibilityLabel("Back to where you stopped reading")
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Go to the First New Post", systemImage: "arrow.up") { stream.goToNew(in: timeline) }.disabled(!stream.canGoToNew(in: timeline))
        Button("Go to the Newest Post", systemImage: "arrow.up.to.line") { stream.goToTop(of: timeline) }
    }
}

/// Separates new posts from those that were there before (A7).
private struct NewPostsLine: View {
    var body: some View {
        HStack(spacing: 8) {
            line
            Label("New Posts", systemImage: "arrow.up").labelStyle(.titleAndIcon).scaledFont(.small, .medium).fixedSize()
            line
        }
        .foregroundStyle(Color(red: 0.2, green: 0.5, blue: 0.95))
        .padding(.horizontal, 14).padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private var line: some View { Rectangle().frame(height: 1).opacity(0.6) }
}

/// The common stream brings the notifications along (A6).
@MainActor private func refresh(_ timeline: TimelineID, _ stream: HomeStream, _ detail: Detail) {
    Task { await stream.refresh(timeline) }
    if timeline == .home { Task { await detail.notices.refresh() } }
}

private struct StreamList: View {
    @Environment(HomeStream.self) private var stream
    @Environment(Detail.self) private var detail
    let timeline: TimelineID
    let items: [StreamItem]
    /// Post at the upper edge. SwiftUI keeps it in place when posts arrive above it.
    @State private var topPost: StreamItem.ID?

    init(timeline: TimelineID, items: [StreamItem], start: StreamItem.ID?) {
        self.timeline = timeline
        self.items = items
        _topPost = State(initialValue: start)
    }

    var body: some View {
        let newStart = stream.newStart(in: timeline)
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    VStack(spacing: 0) {
                        PostView(post: item.entry.post, sharer: item.entry.repostedBy, shareDate: item.entry.repostedBy == nil ? nil : item.entry.date, copies: item.copies, isInStream: true)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .background(detail.rootPostID == item.id ? Color.accentColor.opacity(0.12) : .clear)
                            .keyMark(item.id, in: .list, post: item.entry.post.id)
                            .onRowTap { detail.open(item) }
                            .accessibilityAction(named: Text("Show Conversation")) { detail.open(item) }
                        if item.id == newStart { NewPostsLine() } else { Divider() }
                    }
                }
            }
            .scrollTargetLayout()
            footer
        }
        .scrollPosition(id: $topPost, anchor: .rowTop)
        .takesKeys(as: .list, .init { stream.items(in: timeline).map(\.id) } copies: { id in stream.items(in: timeline).first { $0.id == id }?.copies ?? [] } show: { topPost = $0 } open: { id in
            if let item = stream.items(in: timeline).first(where: { $0.id == id }) { detail.open(item) }
        })
        .onChange(of: topPost) { if let topPost { stream.read(topPost, in: timeline) } }
        .onChange(of: stream.topRequest(in: timeline)) { topPost = stream.position(in: timeline) }
        .pullToRefresh(isRefreshing: stream.isRefreshing(timeline), onMove: { stream.setMoving($0, timeline) }) { refresh(timeline, stream, detail) }
    }

    @ViewBuilder private var footer: some View {
        Group {
            if stream.hasOlder(in: timeline) {
                Button("Load Older Posts") { Task { await stream.loadOlder(timeline) } }
                    .disabled(stream.isLoadingOlder(timeline))
                    // A new count means a new footer, so scrolling on loads again.
                    .onScrollVisibilityChange { if $0 { Task { await stream.loadOlder(timeline) } } }
                    .id(items.count)
            } else {
                Text("No older posts").foregroundStyle(.secondary)
            }
        }
        .scaledControls()
        .padding(20)
    }
}
