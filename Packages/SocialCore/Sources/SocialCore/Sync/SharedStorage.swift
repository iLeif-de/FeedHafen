import CryptoKit
import Foundation

/// Small values that all devices of a person share (A20). Never holds secrets.
@MainActor public protocol SharedStorage: AnyObject {
    var values: [String: Data] { get }
    /// - Parameter key: from `SharedKey`.
    func set(_ data: Data?, for key: String)
    /// Calls the action whenever another device changed something.
    func onChange(_ action: @escaping @MainActor () -> Void)
    /// Asks for news now instead of waiting for them.
    func synchronize()
}

/// iCloud's key-value storage of this app. Works without a network and without iCloud, then only on this device.
@MainActor public final class CloudStorage: SharedStorage {
    private let store = NSUbiquitousKeyValueStore.default
    private var actions: [@MainActor () -> Void] = []

    public init() {
        // Lives as long as the app, so the observer is never removed.
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.actions.forEach { $0() } }
        }
        store.synchronize()
    }

    public var values: [String: Data] { store.dictionaryRepresentation.compactMapValues { $0 as? Data } }
    public func set(_ data: Data?, for key: String) {
        if let data { store.set(data, forKey: key) } else { store.removeObject(forKey: key) }
        store.synchronize()
    }
    public func synchronize() { store.synchronize() }
    public func onChange(_ action: @escaping @MainActor () -> Void) { actions.append(action) }
}

enum SharedKey {
    static let account = "account.", reading = "reading.", folder = "folder."

    /// iCloud allows 64 bytes per key, and account ids can be longer. The value names the full id.
    static func make(_ prefix: String, _ id: String) -> String {
        prefix + SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// The same content always gives the same bytes.
    static func encode(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(value)
    }
}

/// An account as all devices see it.
struct SharedAccount: Codable, Equatable {
    var id: Account.ID
    /// Missing if the account was removed. The entry stays, so that a missing entry never means a removal.
    var account: Account?
}

/// Reading positions of the devices; the last one to scroll wins (D-034).
@MainActor struct SharedReadings {
    private struct Entry: Codable { var device: String, postID: Post.ID, date: Date, readAt: Date? }
    let storage: any SharedStorage
    let device: String

    /// Where reading stopped on another device. Nil if this device was the last one to publish.
    func other(_ timeline: TimelineID) -> Reading? {
        guard let data = storage.values[key(timeline)], let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.device != device else { return nil }
        var reading = Reading(postID: entry.postID, date: entry.date)
        // Versions before D-034 do not say when.
        reading.readAt = entry.readAt ?? .distantPast
        return reading
    }

    func publish(_ reading: Reading, _ timeline: TimelineID) {
        storage.set(SharedKey.encode(Entry(device: device, postID: reading.postID, date: reading.date, readAt: reading.readAt)), for: key(timeline))
    }

    func remove(_ timeline: TimelineID) { storage.set(nil, for: key(timeline)) }

    private func key(_ timeline: TimelineID) -> String { SharedKey.make(SharedKey.reading, timeline.key) }
}
