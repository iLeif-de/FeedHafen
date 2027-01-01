import SocialCore
import SwiftUI

/// What the user chose about reading (A3, A22). Each device keeps its own choice.
enum ReadingChoice {
    static let opensPagesHere = "opensPagesHere"
    static let mediaCover = "mediaCover"

    /// Until version 1.0 there was only a switch to always show them.
    static func takeOver(from defaults: UserDefaults = .standard) {
        let old = "showsSensitiveMedia"
        if defaults.bool(forKey: old), defaults.string(forKey: mediaCover) == nil { defaults.set(MediaCover.never.rawValue, forKey: mediaCover) }
        defaults.removeObject(forKey: old)
    }
}

/// Whether media with a content warning stay covered (A33).
enum MediaCover: String, CaseIterable { case account, never, always }

/// Always the browser, for the command of that name and for pages where people sign in.
@MainActor func openInBrowser(_ url: URL) {
    #if os(macOS)
    NSWorkspace.shared.open(url)
    #else
    UIApplication.shared.open(url)
    #endif
}

extension View {
    /// Web links open inside the app unless the user prefers the browser (A22, D-025).
    func opensLinks() -> some View { modifier(LinkOpener()) }

    /// Hashtags in this text open their newest posts; other links go their usual way (A23).
    func opensHashtags(of text: AttributedString, through accountIDs: [Account.ID], startsOver: Bool) -> some View {
        modifier(HashtagOpener(text: text, accountIDs: accountIDs, startsOver: startsOver))
    }
}

private struct LinkOpener: ViewModifier {
    @AppStorage(ReadingChoice.opensPagesHere) private var opensHere = true
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard opensHere, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return .systemAction }
            #if os(macOS)
            // The system blocks unencrypted pages in windows of an app.
            guard scheme == "https" else { return .systemAction }
            openWindow(id: WebPageView.windowID, value: url)
            return .handled
            #else
            return .systemAction(prefersInApp: true)
            #endif
        })
    }
}

private struct HashtagOpener: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Environment(Detail.self) private var detail
    let text: AttributedString
    let accountIDs: [Account.ID]
    let startsOver: Bool

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if !accountIDs.isEmpty, let tag = text.hashtag(linkedTo: url) {
                detail.openTag(tag, through: accountIDs, startsOver: startsOver)
            } else { openURL(url) }
            return .handled
        })
    }
}

/// Hands a link to other apps and to Shortcuts, through the share menu of the system (A16).
struct ShareWithApp: View {
    let url: URL
    var body: some View {
        ShareLink(item: url) { Label("Share with App…", systemImage: "square.and.arrow.up") }
    }
}
