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
///
/// Apps that use Face ID must set `NSFaceIDUsageDescription` in their `Info.plist`.
public enum BiometricPolicy: Sendable, Equatable {
    /// No prompt. The key signs whenever the device is unlocked.
    case none
    /// Face ID or Touch ID for each signature.
    case always
}
