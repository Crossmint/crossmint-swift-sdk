import Foundation
import LocalAuthentication

/// When Face ID or Touch ID is needed to sign with a device signer key.
///
/// The policy is fixed when the key is created: keys keep the policy they were created with,
/// whatever policy the storage that later signs with them was configured with.
/// Protected keys are bound to the biometrics enrolled at creation. Once a face or finger is
/// added or removed, signing throws ``DeviceSignerError/biometricKeyInvalidated`` without a
/// prompt, lookups stop returning the key, and the wallet needs a new device signer.
///
/// Apps that use Face ID must set `NSFaceIDUsageDescription` in their `Info.plist`.
public enum BiometricPolicy: Sendable, Equatable {
    /// No prompt. The key can sign whenever the device is unlocked.
    case none
    /// Face ID or Touch ID on every signature.
    case always
    /// One Face ID or Touch ID check lets the key sign for `duration` seconds.
    ///
    /// Longer durations, including `.infinity`, are capped at ``maximumSessionDuration``
    /// (300 seconds), the longest reuse iOS allows for a biometric check. A duration of zero
    /// or less, or `.nan`, behaves like ``always``.
    /// The session also ends when the app quits or a signature fails.
    case session(duration: TimeInterval)

    /// The longest session iOS allows: `LATouchIDAuthenticationMaximumAllowableReuseDuration`.
    public static let maximumSessionDuration: TimeInterval = LATouchIDAuthenticationMaximumAllowableReuseDuration

    var requiresBiometrics: Bool {
        self != .none
    }

    /// How long one check lasts, or `nil` when every signature needs its own.
    var sessionDuration: TimeInterval? {
        guard case .session(let duration) = self, duration > 0 else { return nil }
        return min(duration, Self.maximumSessionDuration)
    }
}
