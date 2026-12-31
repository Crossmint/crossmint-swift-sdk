import CryptoKit
import Foundation
import LocalAuthentication
import OSLog
import Security

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "KeychainStorage")

package struct KeychainItem: Sendable, Equatable {
    package let data: Data
    package let algorithm: DeviceKeyAlgorithm

    package init(data: Data, algorithm: DeviceKeyAlgorithm) {
        self.data = data
        self.algorithm = algorithm
    }
}

package protocol KeychainItemStore: Sendable {
    func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError)
    func load(tag: String, prompt: String?, authContext: LAContext?) -> KeychainItem?
    func delete(tag: String) throws(DeviceSignerError)
    func allTags(prefix: String) -> [String]
}

struct SystemKeychainItemStore: KeychainItemStore {
    private let service = "com.crossmint.devicesigner"

    func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError) {
        let deleteStatus = SecItemDelete(itemQuery(tag: tag) as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw DeviceSignerError.storageError(deleteStatus)
        }

        var addQuery = itemQuery(tag: tag)
        addQuery[kSecValueData] = item.data
        if item.algorithm != .p256 {
            addQuery[kSecAttrGeneric] = Data(item.algorithm.rawValue.utf8)
        }
        if let accessControl {
            addQuery[kSecAttrAccessControl] = accessControl
        } else {
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw DeviceSignerError.storageError(status)
        }
    }

    func load(tag: String, prompt: String?, authContext: LAContext?) -> KeychainItem? {
        var query = itemQuery(tag: tag)
        query[kSecReturnData] = true
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        if let authContext {
            query[kSecUseAuthenticationContext] = authContext
        } else if let prompt {
            let context = LAContext()
            context.localizedReason = prompt
            query[kSecUseAuthenticationContext] = context
        }
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let attributes = result as? [CFString: Any] else { return nil }
        let algorithm: DeviceKeyAlgorithm?
        if let marker = attributes[kSecAttrGeneric] as? Data {
            algorithm = String(bytes: marker, encoding: .utf8).flatMap(DeviceKeyAlgorithm.init(rawValue:))
        } else {
            algorithm = .p256
        }
        guard let data = attributes[kSecValueData] as? Data, let algorithm else { return nil }
        return KeychainItem(data: data, algorithm: algorithm)
    }

    func delete(tag: String) throws(DeviceSignerError) {
        let status = SecItemDelete(itemQuery(tag: tag) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceSignerError.storageError(status)
        }
    }

    private func itemQuery(tag: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: tag
        ]
    }

    func allTags(prefix: String) -> [String] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else {
            if status != errSecItemNotFound {
                logger.error("Unexpected Keychain error in allTags: \(status)")
            }
            return []
        }
        guard let items = result as? [[CFString: Any]] else {
            return []
        }
        return items.compactMap { $0[kSecAttrAccount] as? String }.filter { $0.hasPrefix(prefix) }
    }
}

package struct DeviceSignerKeychainStorage {
    package static let pendingKeyPrefix = "crossmint.device.pending."
    package static let walletKeyPrefix = "crossmint.device.wallet."
    package static let signerLocatorPrefix = "crossmint.device.signer."

    private let store: KeychainItemStore

    init() {
        self.init(store: SystemKeychainItemStore())
    }

    package init(store: any KeychainItemStore) {
        self.store = store
    }

    package static func pendingTag(publicKeyBase64: String) -> String {
        guard let rawKey = Data(base64Encoded: publicKeyBase64),
              let algorithm = DeviceKeyAlgorithm(publicKeyByteCount: rawKey.count),
              algorithm != .p256 else {
            return pendingKeyPrefix + publicKeyBase64
        }
        return pendingKeyPrefix + SHA256.hash(data: rawKey).map { String(format: "%02x", $0) }.joined()
    }

    func save(
        _ data: Data,
        tag: String,
        algorithm: DeviceKeyAlgorithm = .p256,
        accessControl: SecAccessControl? = nil
    ) throws(DeviceSignerError) {
        try store.save(KeychainItem(data: data, algorithm: algorithm), tag: tag, accessControl: accessControl)
    }

    func load(tag: String, prompt: String? = nil, authContext: LAContext? = nil) -> KeychainItem? {
        store.load(tag: tag, prompt: prompt, authContext: authContext)
    }

    func delete(tag: String) throws(DeviceSignerError) {
        try store.delete(tag: tag)
    }

    func allTags(prefix: String) -> [String] {
        store.allTags(prefix: prefix)
    }

    func saveSignerLocator(_ locator: String, address: String) throws(DeviceSignerError) {
        try save(Data(locator.utf8), tag: Self.signerLocatorPrefix + address)
    }

    func savedSignerLocator(address: String) -> String? {
        load(tag: Self.signerLocatorPrefix + address).flatMap { String(bytes: $0.data, encoding: .utf8) }
    }

    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        guard let item = load(tag: oldTag) else {
            if load(tag: newTag) != nil { return }
            throw DeviceSignerError.keyNotFound
        }
        try store.save(item, tag: newTag, accessControl: nil)
        try delete(tag: oldTag)
    }

    func publicKeys(reconstructPublicKey: (KeychainItem) -> String?) -> [String] {
        (allTags(prefix: Self.pendingKeyPrefix) + allTags(prefix: Self.walletKeyPrefix))
            .compactMap { load(tag: $0) }
            .compactMap(reconstructPublicKey)
    }

    func hasMatchingKey(publicKeyBase64: String, reconstructPublicKey: (KeychainItem) -> String?) -> Bool {
        if load(tag: Self.pendingTag(publicKeyBase64: publicKeyBase64)) != nil { return true }
        return allTags(prefix: Self.walletKeyPrefix).contains { tag in
            guard let item = load(tag: tag) else { return false }
            return reconstructPublicKey(item) == publicKeyBase64
        }
    }
}
