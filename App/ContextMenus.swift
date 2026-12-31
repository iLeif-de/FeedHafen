import SocialCore
import SwiftUI
import Translation

/// Questions that commands ask before they act; shown once for the whole window.
@MainActor @Observable final class Prompts {
    var deleting: [StreamItem.Copy]?
    /// A person whose relation to the account is known.
    var following: ProfileModel?
    /// New posts of somebody whose relation is known (A29).
    var notifying: ProfileModel?
    /// Muting or blocking somebody whose relation is known (A27).
    var restricting: (kind: Restriction, model: ProfileModel)?
    /// Text to translate, asked for in the menu bar. A post shows its own translation beside itself.
    var translating: String?
}

extension View {
    func showsPrompts() -> some View { modifier(PromptDialogs()) }
}

private struct PromptDialogs: ViewModifier {
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    @Environment(AccountStore.self) private var accounts

    func body(content: Content) -> some View {
        content
            .background { Color.clear.translates(prompts.translating, isPresented: Binding { prompts.translating != nil } set: { if !$0 { prompts.translating = nil } }) }
            .confirmationDialog("Delete this post?", isPresented: Binding { prompts.deleting != nil } set: { if !$0 { prompts.deleting = nil } }, presenting: prompts.deleting) { copies in
                Button("Delete", role: .destructive) { Task { await reactions.delete(copies) } }
            } message: { _ in Text("It is deleted at the service. This cannot be undone.") }
            .background {
                // A second dialog on the same view would replace the first.
                Color.clear.confirmationDialog(followTitle, isPresented: Binding { prompts.following != nil } set: { if !$0 { prompts.following = nil } }, titleVisibility: .visible, presenting: prompts.following) { model in
                    if let relation = model.profile?.relation {
                        if relation.isFollowing || relation.isRequested {
                            Button(role: .destructive) { change(false, model) } label: { relation.isFollowing ? Text("Unfollow") : Text("Withdraw Request") }
                        } else {
                            Button("Follow") { change(true, model) }
                        }
                    }
                } message: { model in
                    if let account = accounts.accounts.first(where: { $0.id == model.accountID }) {
                        Text("Acting as \("\(account.service.name) (\(account.handle))")")
                    }
                }
            }
            .background {
                Color.clear.confirmationDialog(Text("New posts by \(prompts.notifying?.author.name ?? "")"), isPresented: Binding { prompts.notifying != nil } set: { if !$0 { prompts.notifying = nil } }, titleVisibility: .visible, presenting: prompts.notifying) { model in
                    switch model.profile?.relation?.bell {
                    case .off: Button("Notify Me") { Task { await reactions.setNotify(true, on: model) } }
                    case .on: Button("Stop Notifying Me") { Task { await reactions.setNotify(false, on: model) } }
                    default: Button("OK") {}
                    }
                } message: { model in
                    if let account = accounts.accounts.first(where: { $0.id == model.accountID }) {
                        let name = "\(account.service.name) (\(account.handle))"
                        switch model.profile?.relation?.bell {
                        case .off, .on: Text("New posts appear in the notifications of \(name).")
                        case .notFollowing: Text("\(name) has to follow this person first.")
                        case .notAllowed: Text("This person does not allow it.")
                        case .unsupported: Text("\(account.service.name) does not offer this.")
                        case nil: Text("This is your own account.")
                        }
                    }
                }
            }
            .background {
                Color.clear.confirmationDialog(restrictTitle, isPresented: Binding { prompts.restricting != nil } set: { if !$0 { prompts.restricting = nil } }, titleVisibility: .visible, presenting: prompts.restricting) { kind, model in
                    if let relation = model.profile?.relation {
                        let isOn = relation.has(kind)
                        Button(role: isOn ? nil : .destructive) { Task { await reactions.set(kind, !isOn, on: model) } } label: {
                            switch (kind, isOn) {
                            case (.mute, false): Text("Mute")
                            case (.mute, true): Text("Unmute")
                            case (.block, false): Text("Block")
                            case (.block, true): Text("Unblock")
                            }
                        }
                    }
                } message: { kind, model in
                    if let account = accounts.accounts.first(where: { $0.id == model.accountID }), let relation = model.profile?.relation {
                        let name = "\(account.service.name) (\(account.handle))"
                        switch (kind, relation.has(kind), account.service.network) {
                        case (_, true, _): Text("Acting as \(name)")
                        case (.mute, false, _): Text("\(name) no longer sees posts of this person, in other apps as well. The person is not told.")
                        case (.block, false, .activityPub): Text("\(name) and this person no longer see each other’s posts, in other apps as well. Following ends on both sides.")
                        case (.block, false, .atProto): Text("\(name) and this person no longer see each other’s posts, in other apps as well. Anyone can look up who blocks whom there.")
                        }
                    }
                }
            }
    }

    private var restrictTitle: Text {
        guard let (kind, model) = prompts.restricting, let relation = model.profile?.relation else { return Text("This is your own account.") }
        let name = model.author.name
        return switch (kind, relation.has(kind)) {
        case (.mute, false): Text("Mute \(name)?")
        case (.mute, true): Text("Unmute \(name)?")
        case (.block, false): Text("Block \(name)?")
        case (.block, true): Text("Unblock \(name)?")
        }
    }

    private var followTitle: Text {
        let name = prompts.following?.author.name ?? ""
        guard let relation = prompts.following?.profile?.relation else { return Text("This is your own account.") }
        return relation.isFollowing ? Text("Unfollow \(name)?") : relation.isRequested ? Text("Withdraw the request to \(name)?") : Text("Follow \(name)?")
    }

    private func change(_ isOn: Bool, _ model: ProfileModel) { Task { await reactions.setFollow(isOn, on: model) } }
}

/// Shares or copies an address, or opens it.
private struct AddressCommands: View {
    let url: URL?
    let copyTitle: LocalizedStringKey

    var body: some View {
        if let url {
            ShareWithApp(url: url)
            Button(copyTitle, systemImage: "link") { copyToClipboard(url.absoluteString) }.menuKey(.copyLink)
            Button("Open in Browser", systemImage: "safari") { openInBrowser(url) }.menuKey(.browser)
        }
    }
}

/// Opens the system's translation (A26).
private struct TranslateCommand: View {
    let translate: () -> Void
    var body: some View { Button("Translate…", systemImage: "translate", action: translate).menuKey(.translate) }
}

extension View {
    /// The system chooses the translator, on iPhone and iPad the default app from the settings (D-037).
    func translates(_ text: String?, isPresented: Binding<Bool>) -> some View {
        #if os(macOS)
        translationPresentation(isPresented: isPresented, text: text ?? "")
        #else
        // Below a post at the lower edge, the iPad would cut the popover off.
        translationPresentation(isPresented: isPresented, text: text ?? "", attachmentAnchor: .point(.center))
        #endif
    }
}

struct PostCommands: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Composer.self) private var composer
    @Environment(Detail.self) private var detail
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    let post: Post
    let copies: [StreamItem.Copy]
    let isInStream: Bool
    /// The menu bar may still hold an earlier post when another window is in front.
    var isCurrent: @MainActor () -> Bool = { true }
    let translate: () -> Void

    var body: some View {
        button(.reply, "Reply", "arrowshape.turn.up.left")
        reaction(.repost)
        reaction(.like)
        ShareOptions(copies: copies)
        Divider()
        button(.profile, "Show Profile", "person.crop.circle")
        if post.translatable != nil { TranslateCommand(translate: translate) }
        ReadAloudCommand { if isCurrent() { $0.toggle([], post) } }
        if !post.text.characters.isEmpty { Button("Copy Text", systemImage: "doc.on.doc") { copyToClipboard(post.fullText) } }
        AddressCommands(url: post.webURL, copyTitle: "Copy Link")
        if accounts.owner(of: post) == nil {
            Divider()
            NotifyCommand(person: post.author, accountIDs: copies.map(\.accountID))
            RestrictCommands(person: post.author, accountIDs: copies.map(\.accountID))
        } else {
            Divider()
            Button("Delete…", systemImage: "trash", role: .destructive) { prompts.deleting = copies }.disabled(!reactions.canDelete(copies))
        }
    }

    private var actions: PostActions { PostActions(accounts: accounts, composer: composer, detail: detail, prompts: prompts, reactions: reactions) }

    private func button(_ key: MenuKey, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        Button(title, systemImage: symbol) { if isCurrent() { actions.perform(key, copies, isInStream: isInStream) } }.menuKey(key).disabled(!actions.can(key, copies))
    }

    @ViewBuilder private func reaction(_ reaction: Reaction) -> some View {
        let isOn = reactions.standard(reaction, copies)?.post.has(reaction) == true
        switch reaction {
        case .like: button(.favorite, isOn ? "Remove from favorites" : "Favorite", isOn ? "star.slash" : "star")
        case .repost: button(.share, isOn ? "Stop sharing" : "Share", "arrow.2.squarepath")
        }
    }
}

/// Asks before it follows or unfollows, since the relation is not known yet.
private struct FollowCommand: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    let person: Author
    let accountIDs: [Account.ID]

    var body: some View {
        Button("Follow or Unfollow…", systemImage: "person.badge.plus") {
            Task { if let model = await reactions.person(person, through: accountIDs) { prompts.following = model } }
        }
        .disabled(!reactions.isOnline || !accounts.accounts.contains { accountIDs.contains($0.id) && !$0.needsLogin && !$0.lacksRights })
    }
}

/// The bell for new posts (A29).
private struct NotifyCommand: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    let person: Author
    let accountIDs: [Account.ID]

    var body: some View {
        Button("Notify Me…", systemImage: "bell") {
            Task { if let model = await reactions.person(person, through: accountIDs) { prompts.notifying = model } }
        }
        .disabled(!reactions.isOnline || !accounts.accounts.contains { accountIDs.contains($0.id) && !$0.needsLogin && !$0.lacksRights })
    }
}

/// The service is asked first, so the question can offer to take it back (A27).
private struct RestrictCommands: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    let person: Author
    let accountIDs: [Account.ID]

    var body: some View {
        Group {
            Button("Mute…", systemImage: "speaker.slash") { ask(.mute) }
            Button("Block…", systemImage: "hand.raised", role: .destructive) { ask(.block) }
        }
        .disabled(!reactions.isOnline || !accounts.accounts.contains { accountIDs.contains($0.id) && !$0.needsLogin })
    }

    private func ask(_ kind: Restriction) {
        Task {
            guard let model = await reactions.person(person, through: accountIDs) else { return }
            if accounts.accounts.first(where: { $0.id == model.accountID })?.canRestrict == false { reactions.failure = .newRightsNeeded } else { prompts.restricting = (kind, model) }
        }
    }
}

/// For a post inside another one (A3).
struct QuoteCommands: View {
    @Environment(Detail.self) private var detail
    let post: QuotedPost
    /// The post around it.
    let copies: [StreamItem.Copy]
    let isInStream: Bool
    let translate: () -> Void

    var body: some View {
        Button("Show Quoted Post", systemImage: "bubble.left.and.bubble.right") { detail.openQuoted(in: copies, startsOver: isInStream) }
        Divider()
        Button("Show Profile", systemImage: "person.crop.circle") { detail.openProfile(post.author, through: copies.map(\.accountID), startsOver: isInStream) }
        FollowCommand(person: post.author, accountIDs: copies.map(\.accountID))
        Divider()
        if post.translatable != nil { TranslateCommand(translate: translate) }
        ReadAloudCommand { $0.toggle($0.words(of: .post(post))) }
        if !post.text.characters.isEmpty { Button("Copy Text", systemImage: "doc.on.doc") { copyToClipboard(String(post.text.characters)) } }
        AddressCommands(url: post.webURL, copyTitle: "Copy Link")
    }
}

struct PersonCommands: View {
    @Environment(Composer.self) private var composer
    @Environment(Detail.self) private var detail
    let person: Author
    /// The accounts through which the person was seen.
    let accountIDs: [Account.ID]
    let isInStream: Bool

    var body: some View {
        Button("Show Profile", systemImage: "person.crop.circle") { detail.openProfile(person, through: accountIDs, startsOver: isInStream) }
        FollowCommand(person: person, accountIDs: accountIDs)
        NotifyCommand(person: person, accountIDs: accountIDs)
        Button("Mention…", systemImage: "at") { composer.startNew(text: "@\(person.handle) ", as: accountIDs.first) }
        Divider()
        Button("Copy Handle", systemImage: "doc.on.doc") { copyToClipboard("@\(person.handle)") }
        AddressCommands(url: person.webURL, copyTitle: "Copy Profile Link")
        Divider()
        RestrictCommands(person: person, accountIDs: accountIDs)
    }
}

struct PictureCommands: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Reactions.self) private var reactions
    let item: Media
    let original: URL?

    var body: some View {
        if item.kind == .image {
            Button("Copy Image", systemImage: "photo.on.rectangle") {
                load { if !copyPicture($0) { throw AccountError.pictureUnavailable } }
            }
            Button("Save Image…", systemImage: "square.and.arrow.down") {
                let name = item.url?.deletingPathExtension().lastPathComponent ?? ""
                load { try await savePicture($0, name: name.isEmpty || name == "/" ? String(localized: "Image") : name) }
            }
        }
        if let text = item.altText { Button("Copy Description", systemImage: "text.below.photo") { copyToClipboard(text) } }
        if let url = item.kind == .image ? item.url ?? original : original ?? item.url {
            Button("Open in Browser", systemImage: "safari") { openInBrowser(url) }
        }
    }

    private func load(_ use: @escaping @MainActor (Data) async throws -> Void) {
        Task {
            do { try await use(try await accounts.picture(item)) } catch { reactions.failure = error as? AccountError ?? .storage }
        }
    }
}

struct CardCommands: View {
    @Environment(Composer.self) private var composer
    let card: LinkCard

    var body: some View {
        Button("Open in Browser", systemImage: "safari") { openInBrowser(card.url) }
        ShareWithApp(url: card.url)
        Button("Copy Link", systemImage: "link") { copyToClipboard(card.url.absoluteString) }
        Button("Post This Link…", systemImage: "square.and.pencil") { composer.startNew(text: card.url.absoluteString) }
    }
}

struct AccountCommands: View {
    @Environment(Composer.self) private var composer
    @Environment(Detail.self) private var detail
    @Environment(HomeStream.self) private var stream
    let account: Account
    @Binding var request: AccountRequest?

    var body: some View {
        Button("New Post With This Account", systemImage: "square.and.pencil") { composer.startNew(as: account.id) }.disabled(account.needsLogin)
        Button("Refresh", systemImage: "arrow.clockwise") { Task { await stream.refresh(.account(account.id)) } }
            .disabled(account.needsLogin || stream.isRefreshing(.account(account.id)))
        Divider()
        Button("My Profile", systemImage: "person.crop.circle") { detail.openOwnProfile(account) }
        AddressCommands(url: account.webURL, copyTitle: "Copy Profile Link")
        Divider()
        Button("Sign In Again…") { request = .renew(account) }
        Button("Remove Account…", role: .destructive) { request = .remove(account) }
    }
}
