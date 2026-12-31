import SocialCore
import SwiftUI

/// Searches posts, people and hashtags (A25).
struct SearchView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    @Environment(KeyNavigator.self) private var keys: KeyNavigator?
    @Environment(Navigation.self) private var navigation
    @FocusState private var isTyping: Bool

    var body: some View {
        let model = detail.search
        Group {
            if model.searched == nil {
                ContentUnavailableView("Search", systemImage: "magnifyingglass", description: Text("Find posts, people and hashtags, or paste the link to a post."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            switch model.kind {
                            case .posts: if let posts = model.posts { MixedPostsList(model: posts, isInStream: true) }
                            case .people: people(model)
                            case .tags: tags(model)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .takesKeys(as: .list, .init { rows(model) } copies: { id in
                        model.kind == .posts ? model.posts?.items.first { $0.id == id }?.copies ?? [] : []
                    } says: { id in
                        switch model.kind {
                        case .posts: []
                        case .people: model.people.first { $0.person.id == id }.map { .person($0.person) } ?? []
                        case .tags: [.init(id, language: SpokenLanguage.detect(id, stated: nil))]
                        }
                    } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                        open(id, model)
                    })
                    .id("\(model.kind) \(model.searched ?? "")")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) { bar(model) }
        .newPostButton()
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { model.reload() }
                .keyboardShortcut("r")
                .disabled(model.searched == nil || model.isLoading)
        }
        // Passing through the sidebar with the keys must not end up in the field.
        .onAppear { if model.searched == nil, keys?.isMovingInSidebar != true { isTyping = true } }
        .onChange(of: navigation.wantsToType, initial: true) {
            guard navigation.wantsToType else { return }
            (navigation.wantsToType, isTyping) = (false, true)
        }
        .onChange(of: keys?.column) { if model.searched == nil, keys?.column == .list { isTyping = true } }
        .onChange(of: model.linked?.id) { if let item = model.linked { detail.open(item) } }
    }

    private func rows(_ model: SearchModel) -> [String] {
        switch model.kind {
        case .posts: model.posts?.items.map(\.id) ?? []
        case .people: model.people.map(\.person.id)
        case .tags: model.tags
        }
    }

    private func open(_ id: String, _ model: SearchModel) {
        switch model.kind {
        case .posts: if let item = model.posts?.items.first(where: { $0.id == id }) { detail.open(item) }
        case .people: if let found = model.people.first(where: { $0.person.id == id }) { detail.openProfile(found.person, through: found.accountIDs, startsOver: true) }
        case .tags: detail.openFoundTag(id)
        }
    }

    private func bar(_ model: SearchModel) -> some View {
        @Bindable var model = model
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search", text: $model.text, prompt: Text("Words, @name, #hashtag or link"))
                    .textFieldStyle(.plain).focused($isTyping).autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never).submitLabel(.search)
                    .onKeyPress(keys: [.tab, .escape]) { _ in
                        isTyping = false
                        keys?.leaveField()
                        return .handled
                    }
                    #endif
                    .onSubmit {
                        model.start()
                        isTyping = false // so the keys reach the results
                    }
                if !model.text.isEmpty {
                    Button("Clear Search", systemImage: "xmark.circle.fill") {
                        model.clear()
                        isTyping = true
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 9))
            HStack(spacing: 8) {
                Picker("Results", selection: $model.kind) {
                    Text("Posts").tag(SearchModel.Kind.posts)
                    Text("People").tag(SearchModel.Kind.people)
                    Text("Hashtags").tag(SearchModel.Kind.tags)
                }
                .pickerStyle(.segmented).labelsHidden()
                if accounts.accounts.count > 1 {
                    Picker("Account", selection: Binding { model.accountID } set: { model.choose($0) }) {
                        Text("All Accounts").tag(Account.ID?.none)
                        ForEach(accounts.accounts) { Text(verbatim: $0.shortLabel(among: accounts.accounts)).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.menu).labelsHidden().fixedSize()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.background)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private func people(_ model: SearchModel) -> some View {
        ForEach(model.people) { found in
            PersonButton(person: found.person, accountIDs: found.accountIDs, startsOver: true)
            Divider()
        }
        footer(model, isEmpty: model.people.isEmpty, Text("Nobody found."))
    }

    @ViewBuilder private func tags(_ model: SearchModel) -> some View {
        ForEach(model.tags, id: \.self) { tag in
            Button { detail.openFoundTag(tag) } label: {
                Label { Text(verbatim: tag).lineLimit(1) } icon: { Image(systemName: "number").foregroundStyle(.secondary) }
                    .padding(.horizontal, 14).padding(.vertical, 10).keyMark(tag, in: .list)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            Divider()
        }
        footer(model, isEmpty: model.tags.isEmpty, Text("No hashtags found."))
    }

    private func footer(_ model: SearchModel, isEmpty: Bool, _ nothing: Text) -> some View {
        let failures = accounts.accounts.compactMap { account in model.problems[account.id].map { SearchFooter.Failure(name: Text(verbatim: account.shortLabel(among: accounts.accounts)), error: $0) } }
        return SearchFooter(isLoading: model.isLoadingOthers, nothing: isEmpty ? nothing : nil, failures: failures) { model.reload() }
    }
}

/// Posts several accounts found, with what went wrong below.
struct MixedPostsList: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Detail.self) private var detail
    let model: MixedPosts
    /// In the middle column, where a click starts the right one over.
    let isInStream: Bool

    var body: some View {
        ForEach(model.items) { item in
            PostView(post: item.entry.post, copies: item.copies, isInStream: isInStream)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(isInStream && detail.rootPostID == item.id ? Color.accentColor.opacity(0.12) : .clear)
                .keyMark(item.id, in: isInStream ? .list : .page, post: item.entry.post.id)
                .onRowTap { detail.open(item, startsOver: isInStream) }
                .accessibilityAction(named: Text("Show Conversation")) { detail.open(item, startsOver: isInStream) }
            Divider()
        }
        if model.hasMore, !model.isLoading {
            Button("Load More") { model.loadMore() }
                .onScrollVisibilityChange { if $0 { model.loadMore() } }.id(model.items.count)
                .scaledControls().frame(maxWidth: .infinity).padding(20)
        }
        SearchFooter(isLoading: model.isLoading, nothing: model.items.isEmpty ? Text("No Posts") : nil, failures: failures, silent: silent) { model.retry() }
    }

    private var failures: [SearchFooter.Failure] {
        model.sources.compactMap { source in
            guard let error = model.failures[source], let account = accounts.accounts.first(where: { $0.id == source.accountID }) else { return nil }
            var name = Text(verbatim: account.shortLabel(among: accounts.accounts))
            if case .foreignServer = source.question {
                name = source.question.title
            } else if model.question == nil {
                // A folder asks the same account several times.
                name = Text("\(name) (\(source.question.title))")
            }
            return SearchFooter.Failure(name: name, error: error)
        }
    }

    /// Accounts whose server may not search posts at all.
    private var silent: [Account] {
        guard case .text = model.question else { return [] }
        return accounts.accounts.filter { $0.service.network == .activityPub && model.emptyHanded.contains($0.id) }
    }
}

private struct SearchFooter: View {
    struct Failure {
        let name: Text, error: AccountError
    }

    @Environment(AccountStore.self) private var accounts
    let isLoading: Bool
    /// What to say if there is no result.
    let nothing: Text?
    let failures: [Failure]
    var silent: [Account] = []
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                nothing
                if !silent.isEmpty {
                    Text("Nothing from \(silent.map { $0.shortLabel(among: accounts.accounts) }.formatted(.list(type: .and))). Not every server searches posts.")
                }
                ForEach(failures.indices, id: \.self) { index in
                    Label { Text("\(failures[index].name): \(errorText(failures[index].error))") } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                if !failures.isEmpty { Button("Try Again", action: retry).scaledControls() }
            }
        }
        .foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(20)
    }
}

/// Hashtag from the search, through several accounts.
struct FoundTagView: View {
    @Environment(Detail.self) private var detail
    let model: MixedPosts

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    model.title.scaledFont(.title2, .bold).textSelection(.enabled).accessibilityAddTraits(.isHeader).padding(14)
                    Divider()
                    MixedPostsList(model: model, isInStream: false)
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .page, .init { model.items.map(\.id) } copies: { id in model.items.first { $0.id == id }?.copies ?? [] } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                if let item = model.items.first(where: { $0.id == id }) { detail.open(item, startsOver: false) }
            })
        }
    }
}

extension MixedPosts {
    nonisolated var title: Text { question?.title ?? Text("Folder") }
}

extension MixedPosts.Question {
    var title: Text {
        switch self {
        case .tag(let name): Text(verbatim: "#\(name)")
        case .text(let text): Text(verbatim: text)
        case .link(let url): Text(verbatim: url.absoluteString)
        case .server: Text("Server")
        case .foreignServer(let host): Text(verbatim: host)
        }
    }
}
