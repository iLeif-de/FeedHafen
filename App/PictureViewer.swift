import AVKit
import SocialCore
import SwiftUI
import UniformTypeIdentifiers

/// The media of one post, and which of them was chosen.
struct PictureShow: Codable, Hashable, Identifiable {
    let media: [Media]
    let start: Int
    let original: URL?
    var id: Self { self }
}

/// Pictures and videos in large (A22): a window on the Mac, the whole screen on iPhone and iPad.
struct PictureViewer: View {
    static let windowID = "pictures"

    let show: PictureShow
    @State private var index: Int
    @State private var isShowingText = false
    /// Shared as files, so other apps and Shortcuts get the picture itself.
    @State private var files: [Int: URL] = [:]
    #if os(iOS)
    @Environment(\.dismiss) private var dismiss
    #endif

    init(show: PictureShow) {
        self.show = show
        _index = State(initialValue: show.start)
    }

    private var item: Media { show.media[index] }

    var body: some View {
        #if os(macOS)
        page(index).id(index)
            .background(.black)
            .toolbar { tools }
            .navigationTitle(position)
            .frame(minWidth: 480, minHeight: 360)
        #else
        NavigationStack {
            TabView(selection: $index) {
                ForEach(show.media.indices, id: \.self) { page($0).tag($0) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(.black)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done", systemImage: "xmark") { dismiss() } }
                tools
            }
            .navigationTitle(position).navigationBarTitleDisplayMode(.inline)
        }
        .environment(\.colorScheme, .dark)
        #endif
    }

    private var position: Text {
        show.media.count > 1 ? Text("\(index + 1) of \(show.media.count)") : Text(verbatim: "")
    }

    private func page(_ index: Int) -> some View {
        MediaPage(item: show.media[index], original: show.original, isShown: index == self.index) { files[index] = $0 }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        #if os(macOS)
        if show.media.count > 1 {
            ToolbarItemGroup(placement: .navigation) {
                Button("Previous Picture", systemImage: "chevron.backward") { index -= 1 }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(index == 0)
                Button("Next Picture", systemImage: "chevron.forward") { index += 1 }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(index == show.media.count - 1)
            }
        }
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            if let text = item.altText {
                Button { isShowingText = true } label: { Text(verbatim: "ALT").bold() }
                    .help("Show Image Description")
                    .accessibilityLabel("Show Image Description")
                    .popover(isPresented: $isShowingText) {
                        ScrollView { Text(verbatim: text).textSelection(.enabled).padding().frame(width: 300, alignment: .leading) }
                            .frame(maxHeight: 300)
                            .presentationCompactAdaptation(.popover)
                    }
            }
            if let file = files[index] {
                ShareLink(item: file) { Label("Share with App…", systemImage: "square.and.arrow.up") }
            } else if item.kind != .image, let url = show.original ?? item.url {
                ShareWithApp(url: url)
            }
            Menu("More", systemImage: "ellipsis") { PictureCommands(item: item, original: show.original) }
        }
    }
}

private struct MediaPage: View {
    @Environment(AccountStore.self) private var accounts
    let item: Media
    let original: URL?
    let isShown: Bool
    let onFile: (URL) -> Void
    @State private var picture: CGImage?
    @State private var hasFailed = false

    var body: some View {
        if hasFailed {
            ContentUnavailableView {
                Label("This could not be loaded.", systemImage: "photo.badge.exclamationmark")
            } actions: {
                if let url = original ?? item.url { Button("Open Original") { openInBrowser(url) } }
            }
            .environment(\.colorScheme, .dark)
        } else if item.kind == .image || item.kind == .unknown {
            Group {
                if let picture { ZoomablePicture(picture: picture) } else { ProgressView().environment(\.colorScheme, .dark) }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(item.altText.map { Text(verbatim: $0) } ?? Text("Image without description"))
            .task {
                guard picture == nil else { return }
                do {
                    let (image, file) = try await PictureFile.open(try await accounts.picture(item), name: item.url?.deletingPathExtension().lastPathComponent)
                    picture = image
                    if let file { onFile(file) }
                } catch { if !Task.isCancelled { hasFailed = true } }
            }
        } else if let url = item.url {
            FilmView(url: url, loops: item.kind == .animation, isShown: isShown) { hasFailed = true }
                .accessibilityLabel(item.altText.map { Text(verbatim: $0) } ?? Text("Video"))
        } else {
            Color.clear.onAppear { hasFailed = true }
        }
    }
}

/// Opened pictures, kept as files for the share menu until the next launch.
enum PictureFile {
    /// What the system can decode; "any picture" would offer SVG, too.
    nonisolated static let readableTypes = (CGImageSourceCopyTypeIdentifiers() as? [String] ?? []).compactMap { UTType($0) }.filter { $0.conforms(to: .image) }

    private nonisolated static var folder: URL { .temporaryDirectory.appending(path: "pictures") }

    nonisolated static func removeAll() { try? FileManager.default.removeItem(at: folder) }

    /// Reading and decoding a large photo would stall the window.
    @concurrent nonisolated static func open(_ data: Data, name: String?) async throws -> (CGImage, URL?) {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw AccountError.pictureUnavailable }
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) } ?? .jpeg
        let place = folder.appending(path: UUID().uuidString)
        // The name comes from a server.
        let safe = String((name ?? "").filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }.prefix(60))
        let file = place.appending(path: safe.isEmpty ? "picture" : safe).appendingPathExtension(for: type)
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try data.write(to: file)
            return (image, file)
        } catch { return (image, nil) } // it can still be looked at
    }
}

private struct ZoomablePicture: View {
    let picture: CGImage
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        GeometryReader { area in
            let width = Double(picture.width), height = Double(picture.height)
            // Small pictures are not blown up more than twice.
            let fit = min(area.size.width / width, area.size.height / height, 2)
            let scale = fit * min(max(zoom * pinch, 1), 8)
            ScrollView([.horizontal, .vertical]) {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                    .frame(width: width * scale, height: height * scale)
                    .frame(minWidth: area.size.width, minHeight: area.size.height)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5 } }
            }
            .defaultScrollAnchor(.center)
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            .scrollIndicators(zoom > 1 ? .automatic : .hidden)
            .simultaneousGesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { zoom = min(max(zoom * $0.magnification, 1), 8) })
        }
    }
}

private struct FilmView: View {
    let url: URL
    /// Moving pictures without sound repeat, videos do not.
    let loops: Bool
    let isShown: Bool
    let onFailure: () -> Void
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                guard player.items().isEmpty else { return }
                let item = AVPlayerItem(url: url)
                if loops { looper = AVPlayerLooper(player: player, templateItem: item) } else { player.insert(item, after: nil) }
                #if os(iOS)
                // A video that was asked for is heard in silent mode, too.
                if !loops { try? AVAudioSession.sharedInstance().setCategory(.playback) }
                #endif
                if isShown { player.play() }
            }
            .onChange(of: isShown) { isShown ? player.play() : player.pause() }
            .onDisappear { player.pause() }
            .onReceive(player.publisher(for: \.currentItem?.status)) { if $0 == .failed { onFailure() } }
    }
}
