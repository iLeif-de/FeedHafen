import SwiftUI

/// A short guide (A21): a window behind the Help menu on the Mac, a page of the settings on iPhone and iPad.
struct HelpView: View {
    static let windowID = "help"

    private struct Topic: Identifiable {
        let id: Int
        let title: LocalizedStringKey
        let symbol: String
        let lines: [LocalizedStringKey]
    }

    private let topics = [
        Topic(id: 0, title: "Add Accounts", symbol: "person.badge.plus", lines: [
            "**Mastodon and Pixelfed:** Enter the name of your server. You allow access on its page in the browser.",
            "**Bluesky and Eurosky:** Enter your handle and an app password. “Create App Password…” opens the page for it in the browser.",
            "An orange triangle means that something is wrong with an account. If its sign-in has expired, choose “Sign In Again…” in its menu.",
        ]),
        Topic(id: 1, title: "Read", symbol: "text.bubble", lines: [
            "“Home” shows the posts of all accounts, newest at the top. Choose an account to see only its posts.",
            "New posts arrive when the app starts, when you come back to it, every two minutes while it is open, and when you refresh: with the button, or by pulling the list down at its top. Your place stays.",
            "Your place stays where it is. The button at the top shows how many posts are above it, in blue if new ones are among them. The first click takes you to where the new posts begin, the next one to the newest.",
            "A click on a post opens its conversation, a click on a name the profile, a click on a hashtag its newest posts.",
            "“Translate…” in the menu of a post opens the translation of the system. On iPhone and iPad you choose another app for it in the system settings under Default Apps.",
            "Pictures and web pages open in the app. In the settings you can choose the browser for web pages.",
            "Whether media with a content warning are covered depends on your account. You can change that in the settings under “Reading”.",
        ]),
        Topic(id: 2, title: "React", symbol: "star", lines: [
            "Below every post you can reply, share and favorite. The account that received the post acts.",
            "To act with another account, right-click the symbol. On iPhone and iPad, touch and hold it. There you also see who shared or favorited.",
            "“Quote…” adds your own words. “Pass On To…” brings a post to another of your accounts: your own posts completely, those of others as a card.",
            "To hear about new posts of somebody you follow, click the bell in the profile. They then appear in the notifications. Pixelfed does not offer this.",
            "“Mute…” and “Block…” in the menu of a post or person keep somebody out of sight, in other apps as well. The profile offers to take it back.",
            "Posts, people, pictures and accounts have a menu with more commands: right-click, or touch and hold.",
            "“Share with App…” in these menus hands a link to other apps and to your shortcuts.",
        ]),
        Topic(id: 3, title: "Write", symbol: "square.and.pencil", lines: [
            "Choose the account at the top of the draft. The bar below inserts pictures, mentions, hashtags and links, with Mastodon polls as well.",
            "Type @ and at least two characters to get suggestions for people.",
            "Describe your pictures, so that people who cannot see them know what they show.",
            "A post follows the settings of your account: visibility, content warning for pictures, and who can reply or quote. The button with the language code changes them for this post only.",
        ]),
        Topic(id: 4, title: "Discover", symbol: "safari", lines: [
            "The search finds posts, people and hashtags through all accounts or one. On the Mac and iPad it is in the sidebar, on iPhone under “Discover”. Not every Mastodon server searches posts.",
            "Paste the link to a post into the search to open it here.",
            "Mastodon and Pixelfed offer “Explore”, “Server” and “World”, Mastodon also your own lists, which it now calls “Custom Feeds”. Bluesky and Eurosky offer your pinned feeds and your lists.",
            "A list collects people and belongs to one account; you create it at the service. A folder collects hashtags and servers across all accounts. If you turn on “Hide members in Home” for a list at Mastodon, new posts by these people no longer appear in your home timeline here either, unless another of your accounts follows them.",
            "On the Mac and iPad you find them above the posts of an account, lists also in the sidebar, on iPhone under “Discover”. A server can switch timelines off.",
            "In a folder you mix posts with certain hashtags and what people write on any Mastodon servers, without an account there. On the Mac and iPad folders are in the sidebar, on iPhone under “Discover”. They do not appear in the home timeline.",
        ]),
        Topic(id: 6, title: "Several Devices", symbol: "icloud", lines: [
            "Accounts and reading positions are shared through your iCloud. Sign in on one device and the account appears on the others. This needs iCloud Keychain on every device.",
            "The app follows where you read on another device, usually within seconds. It never jumps while you are scrolling.",
            "Removing an account removes it from all your devices.",
        ]),
        Topic(id: 7, title: "Shortcuts", symbol: "square.stack.3d.up", lines: [
            "To post a web page or text from another app, choose FeedHafen in its share menu. “Open FeedHafen” takes you to the draft; otherwise it opens the next time you go to FeedHafen.",
            "The Shortcuts app offers actions of FeedHafen: publish or prepare a post, reply, get posts and notifications, search posts, people and hashtags, share or favorite a post, follow people, and open the app at a certain place.",
            "Before publishing, sharing and following, a shortcut asks. You can turn that off in the action.",
            "For a shortcut in the share menu, let it receive URLs and start with “Find Post by Link”.",
        ]),
        Topic(id: 5, title: "Privacy", symbol: "lock", lines: [
            "FeedHafen talks directly to your services and has no server of its own.",
            "Your credentials are kept in the keychain, and in iCloud Keychain if you use several devices. Posts of the last days are stored on this device, so you can read them offline.",
            "Removing an account deletes both. Nothing you see in the app is reported to the services as read.",
        ]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(topics) { topic in
                    VStack(alignment: .leading, spacing: 8) {
                        Label { Text(topic.title) } icon: { Image(systemName: topic.symbol).foregroundStyle(.tint) }
                            .scaledFont(.title2, .bold).accessibilityAddTraits(.isHeader)
                        ForEach(Array(topic.lines.enumerated()), id: \.offset) { _, line in
                            Text(line).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                shortcuts
            }
            .textSelection(.enabled)
            .padding(24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text("Keyboard") } icon: { Image(systemName: "keyboard").foregroundStyle(.tint) }
                .scaledFont(.title2, .bold).accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("⌘ N", "New Post")
                row("⌘ ↩", "Send")
                row("⌘ R", "Refresh")
                row("⌘ ←  ⌘ [", "Back")
                row("J  K  ↓  ↑", "Next and previous post")
                row("␣", "Show the marked post and stay in the list")
                row("L  →  ↩", "Open the marked post")
                row("H  ←", "Back to the left")
                row("⇥  ⇧ ⇥", "Next column; on the right through person, links, pictures and quote")
                row("esc", "Back to the whole post")
                row("⌘ F", "Search")
                row("V", "Read aloud what is marked, or stop")
                ForEach(MenuKey.allCases, id: \.self) { row("⇧ ⌘ \(String($0.key.character).uppercased())", $0.title) }
                row("⌘ +  ⌘ −  ⌘ 0", "Text Size")
                #if os(macOS)
                row("⌘ 0", "Open the closed main window")
                row("⌘ ,", "Settings")
                #endif
            }
        }
    }

    private func row(_ keys: String, _ title: LocalizedStringKey) -> some View {
        GridRow {
            Text(verbatim: keys).monospaced().foregroundStyle(.secondary)
            Text(title)
        }
    }
}

#if os(macOS)
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("FeedHafen Help") { openWindow(id: HelpView.windowID) }.keyboardShortcut("?")
        }
    }
}
#endif
