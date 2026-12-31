import SocialCore
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
typealias PlatformController = NSViewController
#else
typealias PlatformController = UIViewController
#endif

/// The small window in the share menu of other apps (A30). It leaves a draft for the app: no accounts, no network.
final class ShareController: PlatformController {
    private let state = ShareState()

    #if os(macOS)
    override func loadView() { view = NSHostingView(rootView: content) }
    #else
    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: content)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
    #endif

    private var content: ShareView {
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        Task { await state.save(items) }
        return ShareView(state: state) { [weak self] in self?.close() } openApp: { [weak self] in
            if await self?.openApp() == true { self?.close() } else { self?.state.couldNotOpen = true }
        }
    }

    private func close() { extensionContext?.completeRequest(returningItems: nil) }

    /// - Returns: false if the system refuses; the draft then waits (D-044).
    private func openApp() async -> Bool {
        #if os(macOS)
        // FeedHafen.app/Contents/PlugIns/FeedHafenShare.appex
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return (try? await NSWorkspace.shared.openApplication(at: app, configuration: .init())) != nil
        #else
        // The extension context refuses this in a share menu; its window scene does it (measured on iOS 27).
        return await view.window?.windowScene?.open(URL(string: "feedhafen-open://draft")!, options: nil) ?? false
        #endif
    }
}

@MainActor @Observable final class ShareState {
    enum Phase: Equatable { case working, saved(String), empty, failed }
    private(set) var phase = Phase.working
    var couldNotOpen = false

    func save(_ items: [NSExtensionItem]) async {
        guard let draft = await read(items).draft() else { phase = .empty; return }
        do {
            guard let inbox = SharedInbox(group: Bundle.main.object(forInfoDictionaryKey: "ShareGroup") as? String) else { phase = .failed; return }
            try inbox.add(draft)
            phase = .saved(draft)
        } catch { phase = .failed }
    }

    private func read(_ items: [NSExtensionItem]) async -> SharedContent {
        var content = SharedContent()
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
                let page = await load(provider, .propertyList) { item in
                    let result = (item as? [String: Any])?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any]
                    return [result?["link"] as? String ?? "", result?["selection"] as? String ?? ""]
                }
                if let page { (content.link, content.selection) = (URL(string: page[0]) ?? content.link, page[1]) }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                let link = await load(provider, .url) { ($0 as? URL) ?? ($0 as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) } }
                content.link = content.link ?? link
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                let text = await load(provider, .plainText) { ($0 as? String) ?? ($0 as? NSAttributedString)?.string ?? ($0 as? Data).flatMap { String(data: $0, encoding: .utf8) } }
                content.text = content.text ?? text
            }
        }
        // Beside a page this is only its title.
        if content.text == nil, content.link == nil { content.text = items.lazy.compactMap { $0.attributedContentText?.string }.first }
        return content
    }

    private func load<Value: Sendable>(_ provider: NSItemProvider, _ type: UTType, _ convert: @escaping @Sendable (Any?) -> Value?) async -> Value? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, _ in continuation.resume(returning: convert(item)) }
        }
    }
}

private struct ShareView: View {
    let state: ShareState
    let close: () -> Void
    let openApp: () async -> Void

    private var canOpen: Bool { if case .saved = state.phase { !state.couldNotOpen } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch state.phase {
            case .working: ProgressView().frame(maxWidth: .infinity)
            case .saved(let draft):
                Label("Your draft is waiting in FeedHafen", systemImage: "tray.and.arrow.down").font(.headline)
                ScrollView { Text(verbatim: draft).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 180).fixedSize(horizontal: false, vertical: true)
                    .padding(10).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                if state.couldNotOpen {
                    Label("FeedHafen could not be opened from here. Please open it yourself.", systemImage: "exclamationmark.triangle").font(.callout)
                }
                Text("It opens the next time you go to FeedHafen. Nothing has been posted yet.").font(.callout).foregroundStyle(.secondary)
            case .empty: Label("There is nothing here that FeedHafen can post.", systemImage: "questionmark.circle").font(.headline)
            case .failed: Label("The draft could not be saved.", systemImage: "exclamationmark.triangle").font(.headline)
            }
            #if os(iOS)
            if canOpen { Button { Task { await openApp() } } label: { Text("Open FeedHafen").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large) }
            Button(action: close) { Text("OK").frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.large)
            Spacer(minLength: 0)
            #else
            HStack {
                Spacer()
                if canOpen { Button("OK", action: close); Button("Open FeedHafen") { Task { await openApp() } }.keyboardShortcut(.defaultAction) }
                else { Button("OK", action: close).keyboardShortcut(.defaultAction) }
            }
            #endif
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 400)
        #endif
    }
}
