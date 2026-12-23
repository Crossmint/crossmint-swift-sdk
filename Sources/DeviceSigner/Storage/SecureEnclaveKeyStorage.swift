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
/// Keys are non-extractable private keys generated and stored directly in the
/// Secure Enclave hardware. Signing operations execute inside the enclave; the raw key
/// material never leaves the chip.
///
/// On iOS 26 and later, ``generateKey(address:allowing:)`` can also create ML-DSA-65 and ML-DSA-87 keys.
///
/// The `DeviceSignerKeyStorage.default` property selects this implementation automatically
/// when Secure Enclave is available, and falls back to ``KeychainKeyStorage`` when it is not.
public final class SecureEnclaveKeyStorage: DeviceSignerKeyStorage {
    private let keychain: DeviceSignerKeychainStorage
    private let biometricPolicy: BiometricPolicy

    /// Creates a Secure Enclave key storage whose new keys use `biometricPolicy`.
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
        #if targetEnvironment(simulator)
        return false
        #else
        return SecureEnclave.isAvailable
        #endif
    }

    public func generateKey(address: String?) async throws(DeviceSignerError) -> String {
        let protection = try keychain.protection(for: biometricPolicy)
        guard isAvailable() else {
            throw DeviceSignerError.keyGenerationFailed
        }
        return try generateP256Key(address: address, protection: protection)
    }

    public func generateKey(
        address: String?,
        allowing algorithms: [DeviceKeyAlgorithm]
    ) async throws(DeviceSignerError) -> DeviceKey {
        let protection = try keychain.protection(for: biometricPolicy)
        guard isAvailable() else {
            throw DeviceSignerError.keyGenerationFailed
        }
        for algorithm in algorithms {
            switch algorithm {
            case .mlDSA65, .mlDSA87:
                if #available(iOS 26, *), let level = MLDSALevel(algorithm),
                   let publicKeyBase64 = try? generateMLDSAKey(
                    level,
                    algorithm: algorithm,
                    address: address,
                    protection: protection
                   ) {
                    return DeviceKey(publicKeyBase64: publicKeyBase64, algorithm: algorithm)
                }
            case .p256:
                if let publicKeyBase64 = try? generateP256Key(address: address, protection: protection) {
                    return DeviceKey(publicKeyBase64: publicKeyBase64, algorithm: .p256)
                }
            }
        }
        throw DeviceSignerError.keyGenerationFailed
    }

    private func generateP256Key(address: String?, protection: KeyProtection) throws(DeviceSignerError) -> String {
        let access = try makeAccessControl(for: protection)
        let key: SecureEnclave.P256.Signing.PrivateKey
        do {
            key = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access)
        } catch {
            throw DeviceSignerError.keyGenerationFailed
        }

        let publicKeyBase64 = uncompressedPublicKey(from: key.publicKey.rawRepresentation)
        try keychain.save(
            key.dataRepresentation,
            tag: tag(address: address, publicKeyBase64: publicKeyBase64),
            record: protection.record(algorithm: .p256, publicKey: publicKeyBase64)
        )
        return publicKeyBase64
    }

    @available(iOS 26, *)
    private func generateMLDSAKey(
        _ level: MLDSALevel,
        algorithm: DeviceKeyAlgorithm,
        address: String?,
        protection: KeyProtection
    ) throws(DeviceSignerError) -> String {
        if protection.requiresBiometrics {
            _ = try SecureEnclaveMLDSA.generate(level, accessControl: makeAccessControl(for: .none), signsProbe: true)
        }
        let key = try SecureEnclaveMLDSA.generate(
            level,
            accessControl: makeAccessControl(for: protection),
            signsProbe: !protection.requiresBiometrics
        )
        let publicKeyBase64 = key.publicKey.base64EncodedString()
        try keychain.save(
            key.dataRepresentation,
            tag: tag(address: address, publicKeyBase64: publicKeyBase64),
            record: protection.record(algorithm: algorithm, publicKey: publicKeyBase64)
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
        guard record.algorithm == .p256 else {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: CryptoKitError.incorrectKeySize
            )
        }
        let raw = try await p256Signature(for: message, tag: tag, record: record)
        let rHex = "0x" + hexString(from: raw.prefix(32))
        let sHex = "0x" + hexString(from: raw.suffix(32))
        return (r: rHex, s: sHex)
    }

    public func sign(message: String, address: String) async throws(DeviceSignerError) -> DeviceKeySignature {
        let tag = "\(walletKeyPrefix)\(address)"
        guard let record = keychain.record(tag: tag) else {
            throw DeviceSignerError.keyNotFound
        }
        switch record.algorithm {
        case .p256:
            let raw = try await p256Signature(for: message, tag: tag, record: record)
            return DeviceKeySignature(base64: raw.base64EncodedString(), algorithm: .p256)
        case .mlDSA65, .mlDSA87:
            guard #available(iOS 26, *), let level = MLDSALevel(record.algorithm) else {
                throw DeviceSignerError.keyNotFound
            }
            guard let messageData = Data(base64Encoded: message) else {
                throw DeviceSignerError.invalidMessage
            }
            let unlocked = try await keychain.unlock(tag: tag, record: record)
            do {
                let raw = try SecureEnclaveMLDSA.sign(
                    messageData,
                    with: unlocked.data,
                    level: level,
                    context: unlocked.context
                )
                return DeviceKeySignature(base64: raw.base64EncodedString(), algorithm: record.algorithm)
            } catch {
                throw await keychain.failure(error, of: unlocked)
            }
        }
    }

    private func p256Signature(
        for message: String,
        tag: String,
        record: DeviceKeyRecord
    ) async throws(DeviceSignerError) -> Data {
        guard let messageData = Data(base64Encoded: message) else {
            throw DeviceSignerError.invalidMessage
        }
        let unlocked = try await keychain.unlock(tag: tag, record: record)

        let key: SecureEnclave.P256.Signing.PrivateKey
        do {
            key = try SecureEnclave.P256.Signing.PrivateKey(
                dataRepresentation: unlocked.data,
                authenticationContext: unlocked.context
            )
        } catch {
            throw await keychain.failure(
                .signingFailed(operation: "Secure Enclave key reconstruction", underlyingError: error),
                of: unlocked
            )
        }

        let ecdsaSignature: P256.Signing.ECDSASignature
        do {
            ecdsaSignature = try key.signature(for: messageData)
        } catch {
            throw await keychain.failure(
                .signingFailed(operation: "Secure Enclave signature", underlyingError: error),
                of: unlocked
            )
        }

        // rawRepresentation = 64 bytes: r (32) ‖ s (32)
        return ecdsaSignature.rawRepresentation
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

    // MARK: - Private helper

    private func tag(address: String?, publicKeyBase64: String) -> String {
        address.map { "\(walletKeyPrefix)\($0)" }
            ?? DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64)
    }

    private func publicKeyBase64(of item: KeychainItem) -> String? {
        switch item.algorithm {
        case .p256:
            guard let key = isUsable(item.data) else { return nil }
            return uncompressedPublicKey(from: key.publicKey.rawRepresentation)
        case .mlDSA65, .mlDSA87:
            guard #available(iOS 26, *), let level = MLDSALevel(item.algorithm) else { return nil }
            return SecureEnclaveMLDSA.publicKey(of: item.data, level: level)?.base64EncodedString()
        }
    }

    private func isUsable(_ keyData: Data) -> SecureEnclave.P256.Signing.PrivateKey? {
        let context = LAContext()
        context.interactionNotAllowed = true
        do {
            let key = try SecureEnclave.P256.Signing.PrivateKey(
                dataRepresentation: keyData,
                authenticationContext: context
            )
            _ = try key.signature(for: Data([0x00]))
            return key
        } catch {
            return nil
        }
    }

    private func makeAccessControl(for protection: KeyProtection) throws(DeviceSignerError) -> SecAccessControl {
        let flags: SecAccessControlCreateFlags = protection.requiresBiometrics
            ? [.privateKeyUsage, .biometryCurrentSet]
            : [.privateKeyUsage]
        guard let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            flags,
            nil
        ) else {
            throw DeviceSignerError.keyGenerationFailed
        }
        return accessControl
    }

}

extension SecureEnclaveKeyStorage: DeviceKeyListing {
    package func publicKeys() -> [String] {
        keychain.publicKeys(pendingKeyPolicy: biometricPolicy, reconstructPublicKey: publicKeyBase64(of:))
    }
}
