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

    /// Creates a signature value.
    ///
    /// Use it when your storage implements ``DeviceSignerKeyStorage/sign(message:address:)``.
    public init(base64: String, algorithm: DeviceKeyAlgorithm) {
        self.base64 = base64
        self.algorithm = algorithm
    }
}
