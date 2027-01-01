import AVFoundation
import SocialCore
import SwiftUI

#if os(iOS)
/// The settings as a sheet (A15, A19).
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AppearanceSettings()
                .pageTitle(Text("Settings"))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
#endif

/// The settings window of the Mac (A15).
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Appearance", systemImage: "textformat.size") { AppearanceSettings() }
            Tab("Reading", systemImage: "book") { Form { ReadingSettings() }.formStyle(.grouped) }
            Tab("Read Aloud", systemImage: "speaker.wave.2") { SpeechSettings() }
            Tab("Accounts", systemImage: "person.2") { AccountSettings() }
        }
        .windowSize(width: 560, height: 420)
    }
}

private struct AppearanceSettings: View {
    @AppStorage(TextSize.key) private var textSize = TextSize.standard

    var body: some View {
        Form {
            Section {
                Slider(value: $textSize, in: TextSize.range, step: 1) { Text("Text Size") } minimumValueLabel: {
                    Text(verbatim: "A").font(.system(size: 11)).accessibilityHidden(true)
                } maximumValueLabel: {
                    Text(verbatim: "A").font(.system(size: 20)).accessibilityHidden(true)
                }
                .accessibilityValue(Text("\(Int(textSize)) points"))
                LabeledContent {
                    Button("Reset") { textSize = TextSize.standard }.disabled(textSize == TextSize.standard)
                } label: { Text("\(Int(textSize)) points") }
            }
            Section("Preview") {
                HStack(alignment: .top, spacing: 10) {
                    AvatarView(url: nil, size: 40)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Example Person").fontWeight(.semibold)
                        Text("This is how posts look in this size.").fixedSize(horizontal: false, vertical: true)
                        Text("Details are a little smaller.").scaledFont(.small).foregroundStyle(.secondary)
                    }
                }
                .scaledControls()
                .appTextSize()
                .accessibilityElement(children: .combine)
            }
            #if os(iOS)
            ReadingSettings()
            Section {
                NavigationLink("Read Aloud") { SpeechSettings().pageTitle(Text("Read Aloud")) }
                NavigationLink("Accounts") { AccountSettings().pageTitle(Text("Accounts")) }
                NavigationLink("Help") { HelpView().pageTitle(Text("Help")) }
                NavigationLink("About FeedHafen") { FeedHafenAboutView() }
            }
            #endif
        }
        .formStyle(.grouped)
    }
}

/// How links open and what stays covered (A3, A22).
private struct ReadingSettings: View {
    @AppStorage(ReadingChoice.opensPagesHere) private var opensHere = true
    @AppStorage(ReadingChoice.mediaCover) private var cover = MediaCover.account
    @Environment(AccountStore.self) private var accounts
    @Environment(Composer.self) private var composer

    var body: some View {
        Section {
            Picker("Open Web Pages", selection: $opensHere) {
                Text("In FeedHafen").tag(true)
                Text("In the Browser").tag(false)
            }
        } footer: {
            #if os(macOS)
            Text("Pages in FeedHafen do not know your sign-ins and extensions from the browser.").foregroundStyle(.secondary)
            #endif
        }
        Section {
            Picker("Media With a Content Warning", selection: $cover) {
                Text("As in the Account").tag(MediaCover.account)
                Text("Always Show").tag(MediaCover.never)
                Text("Always Cover").tag(MediaCover.always)
            }
        } footer: {
            Text("Posts with a written warning stay closed until you open them.").foregroundStyle(.secondary)
        }
        Section {
            ForEach(accounts.accounts) { account in
                if let url = account.settingsURL {
                    // In the browser, where the person is signed in.
                    Button { openInBrowser(url) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: account.service.name)
                                Text(verbatim: "@\(account.handle)").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward.square").foregroundStyle(Color.accentColor).accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help("Open Settings").accessibilityHint("Open Settings")
                }
            }
            Button("Reset to Account Settings") { (cover, composer.lastLanguage) = (.account, nil) }
                .disabled(cover == .account && composer.lastLanguage == nil)
        } header: { Text("Account Settings") } footer: {
            Text("FeedHafen follows what you have set at each service and never changes it there. Resetting drops what you have set differently here.").foregroundStyle(.secondary)
        }
    }
}

/// A voice for each language, and how fast it speaks (A32).
private struct SpeechSettings: View {
    @Environment(Speaker.self) private var speaker
    /// Asked for here, without a chosen voice yet.
    @State private var added: [String] = []
    @State private var voices = Speaker.installed()

    var body: some View {
        @Bindable var speaker = speaker
        Form {
            Section {
                ForEach(languages, id: \.self) { language in
                    HStack {
                        Picker(selection: Binding { voices.contains { $0.identifier == speaker.voices[language] } ? speaker.voices[language] : nil } set: { speaker.voices[language] = $0 }) {
                            Text("System Voice").tag(String?.none)
                            Divider()
                            ForEach(choice(language), id: \.identifier) { Text(verbatim: Self.name($0)).tag(String?.some($0.identifier)) }
                        } label: { Text(verbatim: Self.name(language)) }
                        Button("Listen", systemImage: "play.circle") { speaker.test(language) }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Listen")
                    }
                }
                Menu("Add Language") {
                    ForEach(others, id: \.self) { language in Button { added.append(language) } label: { Text(verbatim: Self.name(language)) } }
                }
                .fixedSize()
            } footer: {
                Text("FeedHafen recognizes the language of a post and uses its voice. You can download better voices in the system settings under Accessibility.").foregroundStyle(.secondary)
            }
            Section("Speed") {
                Slider(value: $speaker.rate, in: Speaker.rates) { Text("Speed") } minimumValueLabel: {
                    Image(systemName: "tortoise").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "hare").accessibilityHidden(true)
                }
                .labelsHidden()
                Button("Reset") { speaker.rate = Speaker.usualRate }.disabled(speaker.rate == Speaker.usualRate)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification).receive(on: RunLoop.main)) { _ in voices = Speaker.installed() }
        .onDisappear { speaker.stop() }
    }

    /// Those of the person first, then the chosen ones.
    private var languages: [String] {
        var seen: Set<String> = []
        return ((Locale.preferredLanguages + [Speaker.appLanguage, "en"]).map(SpokenLanguage.base) + speaker.voices.keys.sorted() + added).filter { seen.insert($0).inserted }
    }

    private var others: [String] {
        Set(voices.map { SpokenLanguage.base($0.language) }).subtracting(languages).sorted { Self.name($0).localizedStandardCompare(Self.name($1)) == .orderedAscending }
    }

    /// The better ones first.
    private func choice(_ language: String) -> [AVSpeechSynthesisVoice] {
        voices.filter { SpokenLanguage.base($0.language) == language }.sorted {
            $0.quality != $1.quality ? $0.quality.rawValue > $1.quality.rawValue : Self.name($0).localizedStandardCompare(Self.name($1)) == .orderedAscending
        }
    }

    private static func name(_ language: String) -> String { Locale.current.localizedString(forLanguageCode: language) ?? language }

    private static func name(_ voice: AVSpeechSynthesisVoice) -> String {
        let region = Locale.Language(identifier: voice.language).region.flatMap { Locale.current.localizedString(forRegionCode: $0.identifier) }
        let quality = voice.name.contains("(") ? nil : voice.quality == .premium ? String(localized: "premium") : voice.quality == .enhanced ? String(localized: "enhanced") : nil
        return [voice.name, region, quality].compactMap(\.self).joined(separator: ", ")
    }
}

private struct AccountSettings: View {
    @Environment(AccountStore.self) private var store
    @Environment(HomeStream.self) private var stream
    @State private var request: AccountRequest?

    var body: some View {
        Form {
            Section {
                ForEach(store.accounts) { account in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            AccountRow(account: account, problem: nil)
                            state(account).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Menu("Actions") {
                            Button("Sign In Again…") { request = .renew(account) }
                            Button("Remove Account…", role: .destructive) { request = .remove(account) }
                        }
                        .menuStyle(.button).buttonShapes().fixedSize()
                    }
                }
                if store.accounts.isEmpty { Text("No accounts yet").foregroundStyle(.secondary) }
            } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(store.waiting) { account in
                        Label("Waiting for the sign-in of \(account.handle) from your iCloud Keychain. If it does not arrive, turn the keychain on in the system settings or add the account here.", systemImage: "icloud")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Add Account…") { request = .add }.buttonShapes()
                }
            }
        }
        .formStyle(.grouped)
        .managesAccounts($request)
    }

    private func state(_ account: Account) -> Text {
        if account.needsLogin { return Text("Sign-in needed").foregroundStyle(.orange) }
        if account.lacksRights { return Text("Sign in again so that following and pictures work.").foregroundStyle(.orange) }
        if let problem = stream.problems[account.id] { return errorText(problem).foregroundStyle(.orange) }
        if store.onlyHere.contains(account.id) { return Text("Only on this device. Sign in again to use it on your other devices.").foregroundStyle(.secondary) }
        if !account.canRestrict { return Text("Signed in. Sign in again to mute and block people.").foregroundStyle(.secondary) }
        return Text("Signed in").foregroundStyle(.secondary)
    }
}
