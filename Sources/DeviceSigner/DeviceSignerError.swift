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
    /// The user or the system dismissed the Face ID or Touch ID prompt. Nothing was signed;
    /// the app can offer to try again.
    case biometricCancelled
    /// Face ID or Touch ID didn't recognise the user, or is locked after too many attempts.
    /// The app can fall back to another signer, such as the wallet's recovery signer.
    case biometricFailed
    /// The device has no Face ID or Touch ID enrolled or available, or no passcode set,
    /// so a biometric key can't be created or used. The app can create the key with
    /// ``BiometricPolicy/none`` or use another signer.
    case biometricUnavailable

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
            "Biometric authentication was cancelled."
        case .biometricFailed:
            "Biometric authentication failed."
        case .biometricUnavailable:
            "Biometric authentication is not available on this device."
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
            "Ask the user to try again."
        case .biometricFailed:
            "Ask the user to try again, or to unlock the device with the passcode if biometrics are locked."
        case .biometricUnavailable:
            "Ask the user to set up Face ID or Touch ID, or use a key without biometrics."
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
        case .keyNotFound, .signingFailed: true
        default: false
        }
    }
}
