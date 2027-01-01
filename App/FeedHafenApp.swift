import AppIntents
import SocialCore
import SwiftUI

@main
struct FeedHafenApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var lifecycle: Lifecycle
    #else
    @Environment(\.scenePhase) private var phase
    #endif
    @State private var accounts: AccountStore
    @State private var stream: HomeStream
    @State private var detail: Detail
    @State private var reactions: Reactions
    @State private var composer: Composer
    @State private var prompts = Prompts()
    @State private var navigation: Navigation
    @State private var keys: KeyNavigator
    @State private var speaker = Speaker()

    init() {
        PictureFile.removeAll()
        ReadingChoice.takeOver()
        let ownKeychain = KeychainCredentialStore(service: "feedhafen")
        #if ICLOUD_SYNC
        let shared: (any SharedStorage)? = CloudStorage()
        let credentials: any CredentialStore = SyncedCredentialStore(shared: KeychainCredentialStore(service: "feedhafen", isShared: true), local: ownKeychain)
        #else
        let shared: (any SharedStorage)? = nil
        let credentials: any CredentialStore = ownKeychain
        #endif
        let accounts = AccountStore(
            file: URL.applicationSupportDirectory.appending(path: "feedhafen/accounts.json"),
            credentials: credentials,
            transport: URLSessionTransport(),
            shared: shared,
            cardsFile: URL.cachesDirectory.appending(path: "feedhafen/cards.json"),
            preferencesFile: URL.applicationSupportDirectory.appending(path: "feedhafen/preferences.json")
        )
        _accounts = State(initialValue: accounts)
        let stream = HomeStream(store: accounts, cacheFile: URL.applicationSupportDirectory.appending(path: "feedhafen/stream.store"), shared: shared, device: Self.device)
        _stream = State(initialValue: stream)
        let detail = Detail(accounts: accounts, stream: stream, noticesFile: URL.applicationSupportDirectory.appending(path: "feedhafen/notifications.json"),
                            foldersFile: URL.applicationSupportDirectory.appending(path: "feedhafen/folders.json"), shared: shared)
        _detail = State(initialValue: detail)
        _keys = State(initialValue: KeyNavigator(detail: detail))
        let reactions = Reactions(accounts: accounts, stream: stream, detail: detail)
        _reactions = State(initialValue: reactions)
        let composer = Composer(accounts: accounts, detail: detail, reactions: reactions)
        composer.inbox = SharedInbox(group: Bundle.main.object(forInfoDictionaryKey: "ShareGroup") as? String)
        composer.lastLanguage = UserDefaults.standard.string(forKey: "lastLanguage")
        composer.languageChanged = { UserDefaults.standard.set($0, forKey: "lastLanguage") }
        _composer = State(initialValue: composer)
        // Shortcuts may start the app without a window (A24).
        let automation = Automation(accounts: accounts, stream: stream, detail: detail, composer: composer)
        AppDependencyManager.shared.add(dependency: automation)
        let navigation = Navigation()
        _navigation = State(initialValue: navigation)
        AppDependencyManager.shared.add(dependency: navigation)
        precondition(!ShortcutActions.all.isEmpty) // an assert would vanish from release builds
    }

    /// Tells this device from the person's others; means nothing outside the app.
    private static var device: String {
        if let known = UserDefaults.standard.string(forKey: "device") { return known }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "device")
        return new
    }

    var body: some Scene {
        WindowGroup(id: MainView.windowID) {
            MainView()
                .opensLinks()
                .appTextSize()
                .environment(accounts)
                .environment(stream)
                .environment(detail)
                .environment(reactions)
                .environment(composer)
                .environment(prompts)
                .environment(keys)
                .environment(speaker)
                .environment(navigation)
                #if os(macOS)
                .onAppear { (lifecycle.stream, lifecycle.notices, lifecycle.composer) = (stream, detail.notices, composer) }
                #else
                // The system may end the app at any time once it is in the background.
                .onChange(of: phase) { if phase == .background { saveInBackground() } }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif
        .commands {
            #if os(macOS)
            AboutCommands()
            HelpCommands()
            MainWindowCommands()
            #endif
            TextSizeCommands()
            PostMenuCommands(accounts: accounts, composer: composer, detail: detail, prompts: prompts, reactions: reactions, speaker: speaker)
            CommandGroup(replacing: .newItem) {
                Button("New Post") { composer.startNew() }.keyboardShortcut("n").disabled(accounts.accounts.isEmpty)
            }
        }
        #if os(macOS)
        WindowGroup(id: PictureViewer.windowID, for: PictureShow.self) { $show in
            if let show { PictureViewer(show: show).appTextSize().environment(accounts).environment(reactions) }
        }
        .defaultSize(width: 1000, height: 760)
        .restorationBehavior(.disabled)
        .commandsRemoved()
        WindowGroup(id: WebPageView.windowID, for: URL.self) { $url in
            if let url { WebPageView(url: url) }
        }
        .defaultSize(width: 1000, height: 820)
        .restorationBehavior(.disabled)
        .commandsRemoved()
        Window("About FeedHafen", id: FeedHafenAboutView.windowID) {
            FeedHafenAboutView().frame(width: 440, height: 580)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commandsRemoved()
        Window("FeedHafen Help", id: HelpView.windowID) { HelpView().scaledControls().appTextSize() }
            .defaultSize(width: 560, height: 680)
            .restorationBehavior(.disabled)
            .commandsRemoved()
        Settings {
            SettingsView()
                .environment(accounts)
                .environment(stream)
                .environment(speaker)
                .environment(composer)
        }
        #endif
    }

    #if os(iOS)
    private func saveInBackground() {
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await stream.flush()
            await detail.notices.flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }
    #endif
}

#if os(macOS)

/// Before the app quits: asks about an unfinished post and lets the last reading position reach the disk.
final class Lifecycle: NSObject, NSApplicationDelegate {
    var stream: HomeStream?
    var notices: Notices?
    var composer: Composer?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if composer?.current?.hasContent == true {
            let alert = NSAlert()
            alert.messageText = String(localized: "Discard this post?")
            alert.informativeText = String(localized: "What you have written will be lost.")
            alert.addButton(withTitle: String(localized: "Keep Writing"))
            alert.addButton(withTitle: String(localized: "Discard")).hasDestructiveAction = true
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
            composer?.close() // a draft from another app would come back
        }
        guard let stream else { return .terminateNow }
        Task {
            await stream.flush()
            await notices?.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#endif
