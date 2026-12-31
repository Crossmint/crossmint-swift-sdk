//
//  DeviceSignerKeyStorage.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 3/3/26.
//

import CryptoKit
import Foundation
import Security

#if canImport(UIKit)
import UIKit
#endif

/// Storage abstraction for device signer keys.
///
/// Manages the full lifecycle of a signing key tied to a wallet address:
/// generation, retrieval, signing, and deletion.
///
/// Storages that only create P-256 keys can rely on the default implementations of
/// ``generateKey(address:allowing:)`` and ``sign(message:address:)``.
public protocol DeviceSignerKeyStorage: Sendable {
    /// Returns `true` if this storage backend is available on the current device.
    func isAvailable() -> Bool

    /// Generates a new P-256 signing key and stores it in the Keychain.
    ///
    /// - Parameter address: The wallet address to associate the key with.
    ///   Pass `nil` when the address is not yet known (e.g., before wallet creation).
    ///   Call ``mapAddressToKey(address:publicKeyBase64:)`` once the address is available.
    /// - Returns: The 65-byte uncompressed public key (0x04 ‖ x ‖ y), encoded as a base64 string.
    func generateKey(address: String?) async throws(DeviceSignerError) -> String

    /// Creates a key of the first type in the list that this device supports.
    ///
    /// - Parameters:
    ///   - address: The wallet address for the key. Pass `nil` before the wallet has an address.
    ///     Then call ``mapAddressToKey(address:publicKeyBase64:)``.
    ///   - algorithms: The key types that the wallet accepts, in order of preference.
    /// - Returns: The new key and its type.
    /// - Throws: ``DeviceSignerError/keyGenerationFailed`` when this device supports no type in the list.
    func generateKey(
        address: String?,
        allowing algorithms: [DeviceKeyAlgorithm]
    ) async throws(DeviceSignerError) -> DeviceKey

    /// Associates a previously generated pending key with a wallet address.
    ///
    /// Call this after wallet creation to rename the Keychain item from the pending tag
    /// to the wallet-address tag.
    ///
    /// - Parameters:
    ///   - address: The on-chain wallet address.
    ///   - publicKeyBase64: The base64-encoded public key returned by ``generateKey(address:)``
    ///     or ``generateKey(address:allowing:)``.
    func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError)

    /// Returns the base64-encoded public key for the given wallet address, or `nil` if not found.
    func getKey(address: String) async -> String?

    /// Signs a base64-encoded message using the key for the given wallet address.
    ///
    /// - Parameters:
    ///   - address: The wallet address whose key should be used.
    ///   - message: The message to sign, base64-encoded.
    /// - Returns: The ECDSA signature components as hex strings prefixed with `"0x"`.
    func signMessage(
        address: String,
        message: String
    ) async throws(DeviceSignerError) -> (r: String, s: String)

    /// Signs a message with the key of a wallet address.
    ///
    /// - Parameters:
    ///   - message: The message to sign, encoded as base64.
    ///   - address: The wallet address of the key.
    /// - Returns: The raw signature and the type of the key that made it.
    func sign(message: String, address: String) async throws(DeviceSignerError) -> DeviceKeySignature

    /// Deletes the signing key for the given wallet address from the Keychain.
    func deleteKey(address: String) async throws(DeviceSignerError)

    /// Deletes a pending key that was never mapped to a wallet address.
    func deletePendingKey(publicKeyBase64: String) async throws(DeviceSignerError)

    /// Returns `true` if the given public key belongs to a key stored on this device,
    /// whether as a pending key or as a key already mapped to a wallet address.
    ///
    /// Use this during wallet initialisation to check whether any of the wallet's registered
    /// device signers belongs to the current device.
    ///
    /// - Parameter publicKeyBase64: The base64-encoded public key.
    func hasKey(publicKeyBase64: String) -> Bool

    /// Saves the locator of the device signer that this device registered on a wallet.
    ///
    /// After this device loses its key, the SDK reads the locator to find the old device signer and remove it.
    /// The locator contains only public data. It is not a secret.
    /// Keep the locator when ``deleteKey(address:)`` deletes the key.
    ///
    /// The default implementation does nothing. Then the SDK does not know the old device signer of this device.
    ///
    /// - Parameters:
    ///   - locator: The locator of the device signer, for example `"device:<pubkey>"`.
    ///   - address: The wallet address of the device signer.
    func saveSignerLocator(_ locator: String, address: String) async throws(DeviceSignerError)

    /// Returns the locator that ``saveSignerLocator(_:address:)`` saved for a wallet address.
    ///
    /// The locator contains only public data. It is not a secret.
    /// The default implementation returns `nil`.
    ///
    /// - Parameter address: The wallet address of the device signer.
    /// - Returns: The saved locator, or `nil` if there is no saved locator.
    func savedSignerLocator(address: String) async -> String?

    /// A human-readable name for this device, used to label the device signer in the API.
    @MainActor var deviceName: String { get }
}

package protocol DeviceKeyListing: DeviceSignerKeyStorage {
    func publicKeys() -> [String]
}

extension DeviceSignerKeyStorage {
    @MainActor public var deviceName: String {
        #if canImport(UIKit)
        "\(UIDevice.current.name) (\(UIDevice.current.systemName))"
        #else
        "Unknown Device"
        #endif
    }
}

extension DeviceSignerKeyStorage {
    public func saveSignerLocator(_ locator: String, address: String) async throws(DeviceSignerError) {}

    public func savedSignerLocator(address: String) async -> String? { nil }
}

extension DeviceSignerKeyStorage {
    public func generateKey(
        address: String?,
        allowing algorithms: [DeviceKeyAlgorithm]
    ) async throws(DeviceSignerError) -> DeviceKey {
        guard algorithms.contains(.p256) else { throw DeviceSignerError.keyGenerationFailed }
        return DeviceKey(publicKeyBase64: try await generateKey(address: address), algorithm: .p256)
    }

    public func sign(message: String, address: String) async throws(DeviceSignerError) -> DeviceKeySignature {
        let signature = try await signMessage(address: address, message: message)
        guard let r = scalar(fromHex: signature.r), let s = scalar(fromHex: signature.s) else {
            throw DeviceSignerError.signingFailed(
                operation: "Signature encoding",
                underlyingError: CryptoKitError.incorrectParameterSize
            )
        }
        return DeviceKeySignature(base64: (r + s).base64EncodedString(), algorithm: .p256)
    }

    private func scalar(fromHex hex: String) -> Data? {
        let digits = Array(hex.hasPrefix("0x") ? hex.dropFirst(2) : Substring(hex))
        guard digits.count == 64 else { return nil }
        var bytes = Data(capacity: 32)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[index...index + 1]), radix: 16) else { return nil }
            bytes.append(byte)
        }
        return bytes
    }
}

extension DeviceSignerKeyStorage {
    var walletKeyPrefix: String { "crossmint.device.wallet." }

    func uncompressedPublicKey(from rawRepresentation: Data) -> String {
        (Data([0x04]) + rawRepresentation).base64EncodedString()
    }

    func hexString<D: DataProtocol>(from data: D) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
