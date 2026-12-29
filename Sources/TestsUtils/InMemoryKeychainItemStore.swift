import DeviceSigner
import Foundation
import LocalAuthentication
import Security

package final class InMemoryKeychainItemStore: KeychainItemStore, @unchecked Sendable {
    package private(set) var items: [String: KeychainItem] = [:]
    package private(set) var accessControls: [String: SecAccessControl] = [:]
    private var invalidatedTags: Set<String> = []
    private var corruptedItems: [String: KeychainItem] = [:]
    package var saveError: DeviceSignerError?
    package var deleteError: DeviceSignerError?
    /// Reads return nothing, as the system store does while the device is locked.
    package var locked = false

    package init() {}

    package var tags: [String] { Array(items.keys).sorted() }

    package static func walletTag(address: String) -> String {
        "\(DeviceSignerKeychainStorage.walletKeyPrefix)\(address)"
    }

    package static func pendingTag(publicKeyBase64: String) -> String {
        "\(DeviceSignerKeychainStorage.pendingKeyPrefix)\(publicKeyBase64)"
    }

    /// Keeps the item but makes its bytes unusable as a key, as after a restore from backup.
    package func corrupt(tag: String) {
        guard let item = items[tag] else { return }
        corruptedItems[tag] = item
        items[tag] = KeychainItem(data: Data(repeating: 0xff, count: 8), record: item.record)
    }

    package func restore(tag: String) {
        guard let item = corruptedItems.removeValue(forKey: tag) else { return }
        items[tag] = item
    }

    package func invalidateProtectedItems() {
        invalidatedTags.formUnion(accessControls.keys)
    }

    package func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError) {
        if let saveError { throw saveError }
        items[tag] = item
        invalidatedTags.remove(tag)
        accessControls[tag] = accessControl
    }

    package func record(tag: String) -> DeviceKeyRecord? {
        locked ? nil : items[tag]?.record
    }

    package func load(tag: String, context: LAContext?) -> KeychainItem? {
        guard !locked, let item = items[tag] else { return nil }
        if accessControls[tag] != nil, context == nil || invalidatedTags.contains(tag) { return nil }
        return item
    }

    package func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        if let saveError { throw saveError }
        guard let item = items[oldTag] else { throw DeviceSignerError.storageError(errSecItemNotFound) }
        guard items[newTag] == nil else { throw DeviceSignerError.storageError(errSecDuplicateItem) }
        items[oldTag] = nil
        items[newTag] = item
        accessControls[newTag] = accessControls.removeValue(forKey: oldTag)
        if invalidatedTags.remove(oldTag) != nil {
            invalidatedTags.insert(newTag)
        }
    }

    package func delete(tag: String) throws(DeviceSignerError) {
        if let deleteError { throw deleteError }
        items[tag] = nil
        accessControls[tag] = nil
        invalidatedTags.remove(tag)
    }

    package func allTags(prefix: String) -> [String] {
        items.keys.filter { $0.hasPrefix(prefix) }
    }
}

extension KeychainKeyStorage {
    package static func inMemory(
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore(),
        biometricPolicy: BiometricPolicy = .none,
        authenticator: FakeBiometricAuthenticator = FakeBiometricAuthenticator(),
        sessions: BiometricSessions = BiometricSessions()
    ) -> KeychainKeyStorage {
        KeychainKeyStorage(
            biometricPolicy: biometricPolicy,
            keychain: DeviceSignerKeychainStorage(store: store, authenticator: authenticator, sessions: sessions)
        )
    }
}

extension SecureEnclaveKeyStorage {
    /// Key generation still needs the hardware; on a simulator only the read paths run.
    package static func inMemory(
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore(),
        biometricPolicy: BiometricPolicy = .none,
        authenticator: FakeBiometricAuthenticator = FakeBiometricAuthenticator(),
        sessions: BiometricSessions = BiometricSessions()
    ) -> SecureEnclaveKeyStorage {
        SecureEnclaveKeyStorage(
            biometricPolicy: biometricPolicy,
            keychain: DeviceSignerKeychainStorage(store: store, authenticator: authenticator, sessions: sessions)
        )
    }
}
