//
//  DeviceKey.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 08/12/26.
//

/// A device signer key that ``DeviceSignerKeyStorage/generateKey(address:allowing:)`` created.
public struct DeviceKey: Sendable, Hashable {
    /// The raw public key, encoded as base64.
    public let publicKeyBase64: String
    /// The type of the key.
    public let algorithm: DeviceKeyAlgorithm

    /// Creates a key value.
    ///
    /// Use it when your storage implements ``DeviceSignerKeyStorage/generateKey(address:allowing:)``.
    public init(publicKeyBase64: String, algorithm: DeviceKeyAlgorithm) {
        self.publicKeyBase64 = publicKeyBase64
        self.algorithm = algorithm
    }
}
