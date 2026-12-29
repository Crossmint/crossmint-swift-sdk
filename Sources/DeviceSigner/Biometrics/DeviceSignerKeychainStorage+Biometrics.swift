//
//  DeviceSignerKeychainStorage+Biometrics.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import LocalAuthentication
import OSLog
import Security

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "Biometrics")

enum KeyProtection {
    case none
    case biometrics(enrollment: Data?)

    var requiresBiometrics: Bool {
        if case .biometrics = self { true } else { false }
    }

    func record(algorithm: DeviceKeyAlgorithm, publicKey: String) -> DeviceKeyRecord {
        switch self {
        case .none:
            DeviceKeyRecord(algorithm: algorithm)
        case .biometrics(let enrollment):
            DeviceKeyRecord(
                algorithm: algorithm,
                biometrics: .init(publicKey: publicKey, sessionDuration: nil, enrollment: enrollment)
            )
        }
    }

    func accessControl(adding flags: SecAccessControlCreateFlags = []) throws(DeviceSignerError) -> SecAccessControl {
        guard let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            requiresBiometrics ? flags.union(.biometryCurrentSet) : flags,
            nil
        ) else {
            throw DeviceSignerError.keyGenerationFailed
        }
        return accessControl
    }
}

struct UnlockedKey {
    let data: Data
    let biometrics: DeviceKeyRecord.Biometrics?
    let context: LAContext?
}

extension DeviceSignerKeychainStorage {
    private static let signingReason = "Sign with your wallet"

    func protection(for policy: BiometricPolicy) throws(DeviceSignerError) -> KeyProtection {
        switch policy {
        case .none:
            return .none
        case .always:
            try authenticator.checkAvailability()
            return .biometrics(enrollment: authenticator.enrollment())
        }
    }

    func unlock(tag: String, record: DeviceKeyRecord) async throws(DeviceSignerError) -> UnlockedKey {
        guard let biometrics = record.biometrics else {
            guard let item = load(tag: tag) else { throw .keyNotFound }
            return UnlockedKey(data: item.data, biometrics: nil, context: nil)
        }
        let context = try await authenticate(biometrics: biometrics)
        guard self.record(tag: tag)?.biometrics?.publicKey == biometrics.publicKey else {
            throw .keyNotFound
        }
        guard let item = load(tag: tag, context: context) else {
            throw invalidation(of: biometrics) ?? .keyNotFound
        }
        return UnlockedKey(data: item.data, biometrics: biometrics, context: context)
    }

    func failure(_ error: DeviceSignerError, of key: UnlockedKey) -> DeviceSignerError {
        guard let biometrics = key.biometrics else { return error }
        return invalidation(of: biometrics) ?? error
    }

    private func authenticate(biometrics: DeviceKeyRecord.Biometrics) async throws(DeviceSignerError) -> LAContext {
        do throws(DeviceSignerError) {
            return try await authenticator.authenticate(reason: Self.signingReason)
        } catch .biometricNotEnrolled where biometrics.enrollment != nil {
            logger.warning("Device signer key invalidated: no biometrics are enrolled")
            throw .biometricKeyInvalidated
        }
    }

    private func invalidation(of biometrics: DeviceKeyRecord.Biometrics) -> DeviceSignerError? {
        guard let recorded = biometrics.enrollment,
              let current = authenticator.enrollment(),
              recorded != current else { return nil }
        logger.warning("Device signer key invalidated: the enrolled biometrics changed")
        return .biometricKeyInvalidated
    }
}
