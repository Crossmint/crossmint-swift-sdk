//
//  DeviceSignerError.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 4/3/26.
//

import Foundation

/// Errors that can occur during device signer operations.
public enum DeviceSignerError: Error, Sendable {
    /// No key found in storage for the given wallet address.
    case keyNotFound
    /// Key generation failed.
    case keyGenerationFailed
    /// The signer failed to sign the message.
    /// `operation` is the step that failed.
    /// `underlyingError` is the error from CryptoKit or the Security framework.
    case signingFailed(operation: String, underlyingError: Error)
    /// A Keychain operation failed. The associated value is the `OSStatus` error code.
    case storageError(OSStatus)
    /// The message to sign could not be decoded.
    case invalidMessage
    /// The user or the system closed the Face ID or Touch ID prompt. Nothing was signed.
    case biometricCancelled
    /// Face ID or Touch ID did not recognize the user, or it is locked after too many attempts.
    case biometricFailed
    /// The device cannot use Face ID or Touch ID. It has no biometric hardware, no passcode,
    /// or the user denied the app access.
    case biometricUnavailable
    /// The device supports Face ID or Touch ID, but no face or finger is enrolled.
    case biometricNotEnrolled
    /// A face or finger was added or removed after the key was created. The key cannot sign again.
    ///
    /// Call `recover()` on the wallet to register a new device signer key.
    case biometricKeyInvalidated
    /// The biometric policy is not valid. The `biometricExpirationTime` of a session must be more than 0 and at most 300 seconds.
    case invalidBiometricPolicy

    public var code: String {
        switch self {
        case .keyNotFound:          "DEVICE_SIGNER_KEY_NOT_FOUND"
        case .keyGenerationFailed:  "DEVICE_SIGNER_KEY_GENERATION_FAILED"
        case .signingFailed:        "DEVICE_SIGNER_SIGNING_FAILED"
        case .storageError:         "DEVICE_SIGNER_STORAGE_ERROR"
        case .invalidMessage:       "DEVICE_SIGNER_INVALID_MESSAGE"
        case .biometricCancelled:   "DEVICE_SIGNER_BIOMETRIC_CANCELLED"
        case .biometricFailed:      "DEVICE_SIGNER_BIOMETRIC_FAILED"
        case .biometricUnavailable: "DEVICE_SIGNER_BIOMETRIC_UNAVAILABLE"
        case .biometricNotEnrolled: "DEVICE_SIGNER_BIOMETRIC_NOT_ENROLLED"
        case .biometricKeyInvalidated: "DEVICE_SIGNER_BIOMETRIC_KEY_INVALIDATED"
        case .invalidBiometricPolicy: "DEVICE_SIGNER_INVALID_BIOMETRIC_POLICY"
        }
    }

    public var message: String {
        switch self {
        case .keyNotFound:
            "No device signer key found for this wallet."
        case .keyGenerationFailed:
            "Failed to generate a device signer key."
        case .signingFailed(let operation, let underlyingError):
            "Failed to sign the message with the device signer key. "
                + "\(operation) failed: \(underlyingError)"
        case .storageError(let status):
            "Keychain operation failed with status \(status)."
        case .invalidMessage:
            "The message to sign could not be decoded."
        case .biometricCancelled:
            "The Face ID or Touch ID prompt was closed before the user was verified."
        case .biometricFailed:
            "Face ID or Touch ID did not verify the user."
        case .biometricUnavailable:
            "Face ID and Touch ID are not available on this device."
        case .biometricNotEnrolled:
            "No face or finger is enrolled for Face ID or Touch ID on this device."
        case .biometricKeyInvalidated:
            "The device signer key cannot sign because a face or finger was added or removed."
        case .invalidBiometricPolicy:
            "The biometricExpirationTime of a biometric session must be more than 0 and at most 300 seconds."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .keyNotFound:
            "The wallet may need to re-register a device signer."
        case .keyGenerationFailed:
            "Ensure the device has sufficient storage and the app has Keychain access."
        case .storageError:
            "Ensure the app has Keychain entitlements and the device is unlocked."
        case .biometricCancelled:
            "Let the user try again."
        case .biometricFailed:
            "Let the user try again, or use another signer of the wallet. "
                + "If Face ID or Touch ID is locked, the user must enter the device passcode to unlock it."
        case .biometricUnavailable:
            "Use BiometricPolicy.none on this device, or another signer."
        case .biometricNotEnrolled:
            "Ask the user to set up Face ID or Touch ID, or use BiometricPolicy.none on this device."
        case .biometricKeyInvalidated:
            "Call recover() on the wallet to register a new device signer key."
        case .invalidBiometricPolicy:
            "Pass a biometricExpirationTime of more than 0 and at most 300 seconds, or use BiometricPolicy.always."
        case .signingFailed, .invalidMessage:
            nil
        }
    }

    /// The original error from the underlying signing operation. Returns `nil` if there is no such error.
    public var underlyingError: Error? {
        switch self {
        case .signingFailed(_, let underlyingError): underlyingError
        default: nil
        }
    }
}

extension DeviceSignerError: Equatable {
    public static func == (lhs: DeviceSignerError, rhs: DeviceSignerError) -> Bool {
        switch (lhs, rhs) {
        case let (.signingFailed(lhsOperation, _), .signingFailed(rhsOperation, _)):
            lhsOperation == rhsOperation
        case let (.storageError(lhsStatus), .storageError(rhsStatus)):
            lhsStatus == rhsStatus
        default:
            lhs.code == rhs.code
        }
    }
}

extension DeviceSignerError {
    /// The stored key cannot sign any more: missing, or present but unusable by the Secure Enclave.
    package var isKeyLoss: Bool {
        switch self {
        case .keyNotFound, .signingFailed, .biometricKeyInvalidated: true
        default: false
        }
    }
}
