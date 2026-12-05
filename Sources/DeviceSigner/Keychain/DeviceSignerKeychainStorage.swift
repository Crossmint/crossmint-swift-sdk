import Foundation
import LocalAuthentication
import OSLog
import Security

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "KeychainStorage")

package protocol KeychainItemStore: Sendable {
    func save(
        _ data: Data,
        tag: String,
        accessControl: SecAccessControl?,
        metadata: Data?
    ) throws(DeviceSignerError)
    /// Without `authContext` the read never shows a prompt: an item that needs one reads as missing.
    func load(tag: String, authContext: LAContext?) -> Data?
    /// Reads only the item's attributes, which never needs authentication.
    func metadata(tag: String) -> Data?
    func exists(tag: String) -> Bool
    /// Keeps the item's access control and metadata.
    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError)
    func delete(tag: String) throws(DeviceSignerError)
    func allTags(prefix: String) -> [String]
}

struct SystemKeychainItemStore: KeychainItemStore {
    private let service = "com.crossmint.devicesigner"

    func save(
        _ data: Data,
        tag: String,
        accessControl: SecAccessControl?,
        metadata: Data?
    ) throws(DeviceSignerError) {
        let deleteStatus = SecItemDelete(itemQuery(tag: tag) as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw DeviceSignerError.storageError(deleteStatus)
        }

        var addQuery = itemQuery(tag: tag)
        addQuery[kSecValueData] = data
        if let metadata {
            addQuery[kSecAttrGeneric] = metadata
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

    func load(tag: String, authContext: LAContext?) -> Data? {
        var query = itemQuery(tag: tag)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = authContext ?? nonInteractiveContext()
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    func metadata(tag: String) -> Data? {
        attributes(tag: tag)?[kSecAttrGeneric] as? Data
    }

    func exists(tag: String) -> Bool {
        attributes(tag: tag) != nil
    }

    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        let update: [CFString: Any] = [kSecAttrAccount: newTag]
        let status = SecItemUpdate(itemQuery(tag: oldTag) as CFDictionary, update as CFDictionary)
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

    private func attributes(tag: String) -> [CFString: Any]? {
        var query = itemQuery(tag: tag)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = nonInteractiveContext()
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? [CFString: Any]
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

/// What a key needs to be probed without a prompt: its public key and its biometric policy.
struct StoredKeyMetadata: Codable, Equatable {
    let publicKey: String
    let requiresBiometrics: Bool
    let sessionDuration: TimeInterval?
    /// The enrolled biometrics the key was created under. `nil` for keys created before the SDK
    /// recorded it, or when it couldn't be read.
    let biometricEnrollment: Data?

    init(publicKey: String, biometricPolicy: BiometricPolicy, biometricEnrollment: Data? = nil) {
        self.publicKey = publicKey
        requiresBiometrics = biometricPolicy.requiresBiometrics
        sessionDuration = biometricPolicy.sessionDuration
        self.biometricEnrollment = biometricPolicy.requiresBiometrics ? biometricEnrollment : nil
    }

    func hasSameKeyAndPolicy(as other: Self) -> Bool {
        publicKey == other.publicKey
            && requiresBiometrics == other.requiresBiometrics
            && sessionDuration == other.sessionDuration
    }

    var biometricPolicy: BiometricPolicy {
        guard requiresBiometrics else { return .none }
        return sessionDuration.map { .session(duration: $0) } ?? .always
    }
}

package struct DeviceSignerKeychainStorage {
    package static let pendingKeyPrefix = "crossmint.device.pending."
    package static let walletKeyPrefix = "crossmint.device.wallet."

    private let store: KeychainItemStore
    private let authenticator: any BiometricAuthenticator
    private let sessions: BiometricSessions

    package init(
        store: any KeychainItemStore,
        authenticator: any BiometricAuthenticator = SystemBiometricAuthenticator(),
        sessions: BiometricSessions = .shared
    ) {
        self.store = store
        self.authenticator = authenticator
        self.sessions = sessions
    }

    /// Checks, before a protected key is created, that it will be usable.
    func checkCanCreateKey(biometricPolicy: BiometricPolicy) throws(DeviceSignerError) {
        guard biometricPolicy.requiresBiometrics else { return }
        try authenticator.checkAvailability()
    }

    /// The metadata to store with a new key, bound to the biometrics enrolled now.
    func metadataForNewKey(publicKey: String, biometricPolicy: BiometricPolicy) -> StoredKeyMetadata {
        StoredKeyMetadata(
            publicKey: publicKey,
            biometricPolicy: biometricPolicy,
            biometricEnrollment: biometricPolicy.requiresBiometrics ? authenticator.enrollmentState() : nil
        )
    }

    /// The error for a protected key that passed its check but could not be used: when the enrolled
    /// biometrics changed since the key was created, iOS has invalidated it. A changed enrollment
    /// alone never rejects a key, since the recorded value can also change across iOS updates.
    func unusableKeyError(tag: String, otherwise error: DeviceSignerError) -> DeviceSignerError {
        guard let metadata = metadata(tag: tag),
              metadata.requiresBiometrics,
              let created = metadata.biometricEnrollment,
              let current = authenticator.enrollmentState(),
              created != current
        else { return error }
        return .biometricKeyInvalidated
    }

    /// Returns the context to sign with under the key's own policy, prompting when it needs to.
    /// `nil` for keys without biometrics.
    func authenticationContext(tag: String) async throws(DeviceSignerError) -> LAContext? {
        guard let metadata = metadata(tag: tag), metadata.requiresBiometrics else { return nil }
        let authenticator = authenticator
        let hadEnrollment = metadata.biometricEnrollment != nil
        let authenticate: @Sendable () async throws(DeviceSignerError) -> AuthenticatedContext = {
            do throws(DeviceSignerError) {
                let context = try await authenticator.authenticate(reason: "Sign with your wallet")
                return AuthenticatedContext(context: context)
            } catch {
                // Removing every face or finger invalidates keys bound to the enrolled set.
                if case .biometricNotEnrolled = error, hadEnrollment { throw .biometricKeyInvalidated }
                throw error
            }
        }
        let context: LAContext
        if let duration = metadata.biometricPolicy.sessionDuration {
            context = try await sessions.context(
                tag: tag,
                publicKey: metadata.publicKey,
                duration: duration,
                authenticate: authenticate
            ).context
        } else {
            context = try await authenticate().context
        }
        // The key may have been replaced while the prompt was up; the check was for the old one.
        guard self.metadata(tag: tag)?.publicKey == metadata.publicKey else {
            await sessions.end(tag: tag)
            throw DeviceSignerError.keyNotFound
        }
        return context
    }

    func endSession(tag: String) async {
        await sessions.end(tag: tag)
    }

    func save(
        _ data: Data,
        tag: String,
        accessControl: SecAccessControl? = nil,
        metadata: StoredKeyMetadata? = nil
    ) throws(DeviceSignerError) {
        let encodedMetadata = metadata.flatMap { try? JSONEncoder().encode($0) }
        try store.save(data, tag: tag, accessControl: accessControl, metadata: encodedMetadata)
    }

    func load(tag: String, authContext: LAContext? = nil) -> Data? {
        store.load(tag: tag, authContext: authContext)
    }

    /// `nil` for keys saved before the SDK stored metadata; those keys have no biometric policy.
    func metadata(tag: String) -> StoredKeyMetadata? {
        guard let data = store.metadata(tag: tag) else { return nil }
        return try? JSONDecoder().decode(StoredKeyMetadata.self, from: data)
    }

    func delete(tag: String) throws(DeviceSignerError) {
        try store.delete(tag: tag)
    }

    func allTags(prefix: String) -> [String] {
        store.allTags(prefix: prefix)
    }

    func rename(from oldTag: String, to newTag: String) throws(DeviceSignerError) {
        do {
            try store.rename(from: oldTag, to: newTag)
        } catch .storageError(errSecDuplicateItem) {
            try delete(tag: newTag)
            try store.rename(from: oldTag, to: newTag)
        } catch .storageError(errSecItemNotFound), .keyNotFound {
            // Another caller may have mapped the same pending key first.
            guard store.exists(tag: newTag) else { throw DeviceSignerError.keyNotFound }
        }
    }

    /// Returns the public key of the key stored under `tag` without showing a biometric prompt.
    ///
    /// A key that needs biometrics can't be read or used without a prompt, so its stored public key
    /// is trusted; a broken biometric key shows up as a signing failure instead.
    func publicKey(tag: String, reconstructPublicKey: (Data) -> String?) -> String? {
        if let metadata = metadata(tag: tag), metadata.requiresBiometrics {
            return metadata.publicKey
        }
        guard let keyData = load(tag: tag) else { return nil }
        return reconstructPublicKey(keyData)
    }

    /// A pending key only matches when it was created with `pendingKeyPolicy`, so a key generated
    /// under another policy is never reused for a new registration. Mapped keys keep their policy.
    func hasMatchingKey(
        publicKeyBase64: String,
        pendingKeyPolicy: BiometricPolicy,
        reconstructPublicKey: (Data) -> String?
    ) -> Bool {
        let pendingTag = "\(Self.pendingKeyPrefix)\(publicKeyBase64)"
        if store.exists(tag: pendingTag) {
            let requested = StoredKeyMetadata(publicKey: publicKeyBase64, biometricPolicy: pendingKeyPolicy)
            let stored = metadata(tag: pendingTag)
                ?? StoredKeyMetadata(publicKey: publicKeyBase64, biometricPolicy: .none)
            if stored.hasSameKeyAndPolicy(as: requested) { return true }
        }
        return allTags(prefix: Self.walletKeyPrefix).contains { tag in
            publicKey(tag: tag, reconstructPublicKey: reconstructPublicKey) == publicKeyBase64
        }
    }
}
