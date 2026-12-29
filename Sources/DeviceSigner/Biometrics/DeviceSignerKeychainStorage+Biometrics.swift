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
    case biometrics(sessionDuration: TimeInterval?, enrollment: Data?)

    var requiresBiometrics: Bool {
        if case .biometrics = self { true } else { false }
    }

    func record(algorithm: DeviceKeyAlgorithm, publicKey: String) -> DeviceKeyRecord {
        switch self {
        case .none:
            DeviceKeyRecord(algorithm: algorithm)
        case .biometrics(let sessionDuration, let enrollment):
            DeviceKeyRecord(
                algorithm: algorithm,
                biometrics: .init(publicKey: publicKey, sessionDuration: sessionDuration, enrollment: enrollment)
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
    let tag: String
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
            return .biometrics(sessionDuration: nil, enrollment: authenticator.enrollment())
        case .session(let duration):
            guard duration.isFinite, duration > 0 else { throw .invalidBiometricPolicy }
            try authenticator.checkAvailability()
            return .biometrics(sessionDuration: duration, enrollment: authenticator.enrollment())
        }
    }

    func unlock(tag: String, record: DeviceKeyRecord) async throws(DeviceSignerError) -> UnlockedKey {
        guard let biometrics = record.biometrics else {
            guard let item = load(tag: tag) else { throw .keyNotFound }
            return UnlockedKey(tag: tag, data: item.data, biometrics: nil, context: nil)
        }
        let context = try await authenticate(tag: tag, biometrics: biometrics)
        guard self.record(tag: tag)?.biometrics?.publicKey == biometrics.publicKey else {
            await sessions.end(tag: tag, publicKey: biometrics.publicKey)
            throw .keyNotFound
        }
        guard let item = load(tag: tag, context: context) else {
            await sessions.end(tag: tag, publicKey: biometrics.publicKey)
            throw invalidation(of: biometrics) ?? .keyNotFound
        }
        return UnlockedKey(tag: tag, data: item.data, biometrics: biometrics, context: context)
    }

    func failure(_ error: DeviceSignerError, of key: UnlockedKey) async -> DeviceSignerError {
        guard let biometrics = key.biometrics else { return error }
        await sessions.end(tag: key.tag, publicKey: biometrics.publicKey)
        return invalidation(of: biometrics) ?? error
    }

    func endSession(tag: String) async {
        await sessions.end(tag: tag)
    }

    private func authenticate(
        tag: String,
        biometrics: DeviceKeyRecord.Biometrics
    ) async throws(DeviceSignerError) -> LAContext {
        let authenticator = authenticator
        let recordedEnrollment = biometrics.enrollment != nil
        let check: @Sendable () async throws(DeviceSignerError) -> AuthenticatedContext = {
            () async throws(DeviceSignerError) -> AuthenticatedContext in
            do throws(DeviceSignerError) {
                return AuthenticatedContext(context: try await authenticator.authenticate(reason: Self.signingReason))
            } catch {
                if case .biometricNotEnrolled = error, recordedEnrollment {
                    logger.warning("Device signer key invalidated: no biometrics are enrolled")
                    throw DeviceSignerError.biometricKeyInvalidated
                }
                throw error
            }
        }
        guard let duration = biometrics.sessionDuration else {
            return try await check().context
        }
        return try await sessions.context(
            tag: tag,
            publicKey: biometrics.publicKey,
            duration: duration,
            authenticate: check
        ).context
    }

    private func invalidation(of biometrics: DeviceKeyRecord.Biometrics) -> DeviceSignerError? {
        guard let recorded = biometrics.enrollment,
              let current = authenticator.enrollment(),
              recorded != current else { return nil }
        logger.warning("Device signer key invalidated: the enrolled biometrics changed")
        return .biometricKeyInvalidated
    }
}
