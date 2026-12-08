//
//  SecureEnclaveMLDSA65.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

import CryptoKit
import Foundation
import Security

@available(iOS 26, *)
enum SecureEnclaveMLDSA65 {
    static func generate(
        accessControl: SecAccessControl
    ) throws(DeviceSignerError) -> SecureEnclave.MLDSA65.PrivateKey {
        let key: SecureEnclave.MLDSA65.PrivateKey
        do {
            key = try SecureEnclave.MLDSA65.PrivateKey(accessControl: accessControl)
        } catch {
            throw DeviceSignerError.keyGenerationFailed
        }
        let probe = Data(repeating: 0x5a, count: 32)
        guard let signature = try? key.signature(for: probe),
              key.publicKey.isValidSignature(signature, for: probe) else {
            throw DeviceSignerError.keyGenerationFailed
        }
        return key
    }

    static func publicKey(of dataRepresentation: Data) -> Data? {
        try? SecureEnclave.MLDSA65.PrivateKey(dataRepresentation: dataRepresentation).publicKey.rawRepresentation
    }

    static func sign(_ message: Data, with dataRepresentation: Data) throws(DeviceSignerError) -> Data {
        let key: SecureEnclave.MLDSA65.PrivateKey
        do {
            key = try SecureEnclave.MLDSA65.PrivateKey(dataRepresentation: dataRepresentation)
        } catch {
            throw DeviceSignerError.signingFailed(
                operation: "Secure Enclave key reconstruction",
                underlyingError: error
            )
        }
        do {
            return try key.signature(for: message)
        } catch {
            throw DeviceSignerError.signingFailed(operation: "Secure Enclave signature", underlyingError: error)
        }
    }
}
