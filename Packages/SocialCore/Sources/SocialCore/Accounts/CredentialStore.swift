import Foundation
import Security

public protocol CredentialStore: Sendable {
    func read(_ accountID: Account.ID) throws -> Credentials?
    func save(_ credentials: Credentials, for accountID: Account.ID) throws
    func delete(_ accountID: Account.ID) throws
    /// Stores a renewed session.
    func saveRenewed(_ credentials: Credentials, for accountID: Account.ID) throws
    /// Deletes only what this device keeps for itself.
    func deleteLocal(_ accountID: Account.ID) throws
    /// Makes a sign-in from before the sync available to the other devices.
    func share(_ accountID: Account.ID) throws -> Sharing
}

public enum Sharing: Equatable, Sendable {
    /// - unused: an access of this device that the shared one replaces.
    case shared(unused: Credentials?)
    /// Needs a new sign-in first.
    case impossible
}

public extension CredentialStore {
    func saveRenewed(_ credentials: Credentials, for accountID: Account.ID) throws { try save(credentials, for: accountID) }
    func deleteLocal(_ accountID: Account.ID) throws { try delete(accountID) }
    func share(_ accountID: Account.ID) throws -> Sharing { .impossible }
}

public struct KeychainCredentialStore: CredentialStore {
    let service: String
    /// Kept in the iCloud keychain and thereby on all devices of the person.
    let isShared: Bool

    public init(service: String, isShared: Bool = false) {
        self.service = service
        self.isShared = isShared
    }

    private func query(_ accountID: Account.ID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: accountID, kSecAttrSynchronizable: isShared]
    }

    public func read(_ accountID: Account.ID) throws -> Credentials? {
        var query = query(accountID)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            if result as? Data == Self.nothing { return nil }
            guard let data = result as? Data, let credentials = try? JSONDecoder().decode(Credentials.self, from: data) else { throw AccountError.storage }
            return credentials
        case errSecItemNotFound: return nil
        default: throw AccountError.storage
        }
    }

    public func save(_ credentials: Credentials, for accountID: Account.ID) throws {
        guard let data = try? JSONEncoder().encode(credentials) else { throw AccountError.storage }
        var status = SecItemUpdate(query(accountID) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(accountID)
            item[kSecValueData] = data
            item[kSecAttrAccessible] = isShared ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AccountError.storage }
    }

    public func delete(_ accountID: Account.ID) throws {
        var status = SecItemDelete(query(accountID) as CFDictionary)
        // macOS lets an app that was renamed or moved change its entries, but no longer delete them.
        if status == errSecInvalidOwnerEdit { status = empty(accountID) }
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountError.storage }
    }

    /// Stands for an entry without secrets. Empty data does not work: the keychain reports success and keeps the old content.
    private static let nothing = Data("-".utf8)

    /// Takes the secrets out of an entry that has to stay.
    func empty(_ accountID: Account.ID) -> OSStatus {
        SecItemUpdate(query(accountID) as CFDictionary, [kSecValueData: Self.nothing] as CFDictionary)
    }
}
