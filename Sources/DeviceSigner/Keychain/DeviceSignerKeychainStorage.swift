import CryptoKit
import Foundation
import LocalAuthentication
import OSLog
import Security

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "KeychainStorage")

package struct KeychainItem: Sendable, Equatable {
    package let data: Data
    package let record: DeviceKeyRecord

    package var algorithm: DeviceKeyAlgorithm { record.algorithm }

    package init(data: Data, record: DeviceKeyRecord) {
        self.data = data
        self.record = record
    }

    package init(data: Data, algorithm: DeviceKeyAlgorithm) {
        self.init(data: data, record: DeviceKeyRecord(algorithm: algorithm))
    }
}

package protocol KeychainItemStore: Sendable {
    func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError)
    func record(tag: String) -> DeviceKeyRecord?
    func load(tag: String, context: LAContext?) -> KeychainItem?
    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError)
    func delete(tag: String) throws(DeviceSignerError)
    func allTags(prefix: String) -> [String]
    func withExclusiveAccess(_ body: () throws(DeviceSignerError) -> Void) throws(DeviceSignerError)
}

struct SystemKeychainItemStore: KeychainItemStore {
    private static let exclusiveAccess = NSLock()
    private let service = "com.crossmint.devicesigner"

    func save(_ item: KeychainItem, tag: String, accessControl: SecAccessControl?) throws(DeviceSignerError) {
        let deleteStatus = SecItemDelete(itemQuery(tag: tag) as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw DeviceSignerError.storageError(deleteStatus)
        }

        var addQuery = itemQuery(tag: tag)
        addQuery[kSecValueData] = item.data
        if let genericAttribute = try item.record.genericAttribute {
            addQuery[kSecAttrGeneric] = genericAttribute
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

    func record(tag: String) -> DeviceKeyRecord? {
        var query = itemQuery(tag: tag)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = nonInteractiveContext()
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let attributes = result as? [CFString: Any] else { return nil }
        return DeviceKeyRecord(genericAttribute: attributes[kSecAttrGeneric] as? Data)
    }

    func load(tag: String, context: LAContext?) -> KeychainItem? {
        var query = itemQuery(tag: tag)
        query[kSecReturnData] = true
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = context ?? nonInteractiveContext()
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let attributes = result as? [CFString: Any],
              let data = attributes[kSecValueData] as? Data,
              let record = DeviceKeyRecord(genericAttribute: attributes[kSecAttrGeneric] as? Data) else {
            return nil
        }
        return KeychainItem(data: data, record: record)
    }

    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        let attributes: [CFString: Any] = [kSecAttrAccount: newTag]
        let status = SecItemUpdate(itemQuery(tag: oldTag) as CFDictionary, attributes as CFDictionary)
        guard status == errSecSuccess else {
            throw DeviceSignerError.storageError(status)
        }
    }

    func delete(tag: String) throws(DeviceSignerError) {
        let status = SecItemDelete(itemQuery(tag: tag) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceSignerError.storageError(status)
        }
    }

    func allTags(prefix: String) -> [String] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
            kSecUseAuthenticationContext: nonInteractiveContext()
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

    func withExclusiveAccess(_ body: () throws(DeviceSignerError) -> Void) throws(DeviceSignerError) {
        Self.exclusiveAccess.lock()
        defer { Self.exclusiveAccess.unlock() }
        try body()
    }

    private func itemQuery(tag: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: tag
        ]
    }

    private func nonInteractiveContext() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }
}

package struct DeviceSignerKeychainStorage {
    package static let pendingKeyPrefix = "crossmint.device.pending."
    package static let walletKeyPrefix = "crossmint.device.wallet."

    private let store: KeychainItemStore
    let authenticator: any BiometricAuthenticator
    let sessions: BiometricSessions

    init() {
        self.init(store: SystemKeychainItemStore())
    }

    package init(
        store: any KeychainItemStore,
        authenticator: any BiometricAuthenticator = SystemBiometricAuthenticator(),
        sessions: BiometricSessions = .shared
    ) {
        self.store = store
        self.authenticator = authenticator
        self.sessions = sessions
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
        record: DeviceKeyRecord = DeviceKeyRecord(algorithm: .p256),
        accessControl: SecAccessControl? = nil
    ) throws(DeviceSignerError) {
        try store.save(KeychainItem(data: data, record: record), tag: tag, accessControl: accessControl)
    }

    func record(tag: String) -> DeviceKeyRecord? {
        store.record(tag: tag)
    }

    func load(tag: String, context: LAContext? = nil) -> KeychainItem? {
        store.load(tag: tag, context: context)
    }

    func delete(tag: String) throws(DeviceSignerError) {
        try store.delete(tag: tag)
    }

    func allTags(prefix: String) -> [String] {
        store.allTags(prefix: prefix)
    }

    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        try store.withExclusiveAccess { [store] () throws(DeviceSignerError) in
            do throws(DeviceSignerError) {
                try store.rename(from: oldTag, to: newTag)
            } catch .storageError(errSecDuplicateItem) {
                try store.delete(tag: newTag)
                try store.rename(from: oldTag, to: newTag)
            } catch .storageError(errSecItemNotFound) {
                guard store.record(tag: newTag) != nil else { throw DeviceSignerError.keyNotFound }
            }
        }
    }

    func publicKeys(
        pendingKeyPolicy: BiometricPolicy,
        reconstructPublicKey: (KeychainItem) -> String?
    ) -> [String] {
        let pendingTags = allTags(prefix: Self.pendingKeyPrefix).filter {
            pendingKey(at: $0, wasCreatedUnder: pendingKeyPolicy)
        }
        return (pendingTags + allTags(prefix: Self.walletKeyPrefix))
            .compactMap { publicKey(tag: $0, reconstructPublicKey: reconstructPublicKey) }
    }

    func publicKey(tag: String, reconstructPublicKey: (KeychainItem) -> String?) -> String? {
        guard let record = record(tag: tag) else { return nil }
        if let biometrics = record.biometrics {
            return biometrics.publicKey
        }
        return load(tag: tag).flatMap(reconstructPublicKey)
    }

    func hasMatchingKey(
        publicKeyBase64: String,
        pendingKeyPolicy: BiometricPolicy,
        reconstructPublicKey: (KeychainItem) -> String?
    ) -> Bool {
        if pendingKey(at: Self.pendingTag(publicKeyBase64: publicKeyBase64), wasCreatedUnder: pendingKeyPolicy) {
            return true
        }
        return allTags(prefix: Self.walletKeyPrefix).contains { tag in
            publicKey(tag: tag, reconstructPublicKey: reconstructPublicKey) == publicKeyBase64
        }
    }

    private func pendingKey(at tag: String, wasCreatedUnder policy: BiometricPolicy) -> Bool {
        record(tag: tag)?.policy == policy
    }
}
