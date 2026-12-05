import Foundation
import LocalAuthentication
import OSLog

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "Biometrics")

package protocol BiometricAuthenticator: Sendable {
    /// Checks, without a prompt, that Face ID or Touch ID can be used.
    func checkAvailability() throws(DeviceSignerError)
    /// Shows the biometric prompt and returns the context that passed it.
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

    package func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext {
        let context = LAContext()
        // The key only accepts biometrics, so the passcode fallback button would always fail.
        context.localizedFallbackTitle = ""
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
            return context
        } catch {
            let deviceSignerError = Self.deviceSignerError(from: error as NSError)
            logger.notice("Biometric authentication did not pass: \(deviceSignerError.code, privacy: .public)")
            throw deviceSignerError
        }
    }

    static func deviceSignerError(from error: NSError?) -> DeviceSignerError {
        guard let error, error.domain == LAErrorDomain else { return .biometricFailed }
        switch LAError.Code(rawValue: error.code) {
        case .userCancel, .systemCancel, .appCancel, .userFallback:
            return .biometricCancelled
        case .biometryNotEnrolled, .biometryNotAvailable, .passcodeNotSet:
            return .biometricUnavailable
        default:
            return .biometricFailed
        }
    }
}

/// Biometric checks still within their session, shared by every storage so that a session
/// started through one storage instance covers signatures made through another.
package final class BiometricSessions: @unchecked Sendable {
    package static let shared = BiometricSessions()

    private let lock = NSLock()
    private var sessions: [String: (context: LAContext, expiresAt: Date)] = [:]
    private let now: @Sendable () -> Date

    package init(now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
    }

    func context(for tag: String) -> LAContext? {
        lock.lock()
        defer { lock.unlock() }
        guard let session = sessions[tag] else { return nil }
        guard session.expiresAt > now() else {
            sessions[tag] = nil
            session.context.invalidate()
            return nil
        }
        return session.context
    }

    func start(_ context: LAContext, for tag: String, duration: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        sessions[tag] = (context, now().addingTimeInterval(duration))
    }

    func end(for tag: String) {
        lock.lock()
        defer { lock.unlock() }
        sessions.removeValue(forKey: tag)?.context.invalidate()
    }
}
