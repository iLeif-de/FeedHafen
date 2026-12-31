import AVFoundation
import SocialCore
import SwiftUI

/// Reads aloud with the voices of the system (A32).
@MainActor @Observable final class Speaker {
    private(set) var isSpeaking = false
    /// The post being read, so opening or touching it does not interrupt.
    private(set) var postID: Post.ID?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let listener = Listener()
    /// The end of an earlier reading may be reported when the next one has begun.
    @ObservationIgnored private var last: ObjectIdentifier?
    @ObservationIgnored private var opened: [Covered: Set<UUID>] = [:]

    /// Chosen voices by language, such as "de".
    var voices: [String: String] { didSet { UserDefaults.standard.set(voices, forKey: Self.voicesKey) } }
    var rate: Float { didSet { UserDefaults.standard.set(rate, forKey: Self.rateKey) } }
    static let rates: ClosedRange<Float> = 0.3...0.65
    static let usualRate = AVSpeechUtteranceDefaultSpeechRate
    private static let voicesKey = "speechVoices", rateKey = "speechRate"

    init() {
        voices = UserDefaults.standard.dictionary(forKey: Self.voicesKey) as? [String: String] ?? [:]
        rate = (UserDefaults.standard.object(forKey: Self.rateKey) as? NSNumber)?.floatValue ?? Self.usualRate
        synthesizer.delegate = listener
        listener.ended = { [weak self] in self?.ended($0) }
    }

    // MARK: Reading

    /// - Returns: false if there is nothing to read.
    @discardableResult
    func toggle(_ pieces: [SpokenPiece], _ post: Post? = nil) -> Bool {
        if stop() { return true }
        let all = pieces + (post?.spoken(.app, isOpen: isOpen) ?? [])
        guard !all.isEmpty else { return false }
        speak(all.map { utterance($0.text, voice($0.language ?? Self.appLanguage)) })
        postID = post?.id
        return true
    }

    /// - Returns: whether something was being read.
    @discardableResult
    func stop() -> Bool {
        guard isSpeaking else { return false }
        synthesizer.stopSpeaking(at: .immediate)
        finish()
        return true
    }

    /// Lets a voice be heard before it is chosen.
    func test(_ language: String) {
        stop()
        // The app only knows a sentence in its own languages.
        let sentence = Bundle.main.localizations.contains(language) ? Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)).map { String(localized: "This is how posts sound with this voice.", bundle: $0) } : nil
        speak([utterance(sentence ?? Locale(identifier: language).localizedString(forLanguageCode: language) ?? language, voice(language))])
    }

    private func utterance(_ text: String, _ voice: AVSpeechSynthesisVoice?) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = rate
        utterance.postUtteranceDelay = 0.15
        return utterance
    }

    private func speak(_ utterances: [AVSpeechUtterance]) {
        #if os(iOS)
        // Also with the ringer off, as somebody has asked for it. Music gets quieter meanwhile.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        last = utterances.last.map(ObjectIdentifier.init)
        isSpeaking = true
        for utterance in utterances { synthesizer.speak(utterance) }
    }

    private func ended(_ utterance: ObjectIdentifier) { if utterance == last { finish() } }

    private func finish() {
        (isSpeaking, postID, last) = (false, nil, nil)
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private final class Listener: NSObject, AVSpeechSynthesizerDelegate {
        @MainActor var ended: (@MainActor (ObjectIdentifier) -> Void)?
        nonisolated override init() { super.init() }
        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            let id = ObjectIdentifier(utterance)
            Task { @MainActor in ended?(id) }
        }
    }

    // MARK: Voices

    static var appLanguage: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// Without the joke voices.
    static func installed(_ language: String? = nil) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { !$0.voiceTraits.contains(.isNoveltyVoice) && (language == nil || SpokenLanguage.base($0.language) == language) }
    }

    private func voice(_ language: String) -> AVSpeechSynthesisVoice? {
        // A chosen voice may have been removed from the device.
        if let chosen = voices[SpokenLanguage.base(language)].flatMap(AVSpeechSynthesisVoice.init(identifier:)) { return chosen }
        let known = Array(Set(AVSpeechSynthesisVoice.speechVoices().map(\.language))).sorted()
        return SpokenLanguage.match(language, among: known, preferred: [AVSpeechSynthesisVoice.currentLanguageCode()] + Locale.preferredLanguages).flatMap(AVSpeechSynthesisVoice.init(language:))
    }

    // MARK: What is folded in

    private func isOpen(_ covered: Covered) -> Bool {
        if case .media = covered, UserDefaults.standard.bool(forKey: ReadingChoice.showsSensitiveMedia) { return true }
        return opened[covered] != nil
    }

    /// The same post may be on screen twice.
    fileprivate func note(_ covered: Covered, _ isOpen: Bool, owner: UUID) {
        if isOpen { opened[covered, default: []].insert(owner) } else {
            opened[covered]?.remove(owner)
            if opened[covered]?.isEmpty == true { opened[covered] = nil }
        }
    }
}

extension View {
    /// Folded parts of a post are only read aloud while they are open.
    func opens(_ covered: Covered, _ isOpen: Bool) -> some View { modifier(OpenedNote(covered: covered, isOpen: isOpen)) }
}

private struct OpenedNote: ViewModifier {
    @Environment(Speaker.self) private var speaker: Speaker?
    let covered: Covered
    let isOpen: Bool
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isOpen, initial: true) { speaker?.note(covered, isOpen, owner: owner) }
            .onDisappear { speaker?.note(covered, false, owner: owner) }
            .onAppear { speaker?.note(covered, isOpen, owner: owner) }
    }
}

/// Starts or stops, for menus.
struct ReadAloudCommand: View {
    @Environment(Speaker.self) private var speaker
    let start: @MainActor (Speaker) -> Void

    var body: some View {
        if speaker.isSpeaking {
            Button("Stop Reading Aloud", systemImage: "stop.circle") { speaker.stop() }
        } else {
            Button("Read Aloud", systemImage: "speaker.wave.2") { start(speaker) }
        }
    }
}

extension Speaker {
    func words(of quote: Quote) -> [SpokenPiece] { quote.spoken(.app, isOpen: isOpen) }
}

extension SpokenWords {
    static let app = SpokenWords(
        link: String(localized: "Link"), sensitive: String(localized: "Sensitive media"), poll: String(localized: "Poll"), unavailable: String(localized: "The quoted post is not available."),
        media: { kind, hasDescription in
            let name = switch kind {
            case .image: String(localized: "Image")
            case .video, .animation: String(localized: "Video")
            case .audio: String(localized: "Audio")
            case .unknown: String(localized: "Attachment")
            }
            return hasDescription ? name : String(localized: "\(name) without description")
        },
        quote: { String(localized: "Quote from \($0)") }
    )
}

extension [SpokenPiece] {
    /// Words of the app itself.
    static func label(_ text: LocalizedStringResource) -> Self { [.init(String(localized: text))] }
    static func person(_ person: Author) -> Self { [.init(person.name)] }
}
