import DeviceSigner
import Foundation
import LocalAuthentication

/// Stands in for Face ID: counts the prompts it would show and fails the way it's told to.
package final class FakeBiometricAuthenticator: BiometricAuthenticator, @unchecked Sendable {
    package var availabilityError: DeviceSignerError?
    package var authenticationError: DeviceSignerError?
    /// The enrolled faces or fingers; change it to simulate a new enrollment.
    package var enrollment: Data? = Data("enrollment-1".utf8)
    package private(set) var prompts = 0
    /// How long the prompt stays up, so concurrent signatures overlap.
    package var promptDuration: TimeInterval = 0
    /// Runs while the prompt is up, before it returns.
    package var whilePrompting: (@Sendable () async -> Void)?

    package init() {}

    package func checkAvailability() throws(DeviceSignerError) {
        if let availabilityError { throw availabilityError }
    }

    package func enrollmentState() -> Data? {
        enrollment
    }

    package func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext {
        prompts += 1
        if promptDuration > 0 {
            try? await Task.sleep(nanoseconds: UInt64(promptDuration * 1_000_000_000))
        }
        if let whilePrompting {
            self.whilePrompting = nil
            await whilePrompting()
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
