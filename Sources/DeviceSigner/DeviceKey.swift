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
}
