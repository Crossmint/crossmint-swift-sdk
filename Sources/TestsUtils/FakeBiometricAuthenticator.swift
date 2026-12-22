//
//  FakeBiometricAuthenticator.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import DeviceSigner
import Foundation
import LocalAuthentication

package final class FakeBiometricAuthenticator: BiometricAuthenticator, @unchecked Sendable {
    package var availabilityError: DeviceSignerError?
    package var authenticationError: DeviceSignerError?
    package var enrolled: Data? = Data("enrollment-1".utf8)

    private let lock = NSLock()
    private var promptCount = 0
    private var holding = false
    private var heldPrompts: [CheckedContinuation<Void, Never>] = []
    private var promptWaiters: [CheckedContinuation<Void, Never>] = []

    package init() {}

    package var prompts: Int {
        locked { promptCount }
    }

    package func checkAvailability() throws(DeviceSignerError) {
        if let availabilityError { throw availabilityError }
    }

    package func enrollment() -> Data? {
        enrolled
    }

    package func authenticate(reason: String) async throws(DeviceSignerError) -> LAContext {
        await withCheckedContinuation { continuation in
            let waiters: [CheckedContinuation<Void, Never>]? = locked {
                promptCount += 1
                guard holding else { return nil }
                heldPrompts.append(continuation)
                defer { promptWaiters = [] }
                return promptWaiters
            }
            guard let waiters else { return continuation.resume() }
            waiters.forEach { $0.resume() }
        }
        if let authenticationError { throw authenticationError }
        return LAContext()
    }

    package func holdPrompts() {
        locked { holding = true }
    }

    package func promptShown() async {
        await withCheckedContinuation { continuation in
            let shown = locked {
                guard heldPrompts.isEmpty else { return true }
                promptWaiters.append(continuation)
                return false
            }
            if shown { continuation.resume() }
        }
    }

    package func releasePrompts() {
        let held = locked {
            holding = false
            defer { heldPrompts = [] }
            return heldPrompts
        }
        held.forEach { $0.resume() }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
