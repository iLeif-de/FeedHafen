import SocialCore
import SwiftUI

/// What the user wants to do with the accounts (A1).
enum AccountRequest { case add, renew(Account), remove(Account) }

extension View {
    /// Shows the dialogs for adding, renewing and removing accounts.
    func managesAccounts(_ request: Binding<AccountRequest?>) -> some View { modifier(AccountManagement(request: request)) }
}

private struct AccountManagement: ViewModifier {
    @Environment(AccountStore.self) private var store
    @Binding var request: AccountRequest?

    private struct Login: Identifiable {
        let renewing: Account?
        var id: String { renewing?.id ?? "add" }
    }

    @State private var login: Login?
    @State private var removing: Account?
    @State private var isConfirming = false
    @State private var withdrawPage: URL?
    @State private var isShowingWithdraw = false
    @State private var removalError: Text?
    @State private var isShowingError = false

    func body(content: Content) -> some View {
        content
            .onChange(of: request != nil) {
                switch request {
                case .add: login = Login(renewing: nil)
                case .renew(let account): login = Login(renewing: account)
                case .remove(let account): (removing, isConfirming) = (account, true)
                case nil: return
                }
                request = nil
            }
            .sheet(item: $login) { LoginView(renewing: $0.renewing).scaledControls().appTextSize() }
            .confirmationDialog("Remove \(removing?.handle ?? "")?", isPresented: $isConfirming, titleVisibility: .visible, presenting: removing) { account in
                Button("Remove Account", role: .destructive) { remove(account) }
            } message: { _ in
                if store.isSyncing, !store.onlyHere.contains(removing?.id ?? "") {
                    Text("Its credentials and stored posts are deleted from all devices that share your iCloud. The account itself stays.")
                } else {
                    Text("Its credentials and stored posts are deleted from this device. The account itself stays.")
                }
            }
            .alert("Withdraw Access", isPresented: $isShowingWithdraw, presenting: withdrawPage) { page in
                Button("Open Settings Page") { openInBrowser(page) }
                Button("OK", role: .cancel) {}
            } message: { _ in
                Text("The account was removed, but the service could not be told. Please withdraw access for FeedHafen in your account settings.")
            }
            .alert("The Account Could Not Be Removed", isPresented: $isShowingError, presenting: removalError) { _ in
                Button("OK", role: .cancel) {}
            } message: { $0 }
    }

    private func remove(_ account: Account) {
        Task {
            do {
                if case .withdrawManually(let page?) = try await store.remove(account) { (withdrawPage, isShowingWithdraw) = (page, true) }
            } catch { (removalError, isShowingError) = (errorText(error), true) }
        }
    }
}
