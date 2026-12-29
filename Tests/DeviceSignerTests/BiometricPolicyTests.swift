//
//  BiometricPolicyTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import Security
import Testing
import TestsUtils
@testable import DeviceSigner

private final class CheckWaiters: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func add() {
        lock.lock()
        count += 1
        let reached = waiters.filter { $0.count <= count }
        waiters.removeAll { $0.count <= count }
        lock.unlock()
        reached.forEach { $0.continuation.resume() }
    }

    func reach(_ target: Int) async {
        await withCheckedContinuation { continuation in
            lock.lock()
            let reached = count >= target
            if !reached { waiters.append((target, continuation)) }
            lock.unlock()
            if reached { continuation.resume() }
        }
    }
}

private final class TestClock: @unchecked Sendable {
    private(set) var now: UInt64 = 1_000_000_000_000

    func advance(by seconds: TimeInterval) {
        now += UInt64(seconds * 1_000_000_000)
    }
}

@Suite("Device keys under a biometric policy")
struct BiometricPolicyTests {
    private let address = UUID().uuidString
    private let message = Data(UUID().uuidString.utf8).base64EncodedString()
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()
    private let clock = TestClock()
    private let checkWaiters = CheckWaiters()
    private let sessions: BiometricSessions

    init() {
        sessions = BiometricSessions(
            now: { [clock] in clock.now }, waitsForCheck: { [checkWaiters] in checkWaiters.add() }
        )
    }

    private var walletTag: String { InMemoryKeychainItemStore.walletTag(address: address) }

    private func storage(_ policy: BiometricPolicy) -> KeychainKeyStorage {
        .inMemory(store, biometricPolicy: policy, authenticator: authenticator, sessions: sessions)
    }

    private func storageWithKey(_ policy: BiometricPolicy) async throws(DeviceSignerError) -> KeychainKeyStorage {
        let storage = storage(policy)
        _ = try await storage.generateKey(address: address)
        return storage
    }

    private func sign(_ storage: KeychainKeyStorage) async throws(DeviceSignerError) -> (r: String, s: String) {
        try await storage.signMessage(address: address, message: message)
    }

    private func verifies(_ signature: (r: String, s: String), _ publicKey: String) -> Bool {
        P256SignatureCheck.verifies(r: signature.r, s: signature.s, publicKeyBase64: publicKey, messageBase64: message)
    }

    private func saveEnclaveKey(tag: String) throws {
        let record = DeviceKeyRecord(
            algorithm: .p256,
            biometrics: .init(publicKey: "BAAA", sessionDuration: nil, enrollment: authenticator.enrolled)
        )
        try store.save(KeychainItem(data: Data("enclave-key".utf8), record: record), tag: tag, accessControl: nil)
    }

    private func changeEnrollment() {
        authenticator.enrolled = Data("enrollment-2".utf8)
        store.invalidateProtectedItems()
    }

    @Test(arguments: [
        (BiometricPolicy.none, BiometricPolicy.none, 0),
        (.always, .always, 2),
        (.always, .none, 2),
        (.session(biometricExpirationTime: 60), .always, 1),
        (.none, .always, 0)
    ])
    func promptsAsThePolicyOfTheKeyRequires(
        createdWith: BiometricPolicy,
        signedWith: BiometricPolicy,
        prompts: Int
    ) async throws {
        let publicKey = try await storage(createdWith).generateKey(address: address)

        let first = try await sign(storage(signedWith))
        let second = try await sign(storage(signedWith))

        #expect(authenticator.prompts == prompts)
        #expect(verifies(first, publicKey))
        #expect(verifies(second, publicKey))
    }

    @Test(arguments: [BiometricPolicy.always, .session(biometricExpirationTime: 60)])
    func savesAProtectedKeyThatOnlyTheCurrentBiometricsUnlock(policy: BiometricPolicy) async throws {
        let currentBiometricsOnly = try #require(
            SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, nil)
        )

        _ = try await storage(policy).generateKey(address: address)

        let saved = try #require(store.accessControls[walletTag])
        #expect(CFEqual(saved, currentBiometricsOnly))
    }

    @Test func savesAnUnprotectedKeyWithoutABiometricLock() async throws {
        _ = try await storage(.none).generateKey(address: address)

        #expect(store.tags == [walletTag])
        #expect(store.accessControls[walletTag] == nil)
    }

    @Test func findsAProtectedKeyWithoutAPrompt() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)

        #expect(await storage.getKey(address: address) == publicKey)
        #expect(authenticator.prompts == 0)
    }

    @Test(arguments: [
        (BiometricPolicy.none, BiometricPolicy.none, true),
        (.always, .always, true),
        (.session(biometricExpirationTime: 60), .session(biometricExpirationTime: 60), true),
        (.none, .always, false),
        (.always, .none, false),
        (.always, .session(biometricExpirationTime: 60), false),
        (.session(biometricExpirationTime: 60), .session(biometricExpirationTime: 30), false)
    ])
    func matchesAPendingKeyOnlyUnderThePolicyItWasCreatedWith(
        createdWith: BiometricPolicy,
        askedWith: BiometricPolicy,
        matches: Bool
    ) async throws {
        let publicKey = try await storage(createdWith).generateKey(address: nil)

        #expect(storage(askedWith).hasKey(publicKeyBase64: publicKey) == matches)
        #expect(authenticator.prompts == 0)
    }

    @Test func keepsThePolicyAndProtectionOfAKeyMappedToTheWallet() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: nil)
        try await storage.mapAddressToKey(address: address, publicKeyBase64: publicKey)

        _ = try await sign(storage)
        changeEnrollment()

        #expect(authenticator.prompts == 1)
        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) { try await sign(storage) }
    }

    @Test(arguments: [DeviceSignerError.biometricCancelled, .biometricFailed, .biometricUnavailable])
    func reportsAFailedCheckWithoutStartingASession(error: DeviceSignerError) async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        authenticator.authenticationError = error

        await #expect(throws: error) { try await sign(storage) }
        authenticator.authenticationError = nil
        _ = try await sign(storage)

        #expect(authenticator.prompts == 2)
    }

    @Test(arguments: [60, 3600] as [TimeInterval])
    func promptsAgainOnlyOnceTheSessionEnds(duration: TimeInterval) async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: duration))

        _ = try await sign(storage)
        clock.advance(by: duration - 0.5)
        _ = try await sign(storage)
        #expect(authenticator.prompts == 1)

        clock.advance(by: 0.5)
        _ = try await sign(storage)
        #expect(authenticator.prompts == 2)
    }

    @Test(arguments: [0, -5, TimeInterval.nan, .infinity, -TimeInterval.infinity])
    func refusesASessionThatIsNotAFinitePositiveTime(duration: TimeInterval) async {
        await #expect(throws: DeviceSignerError.invalidBiometricPolicy) {
            try await storage(.session(biometricExpirationTime: duration)).generateKey(address: address)
        }
        #expect(store.tags.isEmpty)
    }

    @Test func promptsForEachKeyInItsOwnSession() async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        let otherAddress = UUID().uuidString
        _ = try await storage.generateKey(address: otherAddress)

        _ = try await sign(storage)
        _ = try await storage.signMessage(address: otherAddress, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func promptsForAKeyThatReplacedTheKeyOfTheSession() async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        _ = try await sign(storage)

        let replacement = try await storage.generateKey(address: address)
        let signature = try await sign(storage)

        #expect(authenticator.prompts == 2)
        #expect(verifies(signature, replacement))
    }

    @Test func endsTheSessionWhenASignatureFails() async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        _ = try await sign(storage)
        let walletTag = InMemoryKeychainItemStore.walletTag(address: address)

        store.corrupt(tag: walletTag)
        await #expect(throws: DeviceSignerError.self) { try await sign(storage) }
        store.restore(tag: walletTag)
        _ = try await sign(storage)

        #expect(authenticator.prompts == 2)
    }

    @Test func sharesOneCheckBetweenConcurrentSignatures() async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        authenticator.holdPrompts()

        let first = Task { try await sign(storage) }
        let second = Task { try await sign(storage) }
        await authenticator.promptShown()
        await checkWaiters.reach(2)
        authenticator.authenticationError = .biometricFailed
        authenticator.releasePrompts()

        await #expect(throws: DeviceSignerError.biometricFailed) { try await first.value }
        await #expect(throws: DeviceSignerError.biometricFailed) { try await second.value }
        #expect(authenticator.prompts == 1)
    }

    @Test(arguments: [DeviceSignerError.biometricUnavailable, .biometricNotEnrolled])
    func refusesToCreateAProtectedKeyWithoutBiometrics(error: DeviceSignerError) async {
        authenticator.availabilityError = error

        await #expect(throws: error) {
            try await storage(.always).generateKey(address: address)
        }
        #expect(store.tags.isEmpty)
    }

    @Test func createsAKeyWithoutBiometricsOnADeviceWithoutThem() async throws {
        authenticator.availabilityError = .biometricUnavailable

        let publicKey = try await storage(.none).generateKey(address: address)

        #expect(await storage(.none).getKey(address: address) == publicKey)
    }

    @Test(arguments: [BiometricPolicy.always, .session(biometricExpirationTime: 60)])
    func reportsAKeyInvalidatedByAnEnrollmentChange(policy: BiometricPolicy) async throws {
        let storage = try await storageWithKey(policy)
        changeEnrollment()

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) { try await sign(storage) }
    }

    @Test func keepsSigningWhenOnlyTheRecordedEnrollmentChanges() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrolled = Data("enrollment-after-an-update".utf8)

        let signature = try await sign(storage)

        #expect(verifies(signature, publicKey))
    }

    @Test func reportsAKeyInvalidatedWhenEveryEnrollmentIsRemoved() async throws {
        let storage = try await storageWithKey(.always)
        authenticator.authenticationError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) { try await sign(storage) }
    }

    @Test func reportsMissingEnrollmentForAKeyThatRecordedNone() async throws {
        authenticator.enrolled = nil
        let storage = try await storageWithKey(.always)
        authenticator.authenticationError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricNotEnrolled) { try await sign(storage) }
    }

    @Test func reportsAMissingKeyWhenTheKeyRecordedNoEnrollment() async throws {
        authenticator.enrolled = nil
        let storage = try await storageWithKey(.always)
        changeEnrollment()

        await #expect(throws: DeviceSignerError.keyNotFound) { try await sign(storage) }
    }

    @Test func reportsAFailedSignatureForAProtectedKeyThatCannotBeRebuilt() async throws {
        let storage = try await storageWithKey(.always)
        store.corrupt(tag: walletTag)

        await #expect { try await sign(storage) } throws: { error in
            guard case .signingFailed = error as? DeviceSignerError else { return false }
            return true
        }
    }

    @Test func doesNotSignWithAKeyReplacedWhileThePromptIsUp() async throws {
        let storage = try await storageWithKey(.always)
        authenticator.holdPrompts()
        let signing = Task { try await sign(storage) }
        await authenticator.promptShown()

        try await storage.deleteKey(address: address)
        let replacement = try await storage.generateKey(address: address)
        authenticator.releasePrompts()

        await #expect(throws: DeviceSignerError.keyNotFound) { try await signing.value }
        let signature = try await sign(storage)
        #expect(verifies(signature, replacement))
    }

    @Test func keepsTheSessionOfAKeyThatReplacedAKeyWhosePromptWasUp() async throws {
        let storage = try await storageWithKey(.session(biometricExpirationTime: 60))
        authenticator.holdPrompts()
        let replacedKeySigning = Task { try await sign(storage) }
        await authenticator.promptShown()

        let replacement = try await storage.generateKey(address: address)
        let replacementSigning = Task { try await sign(storage) }
        await checkWaiters.reach(2)
        authenticator.releasePrompts()

        await #expect(throws: DeviceSignerError.keyNotFound) { try await replacedKeySigning.value }
        _ = try await replacementSigning.value
        let signature = try await sign(storage)
        #expect(authenticator.prompts == 2)
        #expect(verifies(signature, replacement))
    }

    #if targetEnvironment(simulator)
    @Test func findsAProtectedSecureEnclaveKeyWithoutUsingIt() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store, biometricPolicy: .always, authenticator: authenticator)
        try saveEnclaveKey(tag: walletTag)

        #expect(await storage.getKey(address: address) == "BAAA")
        #expect(storage.hasKey(publicKeyBase64: "BAAA"))
        #expect(storage.publicKeys() == ["BAAA"])
    }

    @Test(arguments: [(BiometricPolicy.always, true), (.none, false)])
    func listsAProtectedPendingKeyOnlyUnderThePolicyItWasCreatedWith(
        listedWith: BiometricPolicy,
        listed: Bool
    ) throws {
        try saveEnclaveKey(tag: InMemoryKeychainItemStore.pendingTag(publicKeyBase64: "BAAA"))
        let storage = SecureEnclaveKeyStorage.inMemory(store, biometricPolicy: listedWith, authenticator: authenticator)

        #expect(storage.publicKeys() == (listed ? ["BAAA"] : []))
    }
    #endif
}
