import DeviceSigner
import Foundation
import LocalAuthentication

/// Stands in for Face ID: counts the prompts it would show and fails the way it's told to.
package final class FakeBiometricAuthenticator: BiometricAuthenticator, @unchecked Sendable {
    package var availabilityError: DeviceSignerError?
    package var authenticationError: DeviceSignerError?
    package private(set) var prompts = 0
    /// How long the prompt stays up, so tests can act while it waits.
    package var promptDuration: TimeInterval = 0

    package init() {}

    package func checkAvailability() throws(DeviceSignerError) {
        if let availabilityError { throw availabilityError }
    }

    package func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext {
        prompts += 1
        if promptDuration > 0 {
            try? await Task.sleep(nanoseconds: UInt64(promptDuration * 1_000_000_000))
        }
        if let authenticationError { throw authenticationError }
        return LAContext()
    }
}

/// A clock the test moves by hand.
package final class TestClock: @unchecked Sendable {
    package private(set) var now: UInt64 = 1_000_000_000_000

    package init() {}

    package func advance(by seconds: TimeInterval) {
        now += UInt64(seconds * 1_000_000_000)
    }
}
