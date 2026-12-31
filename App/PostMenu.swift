import SocialCore
import SwiftUI

/// Commands of the "Post" menu that have a key, always with Command and Shift (A28, D-048).
enum MenuKey: CaseIterable {
    case reply, share, favorite, quote, profile, translate, copyLink, browser

    var key: KeyEquivalent {
        switch self {
        case .reply: "r"
        case .share: "t"
        case .favorite: "f"
        case .quote: "k"
        case .profile: "p"
        case .translate: "u"
        case .copyLink: "c"
        case .browser: "b"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .reply: "Reply"
        case .share: "Share"
        case .favorite: "Favorite"
        case .quote: "Quote…"
        case .profile: "Show Profile"
        case .translate: "Translate…"
        case .copyLink: "Copy Link"
        case .browser: "Open in Browser"
        }
    }
}

/// What the commands of a post do and when they are possible, for its menus and for the keys.
@MainActor struct PostActions {
    let accounts: AccountStore, composer: Composer, detail: Detail, prompts: Prompts, reactions: Reactions

    func can(_ key: MenuKey, _ copies: [StreamItem.Copy]) -> Bool {
        guard let post = copies.first?.post else { return false }
        return switch key {
        case .reply: composer.canReply(copies)
        case .share: canReact(.repost, copies)
        case .favorite: canReact(.like, copies)
        case .quote: composer.canQuote(copies)
        case .profile: true
        case .translate: post.translatable != nil
        case .copyLink, .browser: post.webURL != nil
        }
    }

    func perform(_ key: MenuKey, _ copies: [StreamItem.Copy], isInStream: Bool) {
        guard let post = copies.first?.post, can(key, copies) else { return }
        switch key {
        case .reply: composer.reply(to: copies)
        case .share: react(.repost, copies)
        case .favorite: react(.like, copies)
        case .quote: composer.quote(copies)
        case .profile: detail.openProfile(post.author, through: copies.map(\.accountID), startsOver: isInStream)
        case .translate: prompts.translating = post.translatable
        case .copyLink: if let url = post.webURL { copyToClipboard(url.absoluteString) }
        case .browser: if let url = post.webURL { openInBrowser(url) }
        }
    }

    private func canReact(_ reaction: Reaction, _ copies: [StreamItem.Copy]) -> Bool {
        reactions.standard(reaction, copies).map { reactions.canReact(reaction, to: $0) } ?? false
    }

    private func react(_ reaction: Reaction, _ copies: [StreamItem.Copy]) {
        if let copy = reactions.standard(reaction, copies) { Task { await reactions.toggle(reaction, on: copy) } }
    }
}

/// Takes the keys of the menu for the window. The menu itself would not do: the system only fills it when it opens,
/// so until then its keys are dead or belong to an earlier post.
struct PostKeys: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(Composer.self) private var composer
    @Environment(Detail.self) private var detail
    @Environment(Prompts.self) private var prompts
    @Environment(Reactions.self) private var reactions
    let keys: KeyNavigator

    var body: some View {
        // Never disabled, or the key would go on to the menu.
        ForEach(MenuKey.allCases, id: \.self) { key in
            Button("") {
                guard composer.current == nil, let target = keys.target else { return }
                keys.keepingPlace { PostActions(accounts: accounts, composer: composer, detail: detail, prompts: prompts, reactions: reactions).perform(key, target.copies, isInStream: target.isInList) }
            }
            .keyboardShortcut(key.key, modifiers: [.command, .shift])
        }
    }
}

extension EnvironmentValues {
    /// Context menus offer the same commands without keys.
    @Entry fileprivate var isMenuBar = false
}

extension FocusedValues {
    /// Only while the window with the columns is in front.
    @Entry var keys: KeyNavigator?
}

extension View {
    func menuKey(_ key: MenuKey) -> some View { modifier(MenuKeyModifier(key: key)) }
}

private struct MenuKeyModifier: ViewModifier {
    @Environment(\.isMenuBar) private var isMenuBar
    let key: MenuKey
    func body(content: Content) -> some View {
        content.keyboardShortcut(isMenuBar ? KeyboardShortcut(key.key, modifiers: [.command, .shift]) : nil)
    }
}

struct PostMenuCommands: Commands {
    @FocusedValue(\.keys) private var keys
    let accounts: AccountStore, composer: Composer, detail: Detail, prompts: Prompts, reactions: Reactions, speaker: Speaker

    var body: some Commands {
        CommandMenu("Post") {
            PostMenu(keys: keys).environment(accounts).environment(composer).environment(detail).environment(prompts).environment(reactions).environment(speaker)
        }
    }
}

/// What can be done with the marked or opened post.
private struct PostMenu: View {
    let keys: KeyNavigator?
    @Environment(Composer.self) private var composer
    @Environment(Prompts.self) private var prompts

    var body: some View {
        if let target = keys?.target, let post = target.copies.first?.post, composer.current == nil {
            PostCommands(post: post, copies: target.copies, isInStream: target.isInList, isCurrent: { isCurrent(post) }) { prompts.translating = post.translatable }
                .environment(\.isMenuBar, true)
        } else {
            // So the keys can be looked up at any time.
            ForEach(MenuKey.allCases, id: \.self) { Button($0.title) {}.menuKey($0) }.disabled(true).environment(\.isMenuBar, true)
        }
    }

    private func isCurrent(_ post: Post) -> Bool {
        #if os(macOS)
        guard let window = NSApp.keyWindow, window === MainWindow.current, window.attachedSheet == nil else { return false }
        #endif
        return keys?.target?.copies.first?.post.id == post.id
    }
}
