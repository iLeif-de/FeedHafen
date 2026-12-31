import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
#else
import Photos
import UIKit
typealias PlatformFont = UIFont
#endif

// Everything small that Mac and iPhone or iPad do differently (D-021).

@MainActor func copyToClipboard(_ text: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #else
    UIPasteboard.general.string = text
    #endif
}

/// False if the data is no picture.
@MainActor func copyPicture(_ data: Data) -> Bool {
    #if os(macOS)
    guard let image = NSImage(data: data) else { return false }
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.writeObjects([image])
    #else
    guard let image = UIImage(data: data) else { return false }
    UIPasteboard.general.image = image
    return true
    #endif
}

/// Mac: where the user wants it. iPhone and iPad: in the photo library.
@MainActor func savePicture(_ data: Data, name: String) async throws {
    #if os(macOS)
    let panel = NSSavePanel()
    let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) } ?? .image
    panel.allowedContentTypes = [type]
    panel.nameFieldStringValue = name
    guard panel.runModal() == .OK, let place = panel.url else { return }
    try data.write(to: place, options: .atomic)
    #else
    // Not inside a main actor closure: the library calls back on its own queue.
    try await addToPhotos(data)
    #endif
}

#if os(iOS)
private nonisolated func addToPhotos(_ data: Data) async throws {
    try await PHPhotoLibrary.shared().performChanges {
        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
    }
}
#endif

extension View {
    /// For servers and handles: no capital letters and no corrections.
    func addressEntry() -> some View {
        #if os(iOS)
        autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
        #else
        autocorrectionDisabled()
        #endif
    }

    /// Fixed size of a window or sheet on the Mac; elsewhere the system decides.
    func windowSize(width: CGFloat, height: CGFloat? = nil) -> some View {
        #if os(macOS)
        frame(width: width, height: height)
        #else
        self
        #endif
    }

    /// Room for a click, or for a finger.
    func tapArea() -> some View {
        #if os(macOS)
        padding(.vertical, 4).contentShape(.rect)
        #else
        frame(minWidth: 40, minHeight: 40, alignment: .leading).contentShape(.rect)
        #endif
    }

    /// Title of a column or page. On the Mac it would rename the window.
    func pageTitle(_ title: Text) -> some View {
        #if os(iOS)
        navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// What a tap on the row around a post does.
    @Entry fileprivate var rowTap: RowTap?
}

private struct RowTap { let action: @MainActor () -> Void }

extension View {
    /// A tap anywhere on the row, unless something inside it reacts.
    func onRowTap(perform action: @escaping @MainActor () -> Void) -> some View {
        environment(\.rowTap, RowTap(action: action)).contentShape(.rect).onTapGesture(perform: action)
    }

    /// For text in a row. iOS prefers a button nearby to the row behind the finger,
    /// so a tap on the text would open the profile above or the picture below it.
    func passesRowTap() -> some View { modifier(RowTapArea()) }
}

private struct RowTapArea: ViewModifier {
    @Environment(\.rowTap) private var action
    func body(content: Content) -> some View {
        #if os(iOS)
        if let action { content.contentShape(.rect).onTapGesture(perform: action.action) } else { content }
        #else
        content
        #endif
    }
}
