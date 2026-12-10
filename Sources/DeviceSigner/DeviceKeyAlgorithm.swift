//
//  DeviceKeyAlgorithm.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

/// The type of a device signer key.
public enum DeviceKeyAlgorithm: String, Sendable, Hashable, CaseIterable {
    /// An ECDSA key on the P-256 curve.
    ///
    /// The public key has 65 bytes: 0x04, then x, then y.
    /// The signature has 64 bytes: r, then s.
    case p256
    /// An ML-DSA-65 key.
    ///
    /// The public key has 1952 bytes. The signature has 3309 bytes.
    case mlDSA65
    /// An ML-DSA-87 key.
    ///
    /// The public key has 2592 bytes. The signature has 4627 bytes.
    case mlDSA87

    package var publicKeyByteCount: Int {
        switch self {
        case .p256: 65
        case .mlDSA65: 1952
        case .mlDSA87: 2592
        }
    }

    package init?(publicKeyByteCount: Int) {
        guard let algorithm = Self.allCases.first(where: { $0.publicKeyByteCount == publicKeyByteCount }) else {
            return nil
        }
        self = algorithm
    }
}
