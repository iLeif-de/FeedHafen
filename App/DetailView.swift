import SocialCore
import SwiftUI

/// Right column: conversation, profile or list of people, with a way back.
struct DetailView: View {
    @Environment(Detail.self) private var detail

    var body: some View {
        Group {
            if let page = detail.page {
                // A new identity per page, so scrolling and opened warnings start fresh.
                DetailPageView(page: page).id(page.id)
            } else {
                ContentUnavailableView("No Post Selected", systemImage: "bubble.left.and.bubble.right")
            }
        }
        .toolbar {
            // Always there: without buttons of its own, this column would get those of the middle one.
            ToolbarItemGroup {
                Button("Back", systemImage: "chevron.backward") { detail.goBack() }
                    .keyboardShortcut("[").disabled(!detail.canGoBack)
                Button("Reload", systemImage: "arrow.triangle.2.circlepath") { detail.reload() }.disabled(detail.page == nil || detail.isLoading)
            }
        }
    }
}

struct DetailPageView: View {
    let page: Detail.Page
    var body: some View {
        switch page {
        case .conversation(let model): ConversationView(model: model)
        case .profile(let model): ProfileView(model: model)
        case .people(let model): PeopleView(model: model)
        case .tag(let model): TagView(model: model)
        case .foundTag(let model): FoundTagView(model: model)
        }
    }
}

/// Loading sign, error with a second try, or a way to more.
struct ListFooter: View {
    let isLoading: Bool
    let problem: AccountError?
    let hasMore: Bool
    let count: Int
    let loadMore: () -> Void
    let reload: () -> Void

    var body: some View {
        Group {
            if isLoading {
                ProgressView().controlSize(.small)
            } else if let problem {
                VStack(spacing: 8) {
                    errorText(problem).foregroundStyle(.secondary)
                    Button("Try Again") { count > 0 && hasMore ? loadMore() : reload() }
                }
            } else if hasMore {
                Button("Load More", action: loadMore).onScrollVisibilityChange { if $0 { loadMore() } }.id(count)
            }
        }
        .scaledControls()
        .frame(maxWidth: .infinity).padding(20)
    }
}

// MARK: Profile (A10, A11)

struct ProfileView: View {
    @Environment(Detail.self) private var detail
    @Environment(AccountStore.self) private var accounts
    @Environment(Reactions.self) private var reactions
    let model: ProfileModel
    @Environment(Prompts.self) private var prompts
    @State private var isConfirming = false
    @State private var renewing: Account?

    private var account: Account? { accounts.accounts.first { $0.id == model.accountID } }
    /// The upper part is a row of its own for the keys (A28).
    private static let head = "profile"
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header.padding(14).keyMark(Self.head, in: .page).id(Self.head)
                    Divider()
                    ForEach(model.entries) { entry in
                        EntryRow(entry: entry, accountID: model.accountID, isInStream: false)
                        Divider()
                    }
                    ListFooter(isLoading: model.isLoading, problem: model.problem, hasMore: model.hasMore, count: model.entries.count) { model.loadMore() } reload: { detail.reload() }
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .page, .init(ids: { [Self.head] + model.entries.map(\.id) }, start: Self.head, copies: { id in model.entries.first { $0.id == id }.map { [.init(accountID: model.accountID, post: $0.post)] } ?? [] }, says: { id in
                id == Self.head ? .person(model.author) + (model.profile?.about.spoken(.app, stated: nil) ?? []) : []
            }, show: { proxy.scrollTo($0, anchor: .rowTop) }) { id in
                if let entry = model.entries.first(where: { $0.id == id }) { detail.open(entry.post, through: model.accountID, sharer: entry.repostedBy) }
            })
            .sheet(item: $renewing) { LoginView(renewing: $0) }
        }
    }

    private var person: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(url: model.author.avatarURL, size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: model.author.name).scaledFont(.title2, .bold).textSelection(.enabled)
                Text(verbatim: "@\(model.author.handle)").foregroundStyle(.secondary).textSelection(.enabled)
                if model.profile?.relation?.followsMe == true {
                    Text("Follows you").scaledFont(.small).padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: .capsule)
                }
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if let relation = model.profile?.relation {
            HStack(spacing: 8) {
                // Asks first, as every key without Command.
                followButton(relation).keyPart(.action(0), says: {
                    account?.lacksRights == true ? .label("Sign In Again…") : relation.isFollowing ? .label("Unfollow") : relation.isRequested ? .label("Requested") : .label("Follow")
                }) {
                    if let account, account.lacksRights { renewing = account } else if !isBlocked { prompts.following = model }
                }
                if relation.bell == .on || relation.bell == .off {
                    let isOn = relation.bell == .on
                    Button(isOn ? "Stop Notifying Me" : "Notify Me", systemImage: isOn ? "bell.fill" : "bell") { Task { await reactions.setNotify(!isOn, on: model) } }
                        .labelStyle(.iconOnly).buttonShapes().help(isOn ? Text("Stop Notifying Me") : Text("Notify Me")).disabled(isBlocked)
                }
                Menu("More", systemImage: "ellipsis") {
                    Button(relation.isMuted ? "Unmute…" : "Mute…", systemImage: relation.isMuted ? "speaker.wave.2" : "speaker.slash") { ask(.mute) }
                    Button(relation.isBlocked ? "Unblock…" : "Block…", systemImage: "hand.raised", role: relation.isBlocked ? nil : .destructive) { ask(.block) }
                }
                .labelStyle(.iconOnly).menuStyle(.button).buttonShapes().menuIndicator(.hidden).fixedSize().disabled(isBlocked)
            }
            .scaledControls()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Next to each other only if no name has to wrap.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    person
                    Spacer(minLength: 8)
                    buttons
                }
                VStack(alignment: .leading, spacing: 10) {
                    person
                    buttons
                }
            }
            if let relation = model.profile?.relation, relation.isMuted || relation.isBlocked {
                HStack(spacing: 12) {
                    if relation.isMuted { Label("Muted", systemImage: "speaker.slash.fill") }
                    if relation.isBlocked { Label("Blocked", systemImage: "hand.raised.fill") }
                }
                .labelStyle(.titleAndIcon).scaledFont(.callout, .medium).foregroundStyle(.orange)
            }
            if let profile = model.profile {
                if !profile.about.characters.isEmpty {
                    LinkedText(text: profile.about).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .opensHashtags(of: profile.about, through: [model.accountID], startsOver: false)
                }
                HStack(spacing: 18) {
                    number(profile.posts, Text("Posts"))
                    Button { detail.openPeople(.following(profile), through: [model.accountID]) } label: { number(profile.following, Text("Following")) }
                        .keyPart(.media(0), says: { .label("Following") + [.init(profile.following.formatted())] }) { detail.openPeople(.following(profile), through: [model.accountID]) }
                    Button { detail.openPeople(.followers(profile), through: [model.accountID]) } label: { number(profile.followers, Text("Followers")) }
                        .keyPart(.media(1), says: { .label("Followers") + [.init(profile.followers.formatted())] }) { detail.openPeople(.followers(profile), through: [model.accountID]) }
                    Spacer(minLength: 0)
                    if let url = model.author.webURL { Link("Open on the Web", destination: url).keyPart(.original, says: { .label("Open on the Web") }) { openURL(url) } }
                }
                .buttonStyle(.plain)
            }
            if let account {
                Text("Acting as \("\(account.service.name) (\(account.handle))")").scaledFont(.small).foregroundStyle(.secondary)
                if account.lacksRights, model.profile?.isOwn == false {
                    Text("This account was added before FeedHafen could follow people. Sign in once more to allow it.").scaledFont(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func number(_ value: Int, _ name: Text) -> some View {
        HStack(spacing: 4) {
            Text(value, format: .number.notation(.compactName)).fontWeight(.semibold)
            name.foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func followButton(_ relation: Relation) -> some View {
        if let account, account.lacksRights {
            Button("Sign In Again…") { renewing = account }.buttonShapes()
        } else if relation.isFollowing || relation.isRequested {
            Button { isConfirming = true } label: { relation.isFollowing ? Text("Unfollow") : Text("Requested") }
                .disabled(isBlocked)
                .confirmationDialog("Unfollow \(model.author.name)?", isPresented: $isConfirming, titleVisibility: .visible) {
                    Button(role: .destructive) { change(false) } label: { relation.isFollowing ? Text("Unfollow") : Text("Withdraw Request") }
                }
        } else {
            Button("Follow") { change(true) }.buttonStyle(.borderedProminent).disabled(isBlocked)
        }
    }

    private var isBlocked: Bool { !reactions.isOnline || model.isChangingFollow || account?.needsLogin != false }
    private func change(_ isOn: Bool) { Task { await reactions.setFollow(isOn, on: model) } }
    private func ask(_ kind: Restriction) { if account?.canRestrict == false { reactions.failure = .newRightsNeeded } else { prompts.restricting = (kind, model) } }
}

// MARK: Hashtags (A23)

struct TagView: View {
    @Environment(Detail.self) private var detail
    @Environment(AccountStore.self) private var accounts
    let model: BrowseModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        model.timeline.title.scaledFont(.title2, .bold).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                        if let account = accounts.accounts.first(where: { $0.id == model.accountID }) { OriginLabel(accounts: [account]).foregroundStyle(.secondary) }
                    }
                    .padding(14)
                    Divider()
                    ForEach(model.entries) { entry in
                        EntryRow(entry: entry, accountID: model.accountID, isInStream: false)
                        Divider()
                    }
                    if model.entries.isEmpty, !model.isLoading, model.problem == nil {
                        Text("No Posts").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                    } else {
                        ListFooter(isLoading: model.isLoading, problem: model.problem, hasMore: model.hasMore, count: model.entries.count) { model.loadMore() } reload: { model.reload() }
                    }
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .page, .init { model.entries.map(\.id) } copies: { id in model.entries.first { $0.id == id }.map { [.init(accountID: model.accountID, post: $0.post)] } ?? [] } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                if let entry = model.entries.first(where: { $0.id == id }) { detail.open(entry.post, through: model.accountID, sharer: entry.repostedBy) }
            })
        }
    }
}

// MARK: People (A9, A10)

struct PeopleView: View {
    @Environment(Detail.self) private var detail
    let model: PeopleModel

    private var title: Text {
        switch model.kind {
        case .likes: Text("Favorited by")
        case .reposts: Text("Shared by")
        case .followers: Text("Followers")
        case .following: Text("Following")
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    title.scaledFont(.title3, .bold).padding(14).accessibilityAddTraits(.isHeader)
                    Divider()
                    ForEach(model.people) { person in
                        PersonButton(person: person, accountIDs: [model.accountID], startsOver: false)
                        Divider()
                    }
                    if model.people.isEmpty, !model.hasMore, !model.isLoading, model.problem == nil, !model.isIncomplete {
                        Text("Nobody yet").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                    } else if model.isIncomplete {
                        Text("The service does not name everyone.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                    } else {
                        ListFooter(isLoading: model.isLoading, problem: model.problem, hasMore: model.hasMore, count: model.people.count) { model.loadMore() } reload: { detail.reload() }
                    }
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .page, .init { model.people.map(\.id) } says: { id in
                model.people.first { $0.id == id }.map { .person($0) } ?? []
            } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                if let person = model.people.first(where: { $0.id == id }) { detail.openProfile(person, through: [model.accountID], startsOver: false) }
            })
        }
    }
}

/// A person in a list; opens the profile.
struct PersonButton: View {
    @Environment(Detail.self) private var detail
    let person: Author
    let accountIDs: [Account.ID]
    /// True in the middle column.
    let startsOver: Bool

    var body: some View {
        Button { detail.openProfile(person, through: accountIDs, startsOver: startsOver) } label: {
            HStack(spacing: 10) {
                AvatarView(url: person.avatarURL, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: person.name).fontWeight(.semibold).lineLimit(1)
                    Text(verbatim: "@\(person.handle)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyMark(person.id, in: startsOver ? .list : .page)
        .contextMenu { PersonCommands(person: person, accountIDs: accountIDs, isInStream: startsOver) }
    }
}
