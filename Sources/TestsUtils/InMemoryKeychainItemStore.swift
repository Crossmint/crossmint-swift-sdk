import DeviceSigner
import Foundation
import LocalAuthentication
import Security

package final class InMemoryKeychainItemStore: KeychainItemStore, @unchecked Sendable {
    package private(set) var items: [String: Data] = [:]
    package private(set) var metadataItems: [String: Data] = [:]
    /// Tags saved with access control, which the system store won't read without authentication.
    package private(set) var protectedTags: Set<String> = []
    /// Reads of protected items given an authentication context: each would show a prompt on a device.
    package var authenticatedReads: Int { lock.withLock { reads } }
    private var reads = 0
    private let lock = NSLock()
    package var saveError: DeviceSignerError?
    package var deleteError: DeviceSignerError?
    /// Reads return nothing, as the system store does while the device is locked.
    package var locked = false
    /// Protected items iOS has invalidated, as after the enrolled biometrics change.
    package var invalidatedTags: Set<String> = []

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
        items[tag] = Data(repeating: 0xff, count: 8)
    }

    package func save(
        _ data: Data,
        tag: String,
        accessControl: SecAccessControl?,
        metadata: Data?
    ) throws(DeviceSignerError) {
        if let saveError { throw saveError }
        items[tag] = data
        metadataItems[tag] = metadata
        if accessControl == nil {
            protectedTags.remove(tag)
        } else {
            protectedTags.insert(tag)
        }
    }

    package func load(tag: String, authContext: LAContext?) -> Data? {
        if locked { return nil }
        if protectedTags.contains(tag) {
            guard authContext != nil, !invalidatedTags.contains(tag) else { return nil }
            lock.withLock { reads += 1 }
        }
        return items[tag]
    }

    package func metadata(tag: String) -> Data? {
        metadataItems[tag]
    }

    package func exists(tag: String) -> Bool {
        items[tag] != nil
    }

    package func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        guard items[oldTag] != nil else { throw DeviceSignerError.storageError(errSecItemNotFound) }
        guard items[newTag] == nil else { throw DeviceSignerError.storageError(errSecDuplicateItem) }
        let data = items.removeValue(forKey: oldTag)
        items[newTag] = data
        metadataItems[newTag] = metadataItems.removeValue(forKey: oldTag)
        if protectedTags.remove(oldTag) != nil {
            protectedTags.insert(newTag)
        }
    }

    package func delete(tag: String) throws(DeviceSignerError) {
        if let deleteError { throw deleteError }
        items[tag] = nil
        metadataItems[tag] = nil
        protectedTags.remove(tag)
    }

    package func allTags(prefix: String) -> [String] {
        items.keys.filter { $0.hasPrefix(prefix) }
    }
}

extension KeychainKeyStorage {
    package static func inMemory(
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore()
    ) -> KeychainKeyStorage {
        KeychainKeyStorage(store: store)
    }

    package static func inMemory(
        _ store: InMemoryKeychainItemStore,
        biometricPolicy: BiometricPolicy,
        authenticator: FakeBiometricAuthenticator,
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
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore()
    ) -> SecureEnclaveKeyStorage {
        SecureEnclaveKeyStorage(store: store)
    }

    package static func inMemory(
        _ store: InMemoryKeychainItemStore,
        biometricPolicy: BiometricPolicy,
        authenticator: FakeBiometricAuthenticator,
        sessions: BiometricSessions = BiometricSessions()
    ) -> SecureEnclaveKeyStorage {
        SecureEnclaveKeyStorage(
            biometricPolicy: biometricPolicy,
            keychain: DeviceSignerKeychainStorage(store: store, authenticator: authenticator, sessions: sessions)
        )
    }
}
