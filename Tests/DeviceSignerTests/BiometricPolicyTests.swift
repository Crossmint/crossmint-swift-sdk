//
//  BiometricPolicyTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import Testing
import TestsUtils
@testable import DeviceSigner

@Suite("Device keys under a biometric policy")
struct BiometricPolicyTests {
    private let address = UUID().uuidString
    private let message = Data(UUID().uuidString.utf8).base64EncodedString()
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()

    private func storage(_ policy: BiometricPolicy) -> KeychainKeyStorage {
        .inMemory(store, biometricPolicy: policy, authenticator: authenticator)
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

        let first = try await storage(signedWith).signMessage(address: address, message: message)
        let second = try await storage(signedWith).signMessage(address: address, message: message)

        #expect(authenticator.prompts == prompts)
        for signature in [first, second] {
            #expect(P256SignatureCheck.verifies(
                r: signature.r, s: signature.s, publicKeyBase64: publicKey, messageBase64: message
            ))
        }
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

        _ = try await storage.signMessage(address: address, message: message)
        changeEnrollment()

        #expect(authenticator.prompts == 1)
        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            try await storage.signMessage(address: address, message: message)
        }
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
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        changeEnrollment()

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            try await storage.signMessage(address: address, message: message)
        }
    }

    @Test func keepsSigningWhenOnlyTheRecordedEnrollmentChanges() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrolled = Data("enrollment-after-an-update".utf8)

        let signature = try await storage.signMessage(address: address, message: message)

        #expect(P256SignatureCheck.verifies(
            r: signature.r, s: signature.s, publicKeyBase64: publicKey, messageBase64: message
        ))
    }

    @Test func reportsAKeyInvalidatedWhenEveryEnrollmentIsRemoved() async throws {
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        authenticator.authenticationError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            try await storage.signMessage(address: address, message: message)
        }
    }

    @Test func reportsMissingEnrollmentForAKeyThatRecordedNone() async throws {
        authenticator.enrolled = nil
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        authenticator.authenticationError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricNotEnrolled) {
            try await storage.signMessage(address: address, message: message)
        }
    }

    @Test func reportsAMissingKeyWhenTheKeyRecordedNoEnrollment() async throws {
        authenticator.enrolled = nil
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        changeEnrollment()

        await #expect(throws: DeviceSignerError.keyNotFound) {
            try await storage.signMessage(address: address, message: message)
        }
    }

    @Test func reportsAFailedSignatureForAProtectedKeyThatCannotBeRebuilt() async throws {
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        store.corrupt(tag: InMemoryKeychainItemStore.walletTag(address: address))

        await #expect {
            try await storage.signMessage(address: address, message: message)
        } throws: { error in
            guard case .signingFailed = error as? DeviceSignerError else { return false }
            return true
        }
    }

    @Test func doesNotSignWithAKeyReplacedWhileThePromptIsUp() async throws {
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        authenticator.holdPrompts()
        let signing = Task { try await storage.signMessage(address: address, message: message) }
        await authenticator.promptShown()

        try await storage.deleteKey(address: address)
        let replacement = try await storage.generateKey(address: address)
        authenticator.releasePrompts()

        await #expect(throws: DeviceSignerError.keyNotFound) {
            try await signing.value
        }
        let signature = try await storage.signMessage(address: address, message: message)
        #expect(P256SignatureCheck.verifies(
            r: signature.r, s: signature.s, publicKeyBase64: replacement, messageBase64: message
        ))
    }

    #if targetEnvironment(simulator)
    @Test func findsAProtectedSecureEnclaveKeyWithoutUsingIt() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store, biometricPolicy: .always, authenticator: authenticator)
        let record = DeviceKeyRecord(
            algorithm: .p256,
            biometrics: .init(publicKey: "BAAA", sessionDuration: nil, enrollment: authenticator.enrolled)
        )
        let walletTag = InMemoryKeychainItemStore.walletTag(address: address)
        try store.save(KeychainItem(data: Data("enclave-key".utf8), record: record), tag: walletTag, accessControl: nil)

        #expect(await storage.getKey(address: address) == "BAAA")
        #expect(storage.hasKey(publicKeyBase64: "BAAA"))
        #expect(storage.publicKeys() == ["BAAA"])
    }

    @Test(arguments: [(BiometricPolicy.always, true), (.none, false)])
    func listsAProtectedPendingKeyOnlyUnderThePolicyItWasCreatedWith(
        listedWith: BiometricPolicy,
        listed: Bool
    ) throws {
        let record = DeviceKeyRecord(
            algorithm: .p256,
            biometrics: .init(publicKey: "BAAA", sessionDuration: nil, enrollment: authenticator.enrolled)
        )
        let pendingTag = InMemoryKeychainItemStore.pendingTag(publicKeyBase64: "BAAA")
        try store.save(
            KeychainItem(data: Data("enclave-key".utf8), record: record),
            tag: pendingTag,
            accessControl: nil
        )
        let storage = SecureEnclaveKeyStorage.inMemory(store, biometricPolicy: listedWith, authenticator: authenticator)

        #expect(storage.publicKeys() == (listed ? ["BAAA"] : []))
    }
    #endif
}
