#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Lets the toolbar write at the cursor.
@MainActor final class TextInserter {
    fileprivate weak var view: ComposeTextView?

    /// Separates the insertion from the word before it.
    func insert(_ text: String) {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
        let range = view.selectedRange()
        let before = range.location > 0 ? (view.string as NSString).substring(with: NSRange(location: range.location - 1, length: 1)) : " "
        view.insertText(before.allSatisfy(\.isWhitespace) ? text : " " + text, replacementRange: range)
    }

    func showEmoji() {
        view?.window?.makeFirstResponder(view)
        NSApp.orderFrontCharacterPalette(nil)
    }

    func replace(_ range: NSRange, with text: String) {
        guard let view, NSMaxRange(range) <= (view.string as NSString).length else { return }
        view.window?.makeFirstResponder(view)
        view.insertText(text, replacementRange: range)
    }

    func focus() { view?.window?.makeFirstResponder(view) }
}

/// Text field without a box that grows with its content and colors links as the post will show them.
/// AppKit, because SwiftUI's editor neither takes pasted pictures nor colors text while typing.
struct PostTextEditor: NSViewRepresentable {
    @Binding var text: String
    let marks: [NSRange]
    let inserter: TextInserter
    /// For drafts that already end with a link.
    let startsAtTop: Bool
    let addPictures: ([Data]) -> Void
    let cursorMoved: (Int?) -> Void
    /// Keys while suggestions are open; nil if there are none.
    let handleKey: ((ComposeKey) -> Void)?
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> ComposeTextView {
        let view = ComposeTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = Self.font(context.environment.textSize)
        view.textColor = .labelColor
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.setAccessibilityLabel(String(localized: "Text of the post"))
        view.string = text
        view.setSelectedRange(NSRange(location: startsAtTop ? 0 : (text as NSString).length, length: 0))
        inserter.view = view
        return view
    }

    func updateNSView(_ view: ComposeTextView, context: Context) {
        context.coordinator.parent = self
        view.addPictures = addPictures
        view.isEditable = isEnabled
        let font = Self.font(context.environment.textSize)
        if view.font != font { view.font = font }
        // Replacing text while an accent or a Japanese word is being composed would destroy it.
        if view.string != text, !view.hasMarkedText() {
            context.coordinator.isUpdating = true
            // As if typed, so it can be undone and keeps its font.
            if isEnabled { view.insertText(text, replacementRange: NSRange(location: 0, length: (view.string as NSString).length)) } else { view.string = text }
            context.coordinator.isUpdating = false
        }
        guard let layout = view.layoutManager else { return }
        let all = NSRange(location: 0, length: (view.string as NSString).length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        for mark in marks where NSMaxRange(mark) <= all.length {
            layout.addTemporaryAttribute(.foregroundColor, value: NSColor.controlAccentColor, forCharacterRange: mark)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposeTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let shown = (nsView.string.isEmpty ? " " : nsView.string) + (nsView.string.hasSuffix("\n") ? " " : "")
        let area = NSAttributedString(string: shown, attributes: [.font: Self.font(context.environment.textSize)])
            .boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: width, height: max(44, ceil(area.height) + 4))
    }

    /// A little larger than the finished post.
    static func font(_ textSize: Double) -> NSFont { .systemFont(ofSize: textSize + 2) }

    static func swiftUIFont(_ textSize: Double) -> Font { Font(font(textSize) as CTFont) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PostTextEditor
        /// Views must not change state while they are being updated.
        var isUpdating = false
        init(_ parent: PostTextEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard !isUpdating else { return }
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isUpdating, let view = notification.object as? NSTextView else { return }
            let range = view.selectedRange()
            parent.cursorMoved(range.length == 0 && !view.hasMarkedText() ? range.location : nil)
        }
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText(), let handle = parent.handleKey else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): handle(.next)
            case #selector(NSResponder.moveUp(_:)): handle(.previous)
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): handle(.accept)
            default: return false
            }
            return true
        }
    }
}

final class ComposeTextView: NSTextView {
    var addPictures: ([Data]) -> Void = { _ in }

    /// Dropped files belong to the window, which attaches them; here they would become a path in the text.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }

    private static let pictureTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier)]
    private static let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]

    private var holdsPicture: Bool {
        let board = NSPasteboard.general
        if board.canReadObject(forClasses: [NSURL.self], options: Self.fileOptions) { return true }
        // Text copied from a document can carry a picture of itself.
        return board.availableType(from: [.string]) == nil && board.availableType(from: Self.pictureTypes) != nil
    }

    override func paste(_ sender: Any?) {
        guard holdsPicture else { return pasteAsPlainText(sender) }
        let board = NSPasteboard.general
        let files = board.readObjects(forClasses: [NSURL.self], options: Self.fileOptions) as? [URL] ?? []
        if !files.isEmpty { addPictures(files.map { (try? Data(contentsOf: $0)) ?? Data() }) }
        else if let type = board.availableType(from: Self.pictureTypes), let data = board.data(forType: type) { addPictures([data]) }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, holdsPicture { return true }
        return super.validateUserInterfaceItem(item)
    }
}
#endif
