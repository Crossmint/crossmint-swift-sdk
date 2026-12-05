import Foundation

/// When Face ID or Touch ID is needed to sign with a device signer key.
///
/// The policy is fixed when the key is created: keys keep the policy they were created with,
/// whatever policy the storage that later signs with them was configured with.
/// Protected keys are bound to the biometrics enrolled at creation, so enrolling a new face or
/// finger makes them unusable and the wallet needs a new device signer.
///
/// Apps that use Face ID must set `NSFaceIDUsageDescription` in their `Info.plist`.
public enum BiometricPolicy: Sendable, Equatable {
    /// No prompt. The key can sign whenever the device is unlocked.
    case none
    /// Face ID or Touch ID on every signature.
    case always

    var requiresBiometrics: Bool {
        self != .none
    }
}
