//
//  DeviceKeySignature.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 08/12/26.
//

/// A signature that ``DeviceSignerKeyStorage/sign(message:address:)`` made.
public struct DeviceKeySignature: Sendable, Hashable {
    /// The raw signature, encoded as base64.
    public let base64: String
    /// The type of the key that made the signature.
    public let algorithm: DeviceKeyAlgorithm
}
