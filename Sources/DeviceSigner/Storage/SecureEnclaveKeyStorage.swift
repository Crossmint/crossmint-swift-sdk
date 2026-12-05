//
//  SecureEnclaveKeyStorage.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 3/3/26.
//

import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// A ``DeviceSignerKeyStorage`` implementation backed by the iOS Secure Enclave.
///
/// Keys are non-extractable P-256 private keys generated and stored directly in the
/// Secure Enclave hardware. Signing operations execute inside the enclave; the raw key
/// material never leaves the chip.
///
/// The `DeviceSignerKeyStorage.default` property selects this implementation automatically
/// when Secure Enclave is available, and falls back to ``KeychainKeyStorage`` when it is not.
public final class SecureEnclaveKeyStorage: DeviceSignerKeyStorage {
    private let keychain: DeviceSignerKeychainStorage
    private let biometricPolicy: BiometricPolicy

    /// Creates a Secure Enclave key storage.
    public convenience init() {
        self.init(biometricPolicy: .none)
    }

    /// Creates a Secure Enclave key storage whose new keys use `biometricPolicy`.
    ///
    /// The policy applies to keys this storage creates. Signing always follows the policy a key
    /// was created with, so any storage can sign with any key.
    public convenience init(biometricPolicy: BiometricPolicy) {
        self.init(
            biometricPolicy: biometricPolicy,
            keychain: DeviceSignerKeychainStorage(store: SystemKeychainItemStore())
        )
    }

    package convenience init(store: any KeychainItemStore) {
        self.init(biometricPolicy: .none, keychain: DeviceSignerKeychainStorage(store: store))
    }

    package init(biometricPolicy: BiometricPolicy, keychain: DeviceSignerKeychainStorage) {
        self.biometricPolicy = biometricPolicy
        self.keychain = keychain
    }

    public func isAvailable() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return SecureEnclave.isAvailable
        #endif
    }

    public func generateKey(address: String?) async throws(DeviceSignerError) -> String {
        guard isAvailable() else {
            throw DeviceSignerError.keyGenerationFailed
        }
        try keychain.checkCanCreateKey(biometricPolicy: biometricPolicy)

        let accessControl = makeAccessControl()
        guard let access = accessControl else {
            throw DeviceSignerError.keyGenerationFailed
        }

        let key: SecureEnclave.P256.Signing.PrivateKey
        do {
            key = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access)
        } catch {
            throw DeviceSignerError.keyGenerationFailed
        }

        let publicKeyBase64 = uncompressedPublicKey(from: key.publicKey.rawRepresentation)

        let tag: String
        if let address {
            tag = "\(walletKeyPrefix)\(address)"
        } else {
            tag = "\(pendingKeyPrefix)\(publicKeyBase64)"
        }

        try keychain.save(
            key.dataRepresentation,
            tag: tag,
            metadata: keychain.metadataForNewKey(publicKey: publicKeyBase64, biometricPolicy: biometricPolicy)
        )

        return publicKeyBase64
    }

    public func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError) {
        try keychain.rename(
            from: "\(pendingKeyPrefix)\(publicKeyBase64)",
            to: "\(walletKeyPrefix)\(address)"
        )
    }

    public func getKey(address: String) async -> String? {
        keychain.publicKey(tag: "\(walletKeyPrefix)\(address)", reconstructPublicKey: usablePublicKey)
    }

    public func signMessage(
        address: String,
        message: String
    ) async throws(DeviceSignerError) -> (r: String, s: String) {
        let tag = "\(walletKeyPrefix)\(address)"
        guard let keyData = keychain.load(tag: tag) else {
            throw DeviceSignerError.keyNotFound
        }
        guard let messageData = Data(base64Encoded: message) else {
            throw DeviceSignerError.invalidMessage
        }
        let context = try await keychain.authenticationContext(tag: tag)

        let key: SecureEnclave.P256.Signing.PrivateKey
        do {
            if let context {
                key = try SecureEnclave.P256.Signing.PrivateKey(
                    dataRepresentation: keyData,
                    authenticationContext: context
                )
            } else {
                key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: keyData)
            }
        } catch {
            await keychain.endSession(tag: tag)
            throw keychain.unusableKeyError(tag: tag, otherwise: .signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: error
            ))
        }

        let ecdsaSignature: P256.Signing.ECDSASignature
        do {
            ecdsaSignature = try key.signature(for: messageData)
        } catch {
            await keychain.endSession(tag: tag)
            throw keychain.unusableKeyError(tag: tag, otherwise: .signingFailed(
                operation: "Secure Enclave signature",
                underlyingError: error
            ))
        }

        // rawRepresentation = 64 bytes: r (32) ‖ s (32)
        let raw = ecdsaSignature.rawRepresentation
        let rHex = "0x" + hexString(from: raw.prefix(32))
        let sHex = "0x" + hexString(from: raw.suffix(32))
        return (r: rHex, s: sHex)
    }

    public func deleteKey(address: String) async throws(DeviceSignerError) {
        let tag = "\(walletKeyPrefix)\(address)"
        try keychain.delete(tag: tag)
        await keychain.endSession(tag: tag)
    }

    public func deletePendingKey(publicKeyBase64: String) async throws(DeviceSignerError) {
        try keychain.delete(tag: "\(pendingKeyPrefix)\(publicKeyBase64)")
    }

    public func hasKey(publicKeyBase64: String) -> Bool {
        keychain.hasMatchingKey(
            publicKeyBase64: publicKeyBase64,
            pendingKeyPolicy: biometricPolicy,
            reconstructPublicKey: usablePublicKey
        )
    }

    // MARK: - Private helper

    /// Signs a dummy payload to catch keys that parse but no longer work, as after a restore from backup.
    /// The context forbids prompts, so a protected key whose metadata is unreadable reads as missing.
    private func usablePublicKey(_ keyData: Data) -> String? {
        let context = LAContext()
        context.interactionNotAllowed = true
        do {
            let key = try SecureEnclave.P256.Signing.PrivateKey(
                dataRepresentation: keyData,
                authenticationContext: context
            )
            _ = try key.signature(for: Data([0x00]))
            return uncompressedPublicKey(from: key.publicKey.rawRepresentation)
        } catch {
            return nil
        }
    }

    private func makeAccessControl() -> SecAccessControl? {
        let flags: SecAccessControlCreateFlags
        switch biometricPolicy {
        case .none:
            flags = [.privateKeyUsage]
        case .always, .session:
            flags = [.privateKeyUsage, .biometryCurrentSet]
        }
        return SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            flags,
            nil
        )
    }

}
