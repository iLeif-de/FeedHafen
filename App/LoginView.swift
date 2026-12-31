import AuthenticationServices
import SocialCore
import SwiftUI

/// Adds an account or signs an existing one in again.
struct LoginView: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser

    let renewing: Account?
    @State private var network: Network
    @State private var server: String
    @State private var handle: String
    @State private var password = ""
    @State private var problem: Text?
    @State private var login: Task<Void, Never>?

    init(renewing: Account?) {
        self.renewing = renewing
        let network = renewing?.service.network ?? .activityPub
        _network = State(initialValue: network)
        _server = State(initialValue: network == .activityPub ? renewing?.server.host() ?? "" : "")
        _handle = State(initialValue: network == .atProto ? renewing?.handle ?? "" : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            (renewing == nil ? Text("Add Account") : Text("Sign In Again"))
                .scaledFont(.body, .bold).padding([.top, .horizontal], 20)
            Form {
                if renewing == nil {
                    Picker("Service", selection: $network) {
                        Text(verbatim: "Mastodon / Pixelfed").tag(Network.activityPub)
                        Text(verbatim: "Bluesky / Eurosky").tag(Network.atProto)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    switch network {
                    case .activityPub:
                        TextField("Server", text: $server, prompt: Text("example.social")).disabled(renewing != nil)
                    case .atProto:
                        TextField("Handle", text: $handle, prompt: Text("name.bsky.social"))
                        SecureField("App Password", text: $password, prompt: Text(verbatim: "xxxx-xxxx-xxxx-xxxx"))
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        switch network {
                        case .activityPub: Text("You allow access on your server’s page. FeedHafen never sees your password.").foregroundStyle(Color.secondary)
                        case .atProto:
                            Text("FeedHafen signs in with an app password, which also reaches your other devices. You create it on a page of Bluesky, for Eurosky as well. Do not use your main password.").foregroundStyle(Color.secondary)
                            // The browser knows the user's sign-in, a page inside the app would not.
                            Button("Create App Password…", systemImage: "safari") { openInBrowser(AccountStore.appPasswordPage) }
                                .buttonShapes().padding(.vertical, 4)
                        }
                        if let problem {
                            Label { problem } icon: { Image(systemName: "exclamationmark.triangle.fill") }.foregroundStyle(.red)
                        }
                    }
                    .scaledFont(.callout) // gray on everything would make the button look disabled
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .addressEntry()
            .disabled(login != nil)
            HStack(spacing: 12) {
                if login != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { login?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button(action: start) { network == .activityPub ? Text("Continue in Browser") : Text("Sign In") }
                    .keyboardShortcut(.defaultAction)
                    .mainButtonShape()
                    .disabled(login != nil || !isComplete)
            }
            .buttonShapes()
            .padding(20)
        }
        .windowSize(width: 440)
        .onChange(of: network) { problem = nil }
        .onDisappear { login?.cancel() }
    }

    private var isComplete: Bool {
        network == .activityPub ? !server.isEmpty : !handle.isEmpty && !password.isEmpty
    }

    private func start() {
        problem = nil
        login = Task {
            defer { login = nil }
            do {
                switch network {
                case .activityPub:
                    let pending = try await store.beginBrowserLogin(server: server)
                    let callback = try await browser.authenticate(using: pending.pageURL, callback: .customScheme(AccountStore.callbackScheme), additionalHeaderFields: [:])
                    try await store.finishBrowserLogin(pending, callback: callback, renewing: renewing)
                case .atProto:
                    try await store.login(handle: handle, appPassword: password, renewing: renewing)
                    password = ""
                }
                dismiss()
            } catch is CancellationError {
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            } catch {
                problem = errorText(error)
            }
        }
    }
}
