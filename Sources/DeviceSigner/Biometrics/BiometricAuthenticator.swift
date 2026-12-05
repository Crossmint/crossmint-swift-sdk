import Foundation
import LocalAuthentication
import OSLog

private let logger = Logger(subsystem: "com.crossmint.devicesigner", category: "Biometrics")

package protocol BiometricAuthenticator: Sendable {
    /// Checks, without a prompt, that Face ID or Touch ID can be used.
    func checkAvailability() throws(DeviceSignerError)
    /// The current set of enrolled faces or fingers, read without a prompt. `nil` when unknown.
    func enrollmentState() -> Data?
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

    package func enrollmentState() -> Data? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        // Changes whenever a face or finger is added or removed, as does a `.biometryCurrentSet` key.
        return context.evaluatedPolicyDomainState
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
        case .biometryNotEnrolled:
            return .biometricNotEnrolled
        case .biometryNotAvailable, .passcodeNotSet:
            return .biometricUnavailable
        default:
            return .biometricFailed
        }
    }
}

/// A context that passed a biometric check. `LAContext` is not marked `Sendable`; the SDK
/// never changes one after its check, it only hands it to the Keychain or the Secure Enclave.
package struct AuthenticatedContext: @unchecked Sendable {
    let context: LAContext
}

/// Biometric checks still within their session, shared by every storage so that a session
/// started through one storage instance covers signatures made through another.
///
/// A session belongs to the key that started it: a replaced key under the same tag never
/// reuses it. Concurrent signatures for the same key share one check.
package actor BiometricSessions {
    package static let shared = BiometricSessions()

    private struct Session {
        let publicKey: String
        let context: AuthenticatedContext
        let expiresAt: UInt64
    }

    private var sessions: [String: Session] = [:]
    private var checks: [String: (publicKey: String, task: Task<AuthenticatedContext, Error>)] = [:]
    private let now: @Sendable () -> UInt64

    /// - Parameter now: Nanoseconds on a clock that changing the device time does not move.
    package init(now: @escaping @Sendable () -> UInt64 = { clock_gettime_nsec_np(CLOCK_MONOTONIC) }) {
        self.now = now
    }

    func context(
        tag: String,
        publicKey: String,
        duration: TimeInterval,
        authenticate: @escaping @Sendable () async throws(DeviceSignerError) -> AuthenticatedContext
    ) async throws(DeviceSignerError) -> AuthenticatedContext {
        if let session = sessions.removeValue(forKey: tag) {
            if session.publicKey == publicKey, session.expiresAt > now() {
                sessions[tag] = session
                return session.context
            }
            session.context.context.invalidate()
        }
        let task: Task<AuthenticatedContext, Error>
        if let check = checks[tag], check.publicKey == publicKey {
            task = check.task
        } else {
            task = Task { try await authenticate() }
            checks[tag] = (publicKey, task)
        }
        let result = await task.result
        // Only the caller that still owns the check records it: after `end(tag:)` or a newer
        // check, a late result must not become the session.
        let ownsCheck = checks[tag]?.task == task
        if ownsCheck {
            checks[tag] = nil
        }
        switch result {
        case .success(let context) where !ownsCheck:
            return context
        case .success(let context):
            sessions[tag] = Session(
                publicKey: publicKey,
                context: context,
                expiresAt: now() + UInt64(duration * 1_000_000_000)
            )
            return context
        case .failure(let error):
            throw error as? DeviceSignerError ?? .biometricFailed
        }
    }

    func end(tag: String) {
        checks[tag] = nil
        sessions.removeValue(forKey: tag)?.context.context.invalidate()
    }
}
