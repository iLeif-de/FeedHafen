#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Lets the toolbar write at the cursor.
@MainActor final class TextInserter {
    fileprivate weak var view: ComposeTextView?

    /// Separates the insertion from the word before it.
    func insert(_ text: String) {
        guard let view else { return }
        view.becomeFirstResponder()
        let place = view.selectedRange.location
        let before = place > 0 && place <= (view.text as NSString).length ? (view.text as NSString).substring(with: NSRange(location: place - 1, length: 1)) : " "
        view.insertText(before.allSatisfy(\.isWhitespace) ? text : " " + text)
    }

    func replace(_ range: NSRange, with text: String) {
        guard let view, NSMaxRange(range) <= (view.text as NSString).length else { return }
        view.becomeFirstResponder()
        view.selectedRange = range
        view.insertText(text)
    }

    func focus() { view?.becomeFirstResponder() }
}

/// The text field of a draft on iPhone and iPad; see the Mac's `PostTextEditor`.
struct PostTextEditor: UIViewRepresentable {
    @Binding var text: String
    let marks: [NSRange]
    let inserter: TextInserter
    /// For drafts that already end with a link.
    let startsAtTop: Bool
    let addPictures: ([Data]) -> Void
    let cursorMoved: (Int?) -> Void
    /// Keys of a keyboard while suggestions are open; nil if there are none.
    let handleKey: ((ComposeKey) -> Void)?
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ComposeTextView {
        let view = ComposeTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false // grows inside the scrolling draft
        view.font = Self.font(context.environment.textSize)
        view.textColor = .label
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityLabel = String(localized: "Text of the post")
        view.accessibilityIdentifier = "draft"
        view.text = text
        view.selectedRange = NSRange(location: startsAtTop ? 0 : (text as NSString).length, length: 0)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        inserter.view = view
        return view
    }

    func updateUIView(_ view: ComposeTextView, context: Context) {
        context.coordinator.parent = self
        view.addPictures = addPictures
        view.handleKey = handleKey
        context.coordinator.isEnabled = isEnabled
        // Locking the field takes the keyboard away, and that asks the window, which is just being updated: it would never end.
        // So only afterwards, with what holds by then.
        if view.isEditable != isEnabled {
            Task { [weak view, coordinator = context.coordinator] in view?.isEditable = coordinator.isEnabled }
        }
        let font = Self.font(context.environment.textSize)
        // Changing text or colors while a word is being composed would destroy it.
        guard view.markedTextRange == nil else { return }
        if view.text != text {
            context.coordinator.isUpdating = true
            view.text = text
            context.coordinator.isUpdating = false
        }
        guard context.coordinator.shown != Coordinator.Shown(text: text, marks: marks, font: font) else { return }
        context.coordinator.shown = .init(text: text, marks: marks, font: font)
        let all = NSRange(location: 0, length: view.textStorage.length)
        view.textStorage.beginEditing()
        view.textStorage.setAttributes([.font: font, .foregroundColor: UIColor.label], range: all)
        for mark in marks where NSMaxRange(mark) <= all.length {
            view.textStorage.addAttribute(.foregroundColor, value: UIColor.tintColor, range: mark)
        }
        view.textStorage.endEditing()
        view.typingAttributes = [.font: font, .foregroundColor: UIColor.label]
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ComposeTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: max(44, ceil(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)))
    }

    /// A little larger than the finished post.
    static func font(_ textSize: Double) -> UIFont { .systemFont(ofSize: textSize + 1) }

    static func swiftUIFont(_ textSize: Double) -> Font { Font(font(textSize) as CTFont) }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        struct Shown: Equatable { let text: String, marks: [NSRange], font: UIFont }
        var parent: PostTextEditor
        var shown: Shown?
        /// Views must not change state while they are being updated.
        var isUpdating = false
        var isEnabled = true
        init(_ parent: PostTextEditor) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textViewDidChangeSelection(_ view: UITextView) {
            guard !isUpdating else { return }
            let range = view.selectedRange
            parent.cursorMoved(range.length == 0 && view.markedTextRange == nil ? range.location : nil)
        }
    }
}

final class ComposeTextView: UITextView {
    var addPictures: ([Data]) -> Void = { _ in }
    var handleKey: ((ComposeKey) -> Void)?
    private var hasAppeared = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasAppeared else { return }
        hasAppeared = true
        becomeFirstResponder()
    }

    private var holdsPicture: Bool { UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), isEditable, holdsPicture { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard holdsPicture else { return super.paste(sender) }
        let types = [UTType.png, .jpeg, .heic, .gif, .webP].map(\.identifier)
        let items = UIPasteboard.general.items.compactMap { item in types.lazy.compactMap { item[$0] as? Data }.first }
        addPictures(items.isEmpty ? (UIPasteboard.general.images ?? []).compactMap { $0.pngData() } : items)
    }

    /// Arrows, return and escape belong to the suggestions while they are open.
    override var keyCommands: [UIKeyCommand]? {
        guard handleKey != nil else { return super.keyCommands }
        return [UIKeyCommand.inputDownArrow, UIKeyCommand.inputUpArrow, "\r", "\t", UIKeyCommand.inputEscape].map {
            let command = UIKeyCommand(input: $0, modifierFlags: [], action: #selector(pressed))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func pressed(_ command: UIKeyCommand) {
        switch command.input {
        case UIKeyCommand.inputDownArrow: handleKey?(.next)
        case UIKeyCommand.inputUpArrow: handleKey?(.previous)
        case UIKeyCommand.inputEscape: handleKey?(.close)
        default: handleKey?(.accept)
        }
    }
}
#endif
