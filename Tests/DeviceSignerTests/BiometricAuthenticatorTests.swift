//
//  BiometricAuthenticatorTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import LocalAuthentication
import Testing
@testable import DeviceSigner

@Suite("LocalAuthentication errors as device signer errors")
struct BiometricAuthenticatorTests {
    @Test(arguments: [
        (LAError.Code.userCancel, DeviceSignerError.biometricCancelled),
        (.systemCancel, .biometricCancelled),
        (.appCancel, .biometricCancelled),
        (.userFallback, .biometricCancelled),
        (.biometryNotEnrolled, .biometricNotEnrolled),
        (.biometryNotAvailable, .biometricUnavailable),
        (.passcodeNotSet, .biometricUnavailable),
        (.authenticationFailed, .biometricFailed),
        (.biometryLockout, .biometricFailed)
    ])
    func reportsEachLocalAuthenticationError(code: LAError.Code, expected: DeviceSignerError) {
        let error = NSError(domain: LAErrorDomain, code: code.rawValue)

        #expect(SystemBiometricAuthenticator.deviceSignerError(from: error) == expected)
    }

    @Test func reportsAnErrorFromAnotherDomainAsAFailedCheck() {
        let error = NSError(domain: NSOSStatusErrorDomain, code: Int(errSecAuthFailed))

        #expect(SystemBiometricAuthenticator.deviceSignerError(from: error) == .biometricFailed)
        #expect(SystemBiometricAuthenticator.deviceSignerError(from: nil) == .biometricFailed)
    }
}
