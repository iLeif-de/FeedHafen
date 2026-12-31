#if os(macOS)
import SwiftUI
import WebKit

/// A web page in a window of its own (A22). iPhone and iPad use Apple's Safari view instead.
struct WebPageView: View {
    static let windowID = "web"

    let url: URL
    @State private var page = WebPage(configuration: configuration, navigationDecider: Decider())
    @State private var hasFailed = false

    /// Nothing a page stores survives the window.
    private static var configuration: WebPage.Configuration {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        return configuration
    }

    var body: some View {
        WebView(page)
            .overlay {
                if hasFailed {
                    ContentUnavailableView {
                        Label("The page could not be loaded.", systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button("Try Again") { load(url) }
                        Button("Open in Browser") { openInBrowser(url) }
                    }
                    .background(.background)
                }
            }
            .overlay(alignment: .top) { if page.isLoading { ProgressView(value: page.estimatedProgress).progressViewStyle(.linear) } }
            .navigationTitle(Text(verbatim: page.title.isEmpty ? url.host() ?? "" : page.title))
            .navigationSubtitle(Text(verbatim: page.url?.host() ?? url.host() ?? ""))
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Back", systemImage: "chevron.backward") { if let item = page.backForwardList.backList.last { follow(page.load(item)) } }
                        .keyboardShortcut("[").disabled(page.backForwardList.backList.isEmpty)
                    Button("Forward", systemImage: "chevron.forward") { if let item = page.backForwardList.forwardList.first { follow(page.load(item)) } }
                        .keyboardShortcut("]").disabled(page.backForwardList.forwardList.isEmpty)
                }
                ToolbarItemGroup {
                    Button("Reload", systemImage: "arrow.clockwise") { hasFailed ? load(url) : follow(page.reload()) }.keyboardShortcut("r")
                    ShareWithApp(url: page.url ?? url)
                    Button("Open in Browser", systemImage: "safari") { openInBrowser(page.url ?? url) }
                }
            }
            .frame(minWidth: 480, minHeight: 360)
            .onAppear { if page.url == nil { load(url) } }
    }

    private func load(_ url: URL) { follow(page.load(url)) }

    private func follow(_ events: some AsyncSequence<WebPage.NavigationEvent, any Error>) {
        hasFailed = false
        Task {
            do { for try await _ in events {} } catch {
                // Going elsewhere before the page is complete is no failure.
                if !page.isLoading, page.url == nil || page.title.isEmpty { hasFailed = true }
            }
        }
    }

    private struct Decider: WebPage.NavigationDeciding {
        mutating func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
            // A page of a stranger must not start other apps.
            guard let scheme = action.request.url?.scheme?.lowercased(), ["http", "https", "about", "blob", "data"].contains(scheme) else { return .cancel }
            // There is no second window for a link that asks for one.
            // And unencrypted pages are blocked here by the system.
            if let url = action.request.url, action.target == nil || (action.target?.isMainFrame == true && scheme == "http") {
                openInBrowser(url)
                return .cancel
            }
            return .allow
        }
    }
}
#endif
