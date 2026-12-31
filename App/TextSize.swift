import SwiftUI

/// Size of the text in posts; everything else grows with it (A15).
/// macOS ignores `dynamicTypeSize`, so the app scales its fonts itself, on iPhone and iPad as well.
enum TextSize {
    static let key = "textSize"
    #if os(macOS)
    /// Larger than the 13 points of the system.
    static let standard = 15.0
    static let range = 12.0...22.0
    #else
    /// What the user chose in the system settings.
    static let standard = min(max(Double(UIFont.preferredFont(forTextStyle: .body).pointSize.rounded()), range.lowerBound), range.upperBound)
    static let range = 13.0...30.0
    #endif
}

extension EnvironmentValues { @Entry var textSize = TextSize.standard }

/// The sizes macOS uses when the body text has 13 points.
enum TextRole: Double {
    case small = 10, callout = 12, body = 13, title3 = 15, title2 = 17
    func size(_ textSize: Double) -> Double { rawValue * textSize / Self.body.rawValue }
}

private struct ScaledFont: ViewModifier {
    @Environment(\.textSize) private var textSize
    let role: TextRole
    let weight: Font.Weight?
    func body(content: Content) -> some View { content.font(.system(size: role.size(textSize), weight: weight)) }
}

private struct AppTextSize: ViewModifier {
    @AppStorage(TextSize.key) private var textSize = TextSize.standard
    func body(content: Content) -> some View {
        content
            .environment(\.textSize, textSize)
            .font(.system(size: textSize))
    }
}

/// Buttons know only a few fixed sizes. Never around a toolbar: any fixed size squeezes its round buttons on the Mac.
private struct ScaledControls: ViewModifier {
    @Environment(\.textSize) private var textSize
    func body(content: Content) -> some View {
        #if os(macOS)
        content.controlSize(textSize >= 17 ? .large : .regular)
        #else
        content
        #endif
    }
}

extension View {
    /// iPhone and iPad draw a button as mere colored text; the Mac gives it a shape by itself.
    @ViewBuilder func buttonShapes() -> some View {
        #if os(iOS)
        buttonStyle(.bordered)
        #else
        self
        #endif
    }
    /// The same for the button that completes a dialog. On the Mac its keyboard shortcut makes it stand out.
    @ViewBuilder func mainButtonShape() -> some View {
        #if os(iOS)
        buttonStyle(.borderedProminent)
        #else
        self
        #endif
    }
    func scaledFont(_ role: TextRole, _ weight: Font.Weight? = nil) -> some View { modifier(ScaledFont(role: role, weight: weight)) }
    /// For the root of every window with a toolbar.
    func appTextSize() -> some View { modifier(AppTextSize()) }
    /// For sheets and parts with buttons, inside `appTextSize`.
    func scaledControls() -> some View { modifier(ScaledControls()) }
}

struct TextSizeCommands: Commands {
    @AppStorage(TextSize.key) private var textSize = TextSize.standard
    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Larger Text") { textSize = min(textSize + 1, TextSize.range.upperBound) }.keyboardShortcut("+").disabled(textSize >= TextSize.range.upperBound)
            Button("Smaller Text") { textSize = max(textSize - 1, TextSize.range.lowerBound) }.keyboardShortcut("-").disabled(textSize <= TextSize.range.lowerBound)
            Button("Standard Text Size") { textSize = TextSize.standard }.keyboardShortcut("0").disabled(textSize == TextSize.standard)
            Divider()
        }
    }
}
