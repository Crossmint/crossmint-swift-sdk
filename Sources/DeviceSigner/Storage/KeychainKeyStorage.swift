//
//  KeychainKeyStorage.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 3/3/26.
//

import CryptoKit
import Foundation
import Security

/// A ``DeviceSignerKeyStorage`` implementation using P-256 keys stored in the Keychain.
///
/// Keys are stored as Keychain-protected items rather than in dedicated hardware. This is the
/// fallback used when Secure Enclave is unavailable.
///
/// The `DeviceSignerKeyStorage.default` property selects ``SecureEnclaveKeyStorage`` when
/// Secure Enclave is available and falls back to this implementation when it is not.
public final class KeychainKeyStorage: DeviceSignerKeyStorage {
    private let biometricPolicy: BiometricPolicy
    private let keychain: DeviceSignerKeychainStorage

    /// Creates a Keychain key storage whose new keys use `biometricPolicy`.
    ///
    /// The policy applies only to the keys that this storage creates. Each key keeps its own policy.
    public convenience init(biometricPolicy: BiometricPolicy = .none) {
        self.init(biometricPolicy: biometricPolicy, keychain: DeviceSignerKeychainStorage())
    }

    package init(biometricPolicy: BiometricPolicy, keychain: DeviceSignerKeychainStorage) {
        self.biometricPolicy = biometricPolicy
        self.keychain = keychain
    }

    public func isAvailable() -> Bool {
        true
    }

    public func generateKey(address: String?) async throws(DeviceSignerError) -> String {
        let protection = try keychain.protection(for: biometricPolicy)
        let accessControl = try makeAccessControl(for: protection)
        let key = P256.Signing.PrivateKey()
        let publicKeyBase64 = uncompressedPublicKey(from: key.publicKey.rawRepresentation)

        let tag: String
        if let address {
            tag = "\(walletKeyPrefix)\(address)"
        } else {
            tag = DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64)
        }

        // Store the 32-byte private key scalar
        try keychain.save(
            key.rawRepresentation,
            tag: tag,
            record: protection.record(algorithm: .p256, publicKey: publicKeyBase64),
            accessControl: accessControl
        )

        return publicKeyBase64
    }

    public func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError) {
        try keychain.rename(
            from: DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64),
            to: "\(walletKeyPrefix)\(address)"
        )
    }

    public func getKey(address: String) async -> String? {
        keychain.publicKey(tag: "\(walletKeyPrefix)\(address)", reconstructPublicKey: publicKeyBase64(of:))
    }

    public func signMessage(
        address: String,
        message: String
    ) async throws(DeviceSignerError) -> (r: String, s: String) {
        let tag = "\(walletKeyPrefix)\(address)"
        guard let record = keychain.record(tag: tag) else {
            throw DeviceSignerError.keyNotFound
        }

        guard let messageData = Data(base64Encoded: message) else {
            throw DeviceSignerError.invalidMessage
        }

        let unlocked = try await keychain.unlock(tag: tag, record: record)
        let key: P256.Signing.PrivateKey
        do {
            key = try P256.Signing.PrivateKey(rawRepresentation: unlocked.data)
        } catch {
            let lost: DeviceSignerError = unlocked.biometrics == nil
                ? .keyNotFound
                : .signingFailed(operation: "Keychain key reconstruction", underlyingError: error)
            throw await keychain.failure(lost, of: unlocked)
        }

        let ecdsaSignature: P256.Signing.ECDSASignature
        do {
            ecdsaSignature = try key.signature(for: messageData)
        } catch {
            throw await keychain.failure(
                .signingFailed(operation: "Keychain signature", underlyingError: error),
                of: unlocked
            )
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
        try keychain.delete(tag: DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64))
    }

    public func hasKey(publicKeyBase64: String) -> Bool {
        keychain.hasMatchingKey(
            publicKeyBase64: publicKeyBase64,
            pendingKeyPolicy: biometricPolicy,
            reconstructPublicKey: publicKeyBase64(of:)
        )
    }

    // MARK: - Private helpers

    private func publicKeyBase64(of item: KeychainItem) -> String? {
        guard let key = try? P256.Signing.PrivateKey(rawRepresentation: item.data) else { return nil }
        return uncompressedPublicKey(from: key.publicKey.rawRepresentation)
    }

    private func makeAccessControl(for protection: KeyProtection) throws(DeviceSignerError) -> SecAccessControl? {
        guard protection.requiresBiometrics else { return nil }
        guard let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryCurrentSet,
            nil
        ) else {
            throw DeviceSignerError.keyGenerationFailed
        }
        return accessControl
    }

}
