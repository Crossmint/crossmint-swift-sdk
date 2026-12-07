//
//  SecureEnclaveKeyStorage.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 3/3/26.
//

import CryptoKit
import Foundation
import Security

/// A ``DeviceSignerKeyStorage`` implementation backed by the iOS Secure Enclave.
///
/// Keys are non-extractable P-256 private keys generated and stored directly in the
/// Secure Enclave hardware. Signing operations execute inside the enclave; the raw key
/// material never leaves the chip.
///
/// The `DeviceSignerKeyStorage.default` property selects this implementation automatically
/// when Secure Enclave is available, and falls back to ``KeychainKeyStorage`` when it is not.
public final class SecureEnclaveKeyStorage: DeviceSignerKeyStorage, MultiAlgorithmDeviceKeyStorage {
    private let keychain: DeviceSignerKeychainStorage
    private let biometricPolicy: BiometricPolicy

    /// Creates a Secure Enclave key storage.
    public convenience init() {
        self.init(biometricPolicy: .none)
    }

    init(biometricPolicy: BiometricPolicy) {
        self.biometricPolicy = biometricPolicy
        self.keychain = DeviceSignerKeychainStorage()
    }

    package init(store: any KeychainItemStore) {
        self.biometricPolicy = .none
        self.keychain = DeviceSignerKeychainStorage(store: store)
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
            tag = DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64)
        }

        try keychain.save(key.dataRepresentation, tag: tag)

        return publicKeyBase64
    }

    package func generateKey(
        address: String?,
        algorithms: [DeviceKeyAlgorithm]
    ) async throws(DeviceSignerError) -> String {
        if algorithms.first == .mlDSA65, isAvailable(), #available(iOS 26, *),
           let publicKeyBase64 = try? generateMLDSA65Key(address: address) {
            return publicKeyBase64
        }
        guard algorithms.contains(.p256) else { throw DeviceSignerError.keyGenerationFailed }
        return try await generateKey(address: address)
    }

    @available(iOS 26, *)
    private func generateMLDSA65Key(address: String?) throws(DeviceSignerError) -> String {
        guard let access = makeAccessControl() else { throw DeviceSignerError.keyGenerationFailed }
        let key = try SecureEnclaveMLDSA65.generate(accessControl: access)
        let publicKeyBase64 = key.publicKey.rawRepresentation.base64EncodedString()
        let tag = address.map { "\(walletKeyPrefix)\($0)" }
            ?? DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64)
        try keychain.save(key.dataRepresentation, tag: tag, algorithm: .mlDSA65)
        return publicKeyBase64
    }

    public func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError) {
        try keychain.rename(
            from: DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64),
            to: "\(walletKeyPrefix)\(address)"
        )
    }

    public func getKey(address: String) async -> String? {
        keychain.load(tag: "\(walletKeyPrefix)\(address)").flatMap(publicKeyBase64(of:))
    }

    public func signMessage(
        address: String,
        message: String
    ) async throws(DeviceSignerError) -> (r: String, s: String) {
        guard let item = keychain.load(tag: "\(walletKeyPrefix)\(address)") else {
            throw DeviceSignerError.keyNotFound
        }
        guard item.algorithm == .p256 else {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: CryptoKitError.incorrectKeySize
            )
        }
        let raw = try p256Signature(for: message, keyData: item.data)
        let rHex = "0x" + hexString(from: raw.prefix(32))
        let sHex = "0x" + hexString(from: raw.suffix(32))
        return (r: rHex, s: sHex)
    }

    package func signature(for message: String, address: String) async throws(DeviceSignerError) -> String {
        guard let item = keychain.load(tag: "\(walletKeyPrefix)\(address)") else {
            throw DeviceSignerError.keyNotFound
        }
        guard item.algorithm == .mlDSA65 else {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: CryptoKitError.incorrectKeySize
            )
        }
        guard #available(iOS 26, *) else { throw DeviceSignerError.keyNotFound }
        guard let messageData = Data(base64Encoded: message) else {
            throw DeviceSignerError.invalidMessage
        }
        return try SecureEnclaveMLDSA65.sign(messageData, with: item.data).base64EncodedString()
    }

    package func publicKeys() async -> [String] {
        keychain.publicKeys(reconstructPublicKey: publicKeyBase64(of:))
    }

    private func p256Signature(for message: String, keyData: Data) throws(DeviceSignerError) -> Data {
        let key: SecureEnclave.P256.Signing.PrivateKey
        do {
            key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: keyData)
        } catch {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: error
            )
        }

        guard let messageData = Data(base64Encoded: message) else {
            throw DeviceSignerError.invalidMessage
        }

        let ecdsaSignature: P256.Signing.ECDSASignature
        do {
            ecdsaSignature = try key.signature(for: messageData)
        } catch {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave signature",
                underlyingError: error
            )
        }

        // rawRepresentation = 64 bytes: r (32) ‖ s (32)
        return ecdsaSignature.rawRepresentation
    }

    public func deleteKey(address: String) async throws(DeviceSignerError) {
        try keychain.delete(tag: "\(walletKeyPrefix)\(address)")
    }

    public func deletePendingKey(publicKeyBase64: String) async throws(DeviceSignerError) {
        try keychain.delete(tag: DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKeyBase64))
    }

    public func hasKey(publicKeyBase64: String) -> Bool {
        keychain.hasMatchingKey(publicKeyBase64: publicKeyBase64, reconstructPublicKey: publicKeyBase64(of:))
    }

    // MARK: - Private helper

    private func publicKeyBase64(of item: KeychainItem) -> String? {
        switch item.algorithm {
        case .p256:
            guard let key = isUsable(item.data) else { return nil }
            return uncompressedPublicKey(from: key.publicKey.rawRepresentation)
        case .mlDSA65:
            guard #available(iOS 26, *) else { return nil }
            return SecureEnclaveMLDSA65.publicKey(of: item.data)?.base64EncodedString()
        }
    }

    private func isUsable(_ keyData: Data) -> SecureEnclave.P256.Signing.PrivateKey? {
        do {
            let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: keyData)
            _ = try key.signature(for: Data([0x00]))
            return key
        } catch {
            return nil
        }
    }

    private func makeAccessControl() -> SecAccessControl? {
        let flags: SecAccessControlCreateFlags
        switch biometricPolicy {
        case .none:
            flags = [.privateKeyUsage]
        case .always:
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
