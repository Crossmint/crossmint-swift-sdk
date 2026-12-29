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

@Suite("Device keys under a biometric policy")
struct BiometricPolicyTests {
    private let address = UUID().uuidString
    private let message = Data(UUID().uuidString.utf8).base64EncodedString()
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()

    private var walletTag: String { InMemoryKeychainItemStore.walletTag(address: address) }

    private func storage(_ policy: BiometricPolicy) -> KeychainKeyStorage {
        .inMemory(store, biometricPolicy: policy, authenticator: authenticator)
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

    @Test func savesAProtectedKeyThatOnlyTheCurrentBiometricsUnlock() async throws {
        let currentBiometricsOnly = try #require(
            SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, nil)
        )

        _ = try await storage(.always).generateKey(address: address)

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
        (.none, .always, false),
        (.always, .none, false)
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

    @Test func reportsAKeyInvalidatedByAnEnrollmentChange() async throws {
        let storage = try await storageWithKey(.always)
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

        await #expect(throws: DeviceSignerError.keyNotFound) {
            try await signing.value
        }
        let signature = try await sign(storage)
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
