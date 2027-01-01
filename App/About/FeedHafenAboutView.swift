import SwiftUI

/// The About window (A18): FeedHafen's texts for the shared `AppAboutView`.
struct FeedHafenAboutView: View {
    static let windowID = "about"

    private var configuration: AppAboutConfiguration {
        var about = AppAboutConfiguration(
            appName: "FeedHafen",
            tagline: String(localized: "A harbor for all your accounts."),
            author: "Leif Jensen-Pistorius",
            copyright: "© 2026 Leif Jensen-Pistorius"
        )
        about.role = String(localized: "Design & Development")
        about.platforms = "MAC + IOS"
        about.description = String(localized: "FeedHafen brings your Mastodon, Pixelfed, Bluesky and Eurosky accounts together: read, reply, share and post in one place. It talks directly to your services, without a server of its own.")
        about.footer = String(localized: "Made with curiosity.")

        // Links appear once the website and the repository are public.
        about.websiteURL = URL(string: "https://feedhafen.ileif.de")
        about.repositoryURL = URL(string: "https://github.com/iLeif-de/FeedHafen")

        about.licenseTitle = String(localized: "License")
        about.licenseSummary = String(localized: "FeedHafen is protected by copyright. All rights reserved. It is provided without warranty.")
        about.licenseResourceName = "LICENSE"
        about.licenseDisclosureTitle = String(localized: "Show License Text")
        about.licenseUnavailableText = String(localized: "The license text could not be loaded.")
        about.versionLabel = String(localized: "Version")
        about.buildLabel = String(localized: "Build")

        // Colors of the app icon (Design/AppIcon.svg).
        about.accentColor = Color(red: 0.23, green: 0.17, blue: 0.66)
        about.waveColor = Color(red: 0.24, green: 0.96, blue: 0.77)
        about.gradientStart = Color(red: 0.07, green: 0.05, blue: 0.29)
        about.gradientEnd = Color(red: 0.12, green: 0.09, blue: 0.44)
        return about
    }

    var body: some View {
        AppAboutView(configuration: configuration)
            #if os(macOS)
            .ignoresSafeArea(edges: .top) // the colors reach up behind the hidden title bar
            #endif
    }
}

#if os(macOS)
/// Replaces the system's About panel.
struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About FeedHafen") { openWindow(id: FeedHafenAboutView.windowID) }
        }
    }
}
#endif
