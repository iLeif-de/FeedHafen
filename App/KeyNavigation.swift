import SocialCore
import SwiftUI

extension UnitPoint {
    /// For scrolling to a row. The usual `.top` also centers it, which on the iPad shifts the list sideways beside the sidebar.
    static let rowTop = UnitPoint.topLeading
}

extension View {
    /// Lets the keys move through the rows of this list (A28).
    func takesKeys(as column: KeyNavigator.Column, _ rows: KeyNavigator.Rows) -> some View { modifier(KeyRows(column: column, rows: rows)) }

    /// Shows where the keys are.
    /// - Parameter post: the post of the row. A tap on it does not stop reading it aloud (A32).
    func keyMark(_ id: String, in column: KeyNavigator.Column, post: Post.ID? = nil) -> some View { modifier(KeyMark(id: id, column: column)).background { if let post { SpokenArea(post: post) } } }

    /// Something in a marked row that Tab reaches and Return opens. Only on the right; in the list there would be too many.
    /// - Parameter says: what is read aloud there (A32).
    func keyPart(_ part: KeyNavigator.Part, says: @escaping @MainActor () -> [SpokenPiece], open: @escaping @MainActor () -> Void) -> some View { modifier(KeyPart(part: part, says: says, open: open)) }

    /// Listens to the keys, once per window. Letters belong to text fields first.
    func listensToKeys() -> some View { modifier(KeyListener()) }

    /// Notices touches and clicks anywhere in the window, once per window.
    func listensToTouches() -> some View { modifier(TouchListener()) }
}

/// The row on the right that a part belongs to.
extension EnvironmentValues {
    @Entry var keyRow: String?
}

private struct KeyPlace: Hashable { let row: String, part: KeyNavigator.Part }

private struct KeyRows: ViewModifier {
    @Environment(KeyNavigator.self) private var keys: KeyNavigator?
    let column: KeyNavigator.Column
    let rows: KeyNavigator.Rows
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: keys?.part) { reveal(proxy) }
        }
            .background { TouchArea(place: .column(column)) }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.15) { keys?.saw($0, in: column, owner: owner) }
            .onAppear { keys?.register(rows, as: column, owner: owner) }
            .onDisappear { keys?.unregister(column, owner: owner) }
    }

    /// Only as far as needed, so the post does not jump with every Tab.
    private func reveal(_ proxy: ScrollViewProxy) {
        guard column == .page, let row = keys?.markedOnPage, var part = keys?.part else { return }
        if case .link = part { part = .link(0) } // all links are in the same text
        proxy.scrollTo(KeyPlace(row: row, part: part))
    }
}

private struct KeyMark: ViewModifier {
    @Environment(KeyNavigator.self) private var keys: KeyNavigator?
    let id: String
    let column: KeyNavigator.Column

    func body(content: Content) -> some View {
        let isMarked = keys?.isMarked(id, in: column) == true
        content
            .overlay { if isMarked { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2).padding(3).allowsHitTesting(false) } }
            .accessibilityAddTraits(isMarked ? .isSelected : [])
            .environment(\.keyRow, column == .page ? id : nil)
    }
}

/// Marks the row of the post that is being read aloud.
private struct SpokenArea: View {
    @Environment(Speaker.self) private var speaker: Speaker?
    let post: Post.ID

    var body: some View { if speaker?.postID == post { TouchArea(place: .spokenPost) } }
}

private struct KeyPart: ViewModifier {
    @Environment(KeyNavigator.self) private var keys: KeyNavigator?
    @Environment(\.keyRow) private var row
    let part: KeyNavigator.Part
    let says: @MainActor () -> [SpokenPiece]
    let open: @MainActor () -> Void

    func body(content: Content) -> some View {
        if let row, let keys {
            content
                .overlay { if keys.isMarked(part, of: row) { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3).padding(-4).allowsHitTesting(false) } }
                .id(KeyPlace(row: row, part: part))
                .modifier(KeyOffer(parts: [part], row: row, keys: keys, says: { _ in says() }) { _ in open() })
        } else { content }
    }
}

/// Tells the navigator what is there as long as it is there.
private struct KeyOffer: ViewModifier {
    let parts: [KeyNavigator.Part]
    let row: String
    let keys: KeyNavigator
    let says: @MainActor (KeyNavigator.Part) -> [SpokenPiece]
    let open: @MainActor (KeyNavigator.Part) -> Void
    @State private var owner = UUID()
    @State private var latest = Latest()

    /// What a part does may depend on values that change while it is shown.
    @MainActor private final class Latest {
        var says: @MainActor (KeyNavigator.Part) -> [SpokenPiece] = { _ in [] }
        var open: @MainActor (KeyNavigator.Part) -> Void = { _ in }
    }

    func body(content: Content) -> some View {
        (latest.says, latest.open) = (says, open)
        return content
            .onAppear { offer(parts) }
            .onChange(of: parts) { old, new in
                for part in old { keys.withdraw(part, of: row, owner: owner) }
                offer(new)
            }
            .onDisappear { for part in parts { keys.withdraw(part, of: row, owner: owner) } }
    }

    private func offer(_ parts: [KeyNavigator.Part]) {
        for part in parts { keys.offer(part, of: row, owner: owner, says: { [latest] in latest.says(part) }) { [latest] in latest.open(part) } }
    }
}

/// Text of a post. Tab reaches its links one by one; the current one is colored, as a frame could not follow it around a line end.
struct LinkedText: View {
    @Environment(KeyNavigator.self) private var keys: KeyNavigator?
    @Environment(\.keyRow) private var row
    @Environment(\.openURL) private var openURL
    let text: AttributedString
    /// Single words can be selected (A16).
    var isOpened = false

    var body: some View {
        if let row, let keys {
            let links = text.runs[\.link].compactMap { link, range in link.map { (url: $0, range: range) } }
            shown(marked(links.map(\.range), row, keys))
                .id(KeyPlace(row: row, part: .link(0)))
                .modifier(KeyOffer(parts: links.indices.map { .link($0) }, row: row, keys: keys, says: { part in
                    guard case .link(let index) = part, links.indices.contains(index) else { return [] }
                    return AttributedString(text[links[index].range]).spoken(.app, stated: Speaker.appLanguage)
                }) { part in
                    if case .link(let index) = part, links.indices.contains(index) { openURL(links[index].url) }
                })
        } else { shown(text) }
    }

    @ViewBuilder private func shown(_ text: AttributedString) -> some View {
        if isOpened { SelectableText(text: text) } else { Text(text).passesRowTap() }
    }

    private func marked(_ links: [Range<AttributedString.Index>], _ row: String, _ keys: KeyNavigator) -> AttributedString {
        guard case .link(let index)? = keys.part, links.indices.contains(index), keys.isMarked(.link(index), of: row) else { return text }
        var text = text
        text[links[index]].backgroundColor = Color.accentColor.opacity(0.3)
        return text
    }
}

/// The keys continue where the window was touched, and leaving the post that is read aloud ends the reading (A28, A32).
private struct TouchListener: ViewModifier {
    @Environment(KeyNavigator.self) private var keys
    @Environment(Detail.self) private var detail
    @Environment(Speaker.self) private var speaker

    func body(content: Content) -> some View {
        content
            .background { TouchWatcher(keys: keys, touched: touched) }
            .onChange(of: detail.page) {
                if case .conversation(let model)? = detail.page, model.target.post.id == speaker.postID { return }
                speaker.stop()
            }
    }

    private func touched(_ places: Set<TouchArea.Place>) {
        var isInColumn = false
        for case .column(let column) in places { isInColumn = true; keys.clicked(column) }
        // A post may reach below a toolbar; a button there is not the post.
        if !isInColumn || !places.contains(.spokenPost) { speaker.stop() }
    }
}

private struct KeyListener: ViewModifier {
    @Environment(Navigation.self) private var navigation
    @Environment(KeyNavigator.self) private var keys
    @Environment(Detail.self) private var detail
    @Environment(Speaker.self) private var speaker

    /// Reads what has the focus, or stops (A32).
    private func read() -> Bool {
        if speaker.stop() { return true }
        return keys.focus.map { speaker.toggle($0.pieces, $0.post) } ?? false
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: detail.page) { keys.pageChanged() }
            .onAppear { keys.stopReading = { [speaker] in speaker.stop() } }
            .background { PostKeys(keys: keys).opacity(0).accessibilityHidden(true) }
            #if os(macOS)
            .background { KeyMonitor(keys: keys, detail: detail, read: read) }
            #else
            .background {
                SystemKeys(keys: keys) { action in
                    switch action {
                    case .move(let move): keys.press(move)
                    case .search: (navigation.wantsToType, navigation.request) = (true, .search)
                    case .back: detail.goBack()
                    case .read: _ = read()
                    }
                }
            }
            #endif
    }
}

#if os(iOS)
/// The iPad gives keys to whatever was touched last, and keeps Tab, Return, Escape and the arrows for its own focus.
/// So this view takes them as long as nobody writes and no dialog or menu is open.
struct SystemKeys: UIViewRepresentable {
    let keys: KeyNavigator
    let perform: (Action) -> Void

    enum Action { case move(KeyNavigator.Move), search, back, read }

    func makeUIView(context: Context) -> Responder { Responder(keys: keys, perform: perform) }
    func updateUIView(_ view: Responder, context: Context) { view.perform = perform }

    final class Responder: UIView {
        private let keys: KeyNavigator
        fileprivate(set) var perform: (Action) -> Void
        private var watch: Task<Void, Never>?

        init(keys: KeyNavigator, perform: @escaping (Action) -> Void) {
            (self.keys, self.perform) = (keys, perform)
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watch = nil
            if window != nil { wait() }
        }

        // MARK: Having the keys

        override var canBecomeFirstResponder: Bool { true }

        override func resignFirstResponder() -> Bool {
            defer { wait() }
            return super.resignFirstResponder()
        }

        /// Nothing tells when a menu or dialog is gone or a text is no longer selected, so it is asked until the keys are back.
        private func wait() {
            guard watch == nil else { return }
            watch = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard let self, let window = self.window else { return }
                    if self.isFirstResponder { break }
                    if window.isKeyWindow, !self.isBlocked, !(Self.firstResponder is any UITextInput) { self.becomeFirstResponder() }
                }
                self?.watch = nil
            }
        }

        private static var firstResponder: UIResponder? {
            found = nil
            UIApplication.shared.sendAction(#selector(UIResponder.noteFirstResponder), to: nil, from: nil, for: nil)
            return found
        }
        fileprivate static weak var found: UIResponder?

        private var isBlocked: Bool { window?.showsDialogOrMenu != false }

        // MARK: What they do

        override var keyCommands: [UIKeyCommand]? { isBlocked ? [] : Self.commands }

        fileprivate static let commands: [UIKeyCommand] = {
            let plain = ["\t", "\r", " ", "h", "j", "k", "l", "v", UIKeyCommand.inputEscape, UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow]
            let all = plain.map { ($0, UIKeyModifierFlags()) } + [("\t", .shift), ("f", .command), (UIKeyCommand.inputLeftArrow, .command)]
            return all.map { input, modifiers in
                let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: #selector(UIResponder.pressedNavigationKey))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }()

        fileprivate func press(_ command: UIKeyCommand) {
            let action: Action? = switch (command.input, command.modifierFlags) {
            case ("f", .command): .search
            case (UIKeyCommand.inputLeftArrow, .command): .back
            case ("\t", .shift): .move(.previous)
            case ("\t", _): .move(.next)
            case ("\r", _): .move(.open)
            case (" ", _): .move(.show)
            case (UIKeyCommand.inputEscape, _): .move(.escape)
            case ("h", _), (UIKeyCommand.inputLeftArrow, _): .move(.left)
            case ("j", _), (UIKeyCommand.inputDownArrow, _): .move(.down)
            case ("k", _), (UIKeyCommand.inputUpArrow, _): .move(.up)
            case ("l", _), (UIKeyCommand.inputRightArrow, _): .move(.right)
            case ("v", _): .read
            default: nil
            }
            if let action { perform(action) }
        }
    }
}

extension UIResponder {
    @objc fileprivate func noteFirstResponder() { SystemKeys.Responder.found = self }
    /// Reached from the text of a post as well, where a selection holds the keys.
    @objc fileprivate func pressedNavigationKey(_ command: UIKeyCommand) {
        guard let view = self as? UIView, let keys = view.window?.navigationKeys else { return }
        keys.press(command)
    }
}

extension UIWindow {
    /// It needs keys and touches itself.
    fileprivate var showsDialogOrMenu: Bool {
        func presents(_ controller: UIViewController?) -> Bool { controller.map { $0.presentedViewController != nil || $0.children.contains(where: presents) } ?? false }
        return presents(rootViewController) || subviews.contains { String(describing: type(of: $0)).contains("ContextMenu") }
    }

    fileprivate var navigationKeys: SystemKeys.Responder? {
        func find(_ view: UIView) -> SystemKeys.Responder? { view as? SystemKeys.Responder ?? view.subviews.lazy.compactMap(find).first }
        return find(self)
    }
}

/// Text to read and select, not to write in. The keys go on working while something is selected.
final class ReadingTextView: UITextView {
    override var keyCommands: [UIKeyCommand]? { (super.keyCommands ?? []) + (window?.navigationKeys?.keyCommands ?? []) }
}

/// Tells where the window is touched.
private struct TouchWatcher: UIViewRepresentable {
    let keys: KeyNavigator
    let touched: (Set<TouchArea.Place>) -> Void

    func makeUIView(context: Context) -> WatcherView { WatcherView(keys: keys, touched: touched) }
    func updateUIView(_ view: WatcherView, context: Context) { view.touched = touched }

    final class WatcherView: UIView {
        private let keys: KeyNavigator
        fileprivate var touched: (Set<TouchArea.Place>) -> Void
        private var watch: TouchWatch?

        init(keys: KeyNavigator, touched: @escaping (Set<TouchArea.Place>) -> Void) {
            (self.keys, self.touched) = (keys, touched)
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let watch { watch.view?.removeGestureRecognizer(watch) }
            watch = nil
            guard let window else { return }
            let new = TouchWatch()
            new.isBlocked = { [weak self] in self?.window?.showsDialogOrMenu != false }
            new.touched = { [weak self] point in
                guard let self else { return }
                touched(TouchArea.places(at: point, in: self.window, sidebarIsVisible: keys.sidebarIsVisible()))
            }
            window.addGestureRecognizer(new)
            watch = new
        }
    }
}

/// Only looks on: it never recognizes anything, so every touch goes where it was meant to, also to buttons.
private final class TouchWatch: UIGestureRecognizer {
    var isBlocked: () -> Bool = { true }
    var touched: (CGPoint) -> Void = { _ in }
    private var start: CGPoint?

    init() {
        super.init(target: nil, action: nil)
        (cancelsTouchesInView, delaysTouchesEnded) = (false, false)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    override func reset() { start = nil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // A touch that chooses from a menu or closes it is none on the columns.
        guard start == nil, touches.count == 1, let touch = touches.first, !isBlocked() else { return state = .failed }
        start = touch.location(in: nil)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        // Scrolling is no tap. A long press may have opened a menu.
        if let start, let end = touches.first?.location(in: nil), hypot(end.x - start.x, end.y - start.y) < 10, !isBlocked() { touched(end) }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
}

/// Lies behind something and tells whether a touch went there.
struct TouchArea: UIViewRepresentable {
    enum Place: Hashable { case column(KeyNavigator.Column), spokenPost }
    let place: Place

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        Self.areas.removeAll { $0.area.view == nil }
        Self.areas.append((place, Weak(view)))
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}

    /// - Parameter sidebarIsVisible: upright it lies above the others.
    static func places(at point: CGPoint, in window: UIWindow?, sidebarIsVisible: Bool) -> Set<Place> {
        let hit = Set(areas.filter { _, area in
            guard let view = area.view, let window, view.window === window else { return false }
            return view.convert(view.bounds, to: nil).contains(point)
        }.map(\.place))
        return sidebarIsVisible && hit.contains(.column(.sidebar)) ? [.column(.sidebar)] : hit.subtracting([.column(.sidebar)])
    }

    private static var areas: [(place: Place, area: Weak)] = []
    private final class Weak {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }
}
#endif

#if os(macOS)
/// SwiftUI only passes keys to a view with focus, and here none has it. So the window is asked directly.
private struct KeyMonitor: NSViewRepresentable {
    let keys: KeyNavigator
    let detail: Detail
    let read: () -> Bool

    func makeNSView(context: Context) -> MonitorView { MonitorView(keys: keys, detail: detail, read: read) }
    func updateNSView(_ view: MonitorView, context: Context) {}

    final class MonitorView: NSView {
        private let keys: KeyNavigator
        private let detail: Detail
        private let read: () -> Bool
        private var monitor: Any?

        init(keys: KeyNavigator, detail: Detail, read: @escaping () -> Bool) {
            (self.keys, self.detail, self.read) = (keys, detail, read)
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handles(event) == true } ? nil : event
            }
            // The system would start in the sidebar.
            DispatchQueue.main.async { window.makeFirstResponder(nil) }
        }

        private func handles(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil else { return false }
            if let text = window.firstResponder as? NSTextView, text.isEditable {
                // The only field of this window is the search. An unfinished character keeps its keys.
                guard !text.hasMarkedText(), event.keyCode == Self.tab || event.keyCode == Self.escape, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
                window.makeFirstResponder(nil)
                keys.leaveField()
                return true
            }
            switch event.modifierFlags.intersection([.command, .option, .control, .shift]) {
            case .command:
                guard event.specialKey == .leftArrow, detail.canGoBack else { return false }
                detail.goBack()
                return true
            case .shift:
                guard event.keyCode == Self.tab else { return false }
                return keys.press(.previous)
            case []:
                let move: KeyNavigator.Move
                switch (event.specialKey, event.charactersIgnoringModifiers?.lowercased()) {
                case _ where event.keyCode == Self.tab: move = .next
                case _ where event.keyCode == Self.escape: move = .escape
                case (.carriageReturn?, _), (.enter?, _): move = .open
                case (_, " "): move = .show
                case (.upArrow?, _): move = .up
                case (.downArrow?, _): move = .down
                case (.leftArrow?, _): move = .left
                case (.rightArrow?, _): move = .right
                case (_, "h"): move = .left
                case (_, "j"): move = .down
                case (_, "k"): move = .up
                case (_, "l"): move = .right
                case (_, "v"): return event.isARepeat || read()
                default: return false
                }
                // After a click, the sidebar would take the arrows for itself.
                if window.firstResponder is NSTableView { window.makeFirstResponder(nil) }
                return keys.press(move)
            default: return false
            }
        }

        private static let tab: UInt16 = 48, escape: UInt16 = 53
    }
}

/// Tells where the window is clicked.
private struct TouchWatcher: NSViewRepresentable {
    let keys: KeyNavigator
    let touched: (Set<TouchArea.Place>) -> Void

    func makeNSView(context: Context) -> WatcherView { WatcherView(touched: touched) }
    func updateNSView(_ view: WatcherView, context: Context) { view.touched = touched }

    final class WatcherView: NSView {
        fileprivate var touched: (Set<TouchArea.Place>) -> Void
        private var monitor: Any?

        init(touched: @escaping (Set<TouchArea.Place>) -> Void) {
            self.touched = touched
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated { self?.look(at: event) }
                return event
            }
        }

        /// Moving the window or a scroll bar is no click on something.
        private func look(at event: NSEvent) {
            guard let window, event.window === window, window.attachedSheet == nil, window.contentLayoutRect.contains(event.locationInWindow),
                  !(window.contentView?.superview?.hitTest(event.locationInWindow) is NSScroller) else { return }
            touched(TouchArea.places(at: event))
        }
    }
}

/// Lies behind something and tells whether a click went there.
struct TouchArea: NSViewRepresentable {
    enum Place: Hashable { case column(KeyNavigator.Column), spokenPost }
    let place: Place

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Self.areas.removeAll { $0.area.view == nil }
        Self.areas.append((place, Weak(view)))
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}

    static func places(at event: NSEvent) -> Set<Place> {
        let hit = Set(areas.filter { _, area in
            guard let view = area.view, view.window === event.window, !view.isHiddenOrHasHiddenAncestor else { return false }
            return view.visibleRect.contains(view.convert(event.locationInWindow, from: nil))
        }.map(\.place))
        // The list reaches below it.
        return hit.contains(.column(.sidebar)) ? [.column(.sidebar)] : hit
    }

    private static var areas: [(place: Place, area: Weak)] = []
    private final class Weak {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }
}
#endif

// MARK: Is the sidebar there?

/// Sits in the sidebar and tells whether that column is on screen. SwiftUI does not say so as long as nobody has chosen the columns.
#if os(macOS)
struct SidebarProbe: NSViewRepresentable {
    let keys: KeyNavigator

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        keys.sidebarIsVisible = { [weak view] in
            guard let view, view.window != nil else { return false }
            return !view.isHiddenOrHasHiddenAncestor && !view.visibleRect.isEmpty
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#else
struct SidebarProbe: UIViewRepresentable {
    let keys: KeyNavigator

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        keys.sidebarIsVisible = { [weak view] in
            var next: UIResponder? = view
            while let now = next {
                if let split = now as? UISplitViewController { return [.twoBesideSecondary, .twoOverSecondary, .twoDisplaceSecondary].contains(split.displayMode) }
                next = now.next
            }
            return false
        }
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
#endif
