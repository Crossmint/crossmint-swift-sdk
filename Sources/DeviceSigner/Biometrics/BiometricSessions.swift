//
//  BiometricSessions.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import LocalAuthentication

package struct AuthenticatedContext: @unchecked Sendable {
    let context: LAContext
}

package actor BiometricSessions {
    package static let shared = BiometricSessions()

    private struct Session {
        let publicKey: String
        let context: AuthenticatedContext
        let start: UInt64
        let duration: TimeInterval
    }

    private struct Check {
        let publicKey: String
        let task: Task<Result<AuthenticatedContext, DeviceSignerError>, Never>
    }

    private var sessions: [String: Session] = [:]
    private var checks: [String: Check] = [:]
    private let now: @Sendable () -> UInt64
    private let waitsForCheck: @Sendable () -> Void

    package init(
        now: @escaping @Sendable () -> UInt64 = { clock_gettime_nsec_np(CLOCK_MONOTONIC) },
        waitsForCheck: @escaping @Sendable () -> Void = {}
    ) {
        self.now = now
        self.waitsForCheck = waitsForCheck
    }

    func context(
        tag: String,
        publicKey: String,
        duration: TimeInterval,
        authenticate: @escaping @Sendable () async throws(DeviceSignerError) -> AuthenticatedContext
    ) async throws(DeviceSignerError) -> AuthenticatedContext {
        if let session = sessions[tag], session.publicKey == publicKey, isLive(session) {
            return session.context
        }
        sessions[tag] = nil
        let check: Check
        if let inFlight = checks[tag], inFlight.publicKey == publicKey {
            check = inFlight
        } else {
            check = Check(publicKey: publicKey, task: Task {
                do throws(DeviceSignerError) {
                    return .success(try await authenticate())
                } catch {
                    return .failure(error)
                }
            })
            checks[tag] = check
        }
        waitsForCheck()
        let result = await check.task.value
        guard checks[tag]?.task == check.task else { return try result.get() }
        checks[tag] = nil
        let context = try result.get()
        sessions[tag] = Session(publicKey: publicKey, context: context, start: now(), duration: duration)
        return context
    }

    func end(tag: String) {
        checks[tag] = nil
        sessions[tag] = nil
    }

    func end(tag: String, publicKey: String) {
        if checks[tag]?.publicKey == publicKey { checks[tag] = nil }
        if sessions[tag]?.publicKey == publicKey { sessions[tag] = nil }
    }

    private func isLive(_ session: Session) -> Bool {
        let elapsedSeconds = (Double(now()) - Double(session.start)) / 1_000_000_000
        return elapsedSeconds < session.duration
    }
}
