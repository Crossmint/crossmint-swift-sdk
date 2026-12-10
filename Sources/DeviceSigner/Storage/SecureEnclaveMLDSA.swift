//
//  SecureEnclaveMLDSA.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

import CryptoKit
import Foundation
import Security

@available(iOS 26, *)
enum SecureEnclaveMLDSA {
    static func generate(
        _ algorithm: DeviceKeyAlgorithm,
        accessControl: SecAccessControl
    ) throws(DeviceSignerError) -> (publicKey: Data, dataRepresentation: Data) {
        let probe = Data(repeating: 0x5a, count: 32)
        do {
            switch algorithm {
            case .mlDSA65:
                let key = try SecureEnclave.MLDSA65.PrivateKey(accessControl: accessControl)
                let signature = try key.signature(for: probe)
                guard key.publicKey.isValidSignature(signature, for: probe) else { break }
                return (key.publicKey.rawRepresentation, key.dataRepresentation)
            case .mlDSA87:
                let key = try SecureEnclave.MLDSA87.PrivateKey(accessControl: accessControl)
                let signature = try key.signature(for: probe)
                guard key.publicKey.isValidSignature(signature, for: probe) else { break }
                return (key.publicKey.rawRepresentation, key.dataRepresentation)
            case .p256:
                break
            }
        } catch {}
        throw DeviceSignerError.keyGenerationFailed
    }

    static func publicKey(of dataRepresentation: Data, algorithm: DeviceKeyAlgorithm) -> Data? {
        switch algorithm {
        case .mlDSA65:
            try? SecureEnclave.MLDSA65.PrivateKey(dataRepresentation: dataRepresentation).publicKey.rawRepresentation
        case .mlDSA87:
            try? SecureEnclave.MLDSA87.PrivateKey(dataRepresentation: dataRepresentation).publicKey.rawRepresentation
        case .p256:
            nil
        }
    }

    static func sign(
        _ message: Data,
        with dataRepresentation: Data,
        algorithm: DeviceKeyAlgorithm
    ) throws(DeviceSignerError) -> Data {
        let signature: () throws -> Data
        do {
            switch algorithm {
            case .mlDSA65:
                let key = try SecureEnclave.MLDSA65.PrivateKey(dataRepresentation: dataRepresentation)
                signature = { try key.signature(for: message) }
            case .mlDSA87:
                let key = try SecureEnclave.MLDSA87.PrivateKey(dataRepresentation: dataRepresentation)
                signature = { try key.signature(for: message) }
            case .p256:
                throw CryptoKitError.incorrectKeySize
            }
        } catch {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: error
            )
        }
        do {
            return try signature()
        } catch {
            throw DeviceSignerError.signingFailed(operation: "Secure Enclave signature", underlyingError: error)
        }
    }
}
