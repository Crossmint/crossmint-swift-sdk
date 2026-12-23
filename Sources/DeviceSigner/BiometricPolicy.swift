//
//  BiometricPolicy.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 3/3/26.
//

import Foundation

/// When Face ID or Touch ID is necessary to sign with a device signer key.
///
/// The storage sets the policy of a key when it creates the key.
/// The key keeps that policy, even if you later pass a different policy to the storage.
/// The policy applies to P-256, ML-DSA-65 and ML-DSA-87 keys. Key creation never shows a prompt.
///
/// Apps that use Face ID must set `NSFaceIDUsageDescription` in their `Info.plist`.
public enum BiometricPolicy: Sendable, Equatable {
    /// No prompt. The key signs whenever the device is unlocked.
    case none
    /// Face ID or Touch ID for each signature.
    case always
    /// One Face ID or Touch ID check lets the key sign for `biometricExpirationTime` seconds without a new prompt.
    ///
    /// `biometricExpirationTime` must be a finite number of seconds greater than 0. Otherwise key creation throws
    /// ``DeviceSignerError/invalidBiometricPolicy``. The session also ends when the app quits,
    /// when a signature fails, and when the key is deleted or replaced.
    case session(biometricExpirationTime: TimeInterval)
}
