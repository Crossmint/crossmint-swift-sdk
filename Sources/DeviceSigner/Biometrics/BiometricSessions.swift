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

    private enum Entry {
        case checking(Check)
        case active(Session)

        var publicKey: String {
            switch self {
            case .checking(let check): check.publicKey
            case .active(let session): session.publicKey
            }
        }
    }

    private var entries: [String: Entry] = [:]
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
        let check: Check
        switch entries[tag] {
        case .active(let session) where session.publicKey == publicKey && isLive(session):
            return session.context
        case .checking(let inFlight) where inFlight.publicKey == publicKey:
            check = inFlight
        default:
            check = Check(publicKey: publicKey, task: Task {
                do throws(DeviceSignerError) {
                    return .success(try await authenticate())
                } catch {
                    return .failure(error)
                }
            })
            entries[tag] = .checking(check)
        }
        waitsForCheck()
        let result = await check.task.value
        guard case .checking(let current) = entries[tag], current.task == check.task else {
            return try result.get()
        }
        entries[tag] = nil
        let context = try result.get()
        entries[tag] = .active(Session(publicKey: publicKey, context: context, start: now(), duration: duration))
        return context
    }

    func end(tag: String) {
        entries[tag] = nil
    }

    func end(tag: String, publicKey: String) {
        if entries[tag]?.publicKey == publicKey { entries[tag] = nil }
    }

    private func isLive(_ session: Session) -> Bool {
        let elapsedSeconds = (Double(now()) - Double(session.start)) / 1_000_000_000
        return elapsedSeconds < session.duration
    }
}
