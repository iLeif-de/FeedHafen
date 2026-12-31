import SwiftUI

/// Text of the opened post in which single words can be selected and copied (A16).
/// On iPhone and iPad `textSelection` only offers the whole text, so a text view of the system shows it.
struct SelectableText: View {
    let text: AttributedString
    var body: some View {
        #if os(iOS)
        SelectableTextView(text: text)
        #else
        Text(text).textSelection(.enabled)
        #endif
    }
}

#if os(iOS)
private struct SelectableTextView: UIViewRepresentable {
    let text: AttributedString

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = ReadingTextView()
        view.delegate = context.coordinator
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.openURL = context.environment.openURL
        let shown = Coordinator.Shown(text: text, size: context.environment.textSize)
        guard context.coordinator.shown != shown else { return } // setting it again would lose the selection
        context.coordinator.shown = shown
        view.attributedText = Self.styled(shown)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: ceil(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }

    private static func styled(_ shown: Coordinator.Shown) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in shown.text.runs {
            let intent = run.inlinePresentationIntent ?? []
            var traits: UIFontDescriptor.SymbolicTraits = []
            if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
            if intent.contains(.emphasized) { traits.insert(.traitItalic) }
            let base = intent.contains(.code) ? UIFont.monospacedSystemFont(ofSize: shown.size, weight: .regular) : .systemFont(ofSize: shown.size)
            var attributes: [NSAttributedString.Key: Any] = [
                .font: base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(traits)).map { UIFont(descriptor: $0, size: shown.size) } ?? base,
                .foregroundColor: UIColor.label,
            ]
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            if let color = run.swiftUI.backgroundColor { attributes[.backgroundColor] = UIColor(color) } // where the keys are
            result.append(NSAttributedString(string: String(shown.text[run.range].characters), attributes: attributes))
        }
        return result
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        struct Shown: Equatable { let text: AttributedString, size: Double }
        var shown: Shown?
        var openURL: OpenURLAction?

        /// Links and hashtags go the same way as in every other text.
        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content, let openURL else { return defaultAction }
            return UIAction { _ in openURL(url) }
        }
    }
}
#endif
