//
//  SecureEnclaveMLDSA.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum MLDSALevel {
    case mlDSA65
    case mlDSA87

    init?(_ algorithm: DeviceKeyAlgorithm) {
        switch algorithm {
        case .mlDSA65: self = .mlDSA65
        case .mlDSA87: self = .mlDSA87
        case .p256: return nil
        }
    }
}

@available(iOS 26, *)
enum SecureEnclaveMLDSA {
    static func generate(
        _ level: MLDSALevel,
        accessControl: SecAccessControl,
        signsProbe: Bool
    ) throws(DeviceSignerError) -> (publicKey: Data, dataRepresentation: Data) {
        let probe = Data(repeating: 0x5a, count: 32)
        let key: (publicKey: Data, dataRepresentation: Data)
        let verified: Bool
        do {
            switch level {
            case .mlDSA65:
                let privateKey = try SecureEnclave.MLDSA65.PrivateKey(accessControl: accessControl)
                verified = try !signsProbe
                    || privateKey.publicKey.isValidSignature(privateKey.signature(for: probe), for: probe)
                key = (privateKey.publicKey.rawRepresentation, privateKey.dataRepresentation)
            case .mlDSA87:
                let privateKey = try SecureEnclave.MLDSA87.PrivateKey(accessControl: accessControl)
                verified = try !signsProbe
                    || privateKey.publicKey.isValidSignature(privateKey.signature(for: probe), for: probe)
                key = (privateKey.publicKey.rawRepresentation, privateKey.dataRepresentation)
            }
        } catch {
            throw DeviceSignerError.keyGenerationFailed
        }
        guard verified else { throw DeviceSignerError.keyGenerationFailed }
        return key
    }

    static func publicKey(of dataRepresentation: Data, level: MLDSALevel) -> Data? {
        switch level {
        case .mlDSA65:
            try? SecureEnclave.MLDSA65.PrivateKey(dataRepresentation: dataRepresentation).publicKey.rawRepresentation
        case .mlDSA87:
            try? SecureEnclave.MLDSA87.PrivateKey(dataRepresentation: dataRepresentation).publicKey.rawRepresentation
        }
    }

    static func sign(
        _ message: Data,
        with dataRepresentation: Data,
        level: MLDSALevel,
        context: LAContext?
    ) throws(DeviceSignerError) -> Data {
        let signature: () throws -> Data
        do {
            switch level {
            case .mlDSA65:
                let key = try SecureEnclave.MLDSA65.PrivateKey(
                    dataRepresentation: dataRepresentation,
                    authenticationContext: context
                )
                signature = { try key.signature(for: message) }
            case .mlDSA87:
                let key = try SecureEnclave.MLDSA87.PrivateKey(
                    dataRepresentation: dataRepresentation,
                    authenticationContext: context
                )
                signature = { try key.signature(for: message) }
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
