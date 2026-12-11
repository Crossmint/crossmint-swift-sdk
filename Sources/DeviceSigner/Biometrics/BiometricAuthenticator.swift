//
//  BiometricAuthenticator.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import LocalAuthentication
import OSLog

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "Biometrics")

package protocol BiometricAuthenticator: Sendable {
    func checkAvailability() throws(DeviceSignerError)
    func enrollment() -> Data?
    func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext
}

package struct SystemBiometricAuthenticator: BiometricAuthenticator {
    package init() {}

    package func checkAvailability() throws(DeviceSignerError) {
        var error: NSError?
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            throw Self.deviceSignerError(from: error)
        }
    }

    package func enrollment() -> Data? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return context.evaluatedPolicyDomainState
    }

    package func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
            return context
        } catch {
            let deviceSignerError = Self.deviceSignerError(from: error as NSError)
            logger.notice("Biometric check did not pass: \(deviceSignerError.code, privacy: .public)")
            throw deviceSignerError
        }
    }

    static func deviceSignerError(from error: NSError?) -> DeviceSignerError {
        guard let error, error.domain == LAErrorDomain else { return .biometricFailed }
        switch LAError.Code(rawValue: error.code) {
        case .userCancel, .systemCancel, .appCancel, .userFallback:
            return .biometricCancelled
        case .biometryNotEnrolled:
            return .biometricNotEnrolled
        case .biometryNotAvailable, .passcodeNotSet:
            return .biometricUnavailable
        default:
            return .biometricFailed
        }
    }
}
