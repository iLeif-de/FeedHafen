import SocialCore
import SwiftUI

/// What happened around the own accounts, in one list (A6).
struct NotificationsView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    private var notices: Notices { detail.notices }
    /// Notification at the upper edge; nil is the top. Keeps the place when new ones arrive above it.
    @State private var topNotice: Notice.ID?

    var body: some View {
        let failed = accounts.accounts.filter { $0.needsLogin || notices.problems[$0.id] != nil }
        Group {
            if !notices.items.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(notices.items) { notice in
                            VStack(spacing: 0) {
                                NoticeRow(notice: notice, isNew: notices.highlighted.contains(notice.id)).keyMark(notice.id, in: .list, post: notice.post?.id)
                                Divider()
                            }
                        }
                    }
                    .scrollTargetLayout()
                    LazyVStack(spacing: 0) {
                        ListFooter(isLoading: notices.isLoadingOlder, problem: nil, hasMore: notices.hasOlder, count: notices.items.count) { Task { await notices.loadOlder() } } reload: {}
                    }
                }
                .scrollPosition(id: $topNotice, anchor: .rowTop)
                .takesKeys(as: .list, .init { notices.items.map(\.id) } copies: { id in
                    notices.items.first { $0.id == id }.flatMap { notice in notice.post.map { [.init(accountID: notice.accountID, post: $0)] } } ?? []
                } says: { id in
                    notices.items.first { $0.id == id }.map { [.init($0.spoken)] } ?? []
                } show: { topNotice = $0 } open: { id in
                    if let notice = notices.items.first(where: { $0.id == id }) { detail.open(notice) }
                })
                // Whoever is at the top sees what is new; they have no counter for it.
                .onChange(of: notices.items.first?.id) { old, new in if topNotice == nil || topNotice == old { topNotice = new } }
                .pullToRefresh(isRefreshing: notices.isRefreshing) { refresh() }
                .id(notices.reloads)
            } else if notices.isRefreshing {
                ProgressView("Loading Notifications…")
            } else {
                ContentUnavailableView("No Notifications", systemImage: "bell")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !failed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(failed) { account in
                        let reason = account.needsLogin ? Text("Sign-in needed") : errorText(notices.problems[account.id] ?? .noConnection)
                        Label { Text("\("\(account.service.name) (\(account.handle))"): \(reason)") } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                    Divider()
                }
                .scaledFont(.callout).padding(.horizontal, 14).padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background)
            }
        }
        .newPostButton()
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { refresh() }
                .keyboardShortcut("r")
                .disabled(notices.isRefreshing)
        }
        .onAppear { notices.open() }
        .onDisappear { notices.close() }
    }

    private func refresh() {
        topNotice = nil
        Task { await notices.refresh() }
    }
}

private struct NoticeRow: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    let notice: Notice
    let isNew: Bool
    @State private var isTranslating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if notice.showsWholePost, let post = notice.post {
                title.scaledFont(.callout).foregroundStyle(.secondary)
                PostView(post: post, copies: [.init(accountID: notice.accountID, post: post)], isInStream: true, hasMenu: false, marksReply: false)
            } else {
                summary
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(notice.post != nil && detail.rootPostID == notice.post?.id ? Color.accentColor.opacity(0.12) : .clear)
        .overlay(alignment: .leading) {
            if isNew { Rectangle().fill(Color.accentColor).frame(width: 3).accessibilityLabel("New") }
        }
        .onRowTap { open() }
        .contextMenu { commands }
        .translates(notice.post?.translatable, isPresented: $isTranslating)
        .accessibilityAction(named: notice.post == nil ? Text("Show Profile") : Text("Show Conversation")) { open() }
    }

    @ViewBuilder private var commands: some View {
        if let post = notice.post {
            Button("Show Conversation", systemImage: "bubble.left.and.bubble.right") { open() }
            // The author of the post has an entry of their own below.
            if let person = notice.person, person.id != post.author.id {
                Button("Show Profile of \(person.name)", systemImage: "person.crop.circle") { openPerson() }
            }
            Divider()
            PostCommands(post: post, copies: [.init(accountID: notice.accountID, post: post)], isInStream: true) { isTranslating = true }
        } else if let person = notice.person {
            PersonCommands(person: person, accountIDs: [notice.accountID], isInStream: true)
        }
    }

    private var title: some View {
        Label { Text(notice.sentence) } icon: { Image(systemName: symbol.name).foregroundStyle(symbol.color) }
            .tint(.primary)
            .environment(\.openURL, OpenURLAction { _ in openPerson(); return .handled })
    }

    /// Who did something, and to which post.
    private var summary: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { openPerson() } label: { AvatarView(url: notice.person?.avatarURL, size: 40) }
                .buttonStyle(.plain).accessibilityHidden(true)
                .contextMenu { if let person = notice.person { PersonCommands(person: person, accountIDs: [notice.accountID], isInStream: true) } }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 4)
                    TimeText(date: notice.date)
                }
                if let post = notice.post {
                    preview(post).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                } else if let person = notice.person {
                    Text(verbatim: "@\(person.handle)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                if let account = accounts.accounts.first(where: { $0.id == notice.accountID }) {
                    OriginLabel(accounts: [account]).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// A warning hides the text here too.
    private func preview(_ post: Post) -> Text {
        if let warning = post.contentWarning { return Text("\(Image(systemName: "exclamationmark.triangle")) \(warning)") }
        // Without links, because a click opens the conversation.
        if !post.text.characters.isEmpty { return Text(verbatim: String(post.text.characters)) }
        return Text("Post without text")
    }

    private var symbol: (name: String, color: Color) {
        switch notice.kind {
        case .like, .likeOfShared: ("star.fill", .orange)
        case .repost, .repostOfShared: ("arrow.2.squarepath", .green)
        case .reply: ("arrowshape.turn.up.left.fill", .accentColor)
        case .mention: ("at", .accentColor)
        case .quote: ("quote.bubble.fill", .accentColor)
        case .follow, .followRequest: ("person.fill.badge.plus", .purple)
        case .pollEnded: ("chart.bar.fill", .accentColor)
        case .newPost, .edited: ("text.bubble.fill", .accentColor)
        case .other: ("bell.fill", .secondary)
        }
    }

    private func open() { detail.open(notice) }

    private func openPerson() {
        if let person = notice.person { detail.openProfile(person, through: [notice.accountID], startsOver: true) }
    }
}

private extension Detail {
    /// The post it is about, otherwise the person.
    func open(_ notice: Notice) {
        if let post = notice.post { open(post, through: notice.accountID, startsOver: true) } else if let person = notice.person {
            openProfile(person, through: [notice.accountID], startsOver: true)
        }
    }
}

extension Notice {
    /// A link, so a click on the name opens the profile and one beside it the conversation.
    private var name: AttributedString {
        var name = AttributedString(person?.name ?? "")
        name.link = URL(string: "feedhafen-person:")
        name.inlinePresentationIntent = .stronglyEmphasized
        return name
    }

    fileprivate var sentence: AttributedString {
        switch kind {
        case .like: AttributedString(localized: "\(name) favorited your post")
        case .repost: AttributedString(localized: "\(name) shared your post")
        case .likeOfShared: AttributedString(localized: "\(name) favorited a post you shared")
        case .repostOfShared: AttributedString(localized: "\(name) shared a post you shared")
        case .reply: AttributedString(localized: "\(name) replied to you")
        case .mention: AttributedString(localized: "\(name) mentioned you")
        case .quote: AttributedString(localized: "\(name) quoted you")
        case .follow: AttributedString(localized: "\(name) follows you")
        case .followRequest: AttributedString(localized: "\(name) would like to follow you")
        case .pollEnded: AttributedString(localized: "A poll has ended")
        case .newPost: AttributedString(localized: "\(name) posted something new")
        case .edited: AttributedString(localized: "\(name) edited a post")
        case .other: person == nil ? AttributedString(localized: "Message from the service") : AttributedString(localized: "Something new from \(name)")
        }
    }

    fileprivate var spoken: String { String(sentence.characters) }
}
