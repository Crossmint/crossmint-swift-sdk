import DeviceSigner
import Foundation
import LocalAuthentication
import Security

package final class InMemoryKeychainItemStore: KeychainItemStore, @unchecked Sendable {
    package private(set) var items: [String: KeychainItem] = [:]
    package var saveError: DeviceSignerError?
    package var deleteError: DeviceSignerError?
    /// Reads return nothing, as the system store does while the device is locked.
    package var locked = false
    package var willDelete: (@Sendable () -> Void)?
    package var willWaitForExclusiveAccess: (@Sendable () -> Void)?
    private let exclusiveAccess = NSLock()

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
        items[tag] = KeychainItem(data: Data(repeating: 0xff, count: 8), record: item.record)
    }

    package func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError) {
        if let saveError { throw saveError }
        items[tag] = item
    }

    package func record(tag: String) -> DeviceKeyRecord? {
        locked ? nil : items[tag]?.record
    }

    package func load(tag: String, context: LAContext?) -> KeychainItem? {
        locked ? nil : items[tag]
    }

    package func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        if let saveError { throw saveError }
        guard let item = items[oldTag] else { throw DeviceSignerError.storageError(errSecItemNotFound) }
        guard items[newTag] == nil else { throw DeviceSignerError.storageError(errSecDuplicateItem) }
        items[oldTag] = nil
        items[newTag] = item
    }

    package func delete(tag: String) throws(DeviceSignerError) {
        if let deleteError { throw deleteError }
        willDelete?()
        items[tag] = nil
    }

    package func allTags(prefix: String) -> [String] {
        items.keys.filter { $0.hasPrefix(prefix) }
    }

    package func withExclusiveAccess(_ body: () throws(DeviceSignerError) -> Void) throws(DeviceSignerError) {
        willWaitForExclusiveAccess?()
        exclusiveAccess.lock()
        defer { exclusiveAccess.unlock() }
        try body()
    }
}

extension KeychainKeyStorage {
    package static func inMemory(
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore()
    ) -> KeychainKeyStorage {
        KeychainKeyStorage(store: store)
    }
}

extension SecureEnclaveKeyStorage {
    /// Key generation still needs the hardware; on a simulator only the read paths run.
    package static func inMemory(
        _ store: InMemoryKeychainItemStore = InMemoryKeychainItemStore()
    ) -> SecureEnclaveKeyStorage {
        SecureEnclaveKeyStorage(store: store)
    }
}
