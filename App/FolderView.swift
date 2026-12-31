import SocialCore
import SwiftUI

/// Posts of a folder (A31).
struct FolderView: View {
    @Environment(Detail.self) private var detail
    @State private var request: FolderRequest?
    let folder: Folder

    var body: some View {
        let model = detail.folders.posts(in: folder)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !folder.servers.isEmpty, !detail.folders.canHaveServers {
                        Label { Text("The servers of this folder need a Mastodon or Pixelfed account.") } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        .foregroundStyle(.secondary).padding(14)
                        Divider()
                    }
                    MixedPostsList(model: model, isInStream: true)
                }
                .scrollTargetLayout()
            }
            .takesKeys(as: .list, .init { model.items.map(\.id) } copies: { id in model.items.first { $0.id == id }?.copies ?? [] } show: { proxy.scrollTo($0, anchor: .rowTop) } open: { id in
                if let item = model.items.first(where: { $0.id == id }) { detail.open(item) }
            })
            .pullToRefresh(isRefreshing: model.isLoading && !model.items.isEmpty) { model.reload() }
            .id(model.reloads)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .newPostButton()
        .toolbar {
            Button("Edit Folder…", systemImage: "slider.horizontal.3") { request = .edit(folder) }
            Button("Refresh", systemImage: "arrow.clockwise") { model.reload() }
                .keyboardShortcut("r")
                .disabled(model.isLoading)
        }
        .managesFolders($request)
    }
}

enum FolderRequest: Identifiable {
    case edit(Folder), delete(Folder)

    var id: String {
        switch self {
        case .edit(let folder): "edit \(folder.id)"
        case .delete(let folder): "delete \(folder.id)"
        }
    }
}

struct FolderCommands: View {
    let folder: Folder
    @Binding var request: FolderRequest?

    var body: some View {
        Button("Edit Folder…", systemImage: "slider.horizontal.3") { request = .edit(folder) }
        Button("Delete Folder…", systemImage: "trash", role: .destructive) { request = .delete(folder) }
    }
}

extension View {
    func managesFolders(_ request: Binding<FolderRequest?>) -> some View { modifier(FolderManagement(request: request)) }
}

private struct FolderManagement: ViewModifier {
    @Environment(Detail.self) private var detail
    @Binding var request: FolderRequest?
    @State private var failure: AccountError?

    private var edited: Binding<Folder?> {
        Binding { if case .edit(let folder)? = request { folder } else { nil } } set: { if $0 == nil { request = nil } }
    }
    private var deleted: Folder? { if case .delete(let folder)? = request { folder } else { nil } }

    func body(content: Content) -> some View {
        content
            .sheet(item: edited) { FolderEditor(folder: $0).scaledControls().appTextSize() }
            .background {
                Color.clear.confirmationDialog(Text("Delete the folder “\(deleted?.name ?? "")”?"), isPresented: Binding { deleted != nil } set: { if !$0, deleted != nil { request = nil } },
                                               titleVisibility: .visible, presenting: deleted) { folder in
                    Button("Delete Folder", role: .destructive) {
                        do { try detail.folders.delete(folder.id) } catch { failure = .storage }
                    }
                } message: { _ in Text("No posts are deleted.") }
            }
            .alert("That Did Not Work", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in
                Button("OK", role: .cancel) {}
            } message: { errorText($0) }
    }
}

private struct FolderEditor: View {
    @Environment(Detail.self) private var detail
    @Environment(\.dismiss) private var dismiss
    @State var folder: Folder
    @State private var typedTag = ""
    @State private var typedServer = ""
    @State private var isTagWrong = false
    @State private var serverProblem: AccountError?
    @State private var failure: AccountError?
    /// Asks a server whether it shows its posts.
    @State private var checking: Task<Void, Never>?

    private var title: Text { detail.folders[folder.id] == nil ? Text("New Folder") : Text("Edit Folder") }

    var body: some View {
        #if os(macOS)
        // The title of a navigation stack is off center in a sheet.
        VStack(alignment: .leading, spacing: 0) {
            title.scaledFont(.body, .bold).padding([.top, .horizontal], 20)
            form
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).mainButtonShape().disabled(!canSave)
            }
            .buttonShapes().padding(20)
        }
        .frame(width: 440, height: 520)
        #else
        NavigationStack {
            form
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!canSave) }
                }
        }
        #endif
    }

    private var form: some View {
        Form {
            Section { TextField("Name", text: $folder.name) }
            Section {
                ForEach(folder.tags, id: \.self) { tag in entry("#\(tag)") { folder.remove(tag: tag) } }
                field("Add Hashtag", $typedTag) { addTag() }
                    .onChange(of: typedTag) { isTagWrong = false }
                if isTagWrong { Text("A hashtag has only letters, digits and “_”, and not only digits.").foregroundStyle(.orange) }
            } header: { Text("Hashtags") } footer: { note("All your accounts are asked for them.") }
            if detail.folders.canHaveServers || !folder.servers.isEmpty {
                Section {
                    ForEach(folder.servers.sorted(), id: \.self) { server in entry(server) { folder.set(server, isIncluded: false) } }
                    if detail.folders.canHaveServers {
                        field("Add Server", $typedServer, isBusy: checking != nil) { addServer() }
                            .onChange(of: typedServer) { serverProblem = nil }
                        if let serverProblem { errorText(serverProblem).foregroundStyle(.orange) }
                    }
                } header: { Text("Servers") } footer: { note("The address of any Mastodon server, such as example.social. You see what people write there, without an account of your own.") }
            }
            if let failure { errorText(failure).foregroundStyle(.orange) }
        }
        .formStyle(.grouped)
        .onDisappear { checking?.cancel() }
    }

    private func entry(_ name: String, remove: @escaping () -> Void) -> some View {
        HStack {
            Text(verbatim: name)
            Spacer()
            Button("Remove \(name)", systemImage: "minus.circle.fill", action: remove)
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, isBusy: Bool = false, add: @escaping () -> Void) -> some View {
        HStack {
            TextField(title, text: text, prompt: Text(title))
                .labelsHidden().multilineTextAlignment(.leading).autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never).submitLabel(.done)
                #endif
                .onSubmit(add)
                .disabled(isBusy)
            if isBusy { ProgressView().controlSize(.small) }
            Button("Add", action: add).disabled(text.wrappedValue.isEmpty || isBusy).buttonStyle(.borderless)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View { Text(text).frame(maxWidth: .infinity, alignment: .leading) }

    /// What is still in the fields counts.
    private var canSave: Bool {
        var copy = folder
        guard checking == nil, copy.add(tags: typedTag) else { return false }
        if !typedServer.isEmpty { copy.set(typedServer, isIncluded: true) }
        return copy.isComplete
    }

    private func addTag() {
        if folder.add(tags: typedTag) { typedTag = "" } else { isTagWrong = true }
    }

    private func addServer(then next: @escaping () -> Void = {}) {
        guard checking == nil, !typedServer.isEmpty else { return }
        serverProblem = nil
        checking = Task {
            defer { checking = nil }
            do {
                let server = try await detail.folders.check(server: typedServer)
                guard !Task.isCancelled else { return }
                folder.set(server, isIncluded: true)
                typedServer = ""
                next()
            } catch {
                if !Task.isCancelled { serverProblem = error as? AccountError ?? .noConnection }
            }
        }
    }

    private func save() {
        addTag()
        guard !isTagWrong else { return }
        if typedServer.isEmpty { store() } else { addServer(then: store) }
    }

    private func store() {
        do {
            try detail.folders.save(folder)
            dismiss()
        } catch { failure = .storage }
    }
}
