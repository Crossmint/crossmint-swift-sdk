import Foundation
import LocalAuthentication
import Testing
import TestsUtils
@testable import DeviceSigner

@Suite("Signing under a biometric policy")
struct BiometricPolicyTests {
    private let address = "7ZN9rAofFVVP1WKqfKozsVWQYcDj2u9juYyRkrKUVR8Y"
    private let message = Data("approval-message".utf8).base64EncodedString()
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()
    private let clock: TestClock
    private let sessions: BiometricSessions

    init() {
        let clock = TestClock()
        self.clock = clock
        sessions = BiometricSessions(now: { clock.now })
    }

    private func storage(_ policy: BiometricPolicy) -> KeychainKeyStorage {
        KeychainKeyStorage.inMemory(store, biometricPolicy: policy, authenticator: authenticator, sessions: sessions)
    }

    @Test func signsWithoutAPromptUnderNone() async throws {
        let storage = storage(.none)
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 0)
    }

    @Test func promptsForEverySignatureUnderAlways() async throws {
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func promptsOnceWithinASession() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)
        clock.advance(by: 59)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 1)
    }

    @Test func promptsAgainOnceTheSessionExpires() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)
        clock.advance(by: 60)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test(arguments: [3600, TimeInterval.infinity])
    func capsASessionAtTheSystemMaximum(duration: TimeInterval) async throws {
        let storage = storage(.session(duration: duration))
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)
        clock.advance(by: BiometricPolicy.maximumSessionDuration)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test(arguments: [0, -5, TimeInterval.nan, -TimeInterval.infinity])
    func treatsANonPositiveSessionAsAlways(duration: TimeInterval) async throws {
        let storage = storage(.session(duration: duration))
        _ = try await storage.generateKey(address: address)

        _ = try await storage.signMessage(address: address, message: message)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func doesNotShareASessionBetweenKeys() async throws {
        let storage = storage(.session(duration: 60))
        let otherAddress = "otherWalletAddress"
        _ = try await storage.generateKey(address: address)
        _ = try await storage.generateKey(address: otherAddress)

        _ = try await storage.signMessage(address: address, message: message)
        _ = try await storage.signMessage(address: otherAddress, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func endsTheSessionWhenTheKeyIsReplaced() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)
        _ = try await storage.signMessage(address: address, message: message)

        try await storage.deleteKey(address: address)
        _ = try await storage.generateKey(address: address)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func sharesOneCheckBetweenConcurrentSignatures() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)
        authenticator.promptDuration = 0.2

        async let first = storage.signMessage(address: address, message: message)
        async let second = storage.signMessage(address: address, message: message)
        _ = try await (first, second)

        #expect(authenticator.prompts == 1)
    }

    @Test func doesNotGiveAReplacedKeyTheCheckInProgress() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)
        let walletAddress = address
        authenticator.whilePrompting = {
            try? await storage.deleteKey(address: walletAddress)
            _ = try? await storage.generateKey(address: walletAddress)
        }

        await #expect(throws: DeviceSignerError.keyNotFound) {
            _ = try await storage.signMessage(address: address, message: message)
        }
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func followsTheKeysPolicyWhicheverStorageSigns() async throws {
        _ = try await storage(.always).generateKey(address: address)

        _ = try await storage(.none).signMessage(address: address, message: message)

        #expect(authenticator.prompts == 1)
    }

    @Test func keepsTheExistingKeysPolicyWhenTheStorageChangesPolicy() async throws {
        _ = try await storage(.none).generateKey(address: address)

        _ = try await storage(.always).signMessage(address: address, message: message)

        #expect(authenticator.prompts == 0)
    }

    @Test func doesNotReuseAPendingKeyCreatedUnderAnotherPolicy() async throws {
        let publicKey = try await storage(.none).generateKey(address: nil)

        #expect(storage(.always).hasKey(publicKeyBase64: publicKey) == false)
        #expect(storage(.session(duration: 30)).hasKey(publicKeyBase64: publicKey) == false)
        #expect(storage(.none).hasKey(publicKeyBase64: publicKey))
    }

    @Test func reusesAPendingKeyCreatedUnderTheSamePolicy() async throws {
        let publicKey = try await storage(.session(duration: 900)).generateKey(address: nil)

        #expect(storage(.session(duration: 300)).hasKey(publicKeyBase64: publicKey))
        #expect(storage(.session(duration: 60)).hasKey(publicKeyBase64: publicKey) == false)
        #expect(storage(.always).hasKey(publicKeyBase64: publicKey) == false)
    }

    @Test func keepsTheSessionAfterTheKeyIsMappedToTheWallet() async throws {
        let storage = storage(.session(duration: 60))
        let publicKey = try await storage.generateKey(address: nil)

        try await storage.mapAddressToKey(address: address, publicKeyBase64: publicKey)

        let tag = InMemoryKeychainItemStore.walletTag(address: address)
        let metadata = DeviceSignerKeychainStorage(store: store).metadata(tag: tag)
        #expect(metadata?.biometricPolicy == .session(duration: 60))
    }

    @Test(arguments: [
        DeviceSignerError.biometricCancelled, .biometricFailed, .biometricUnavailable, .biometricNotEnrolled
    ])
    func surfacesAFailedCheckWithoutSigning(error: DeviceSignerError) async throws {
        let storage = storage(.always)
        _ = try await storage.generateKey(address: address)
        authenticator.authenticationError = error

        await #expect(throws: error) {
            _ = try await storage.signMessage(address: address, message: message)
        }
        #expect(store.authenticatedReads == 0)
        #expect(error.isKeyLoss == false)
    }

    @Test func doesNotStartASessionWhenTheCheckFails() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)
        authenticator.authenticationError = .biometricCancelled
        _ = try? await storage.signMessage(address: address, message: message)

        authenticator.authenticationError = nil
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func refusesToCreateABiometricKeyWithoutBiometrics() async throws {
        let storage = storage(.always)
        authenticator.availabilityError = .biometricUnavailable

        await #expect(throws: DeviceSignerError.biometricUnavailable) {
            _ = try await storage.generateKey(address: address)
        }
        #expect(store.tags.isEmpty)
    }

    @Test func createsAKeyWithoutBiometricsWhenNoneAreEnrolled() async throws {
        let storage = storage(.none)
        authenticator.availabilityError = .biometricUnavailable

        _ = try await storage.generateKey(address: address)

        #expect(store.tags.count == 1)
    }

    @Test func refusesToCreateABiometricKeyWithNothingEnrolled() async throws {
        let storage = storage(.always)
        authenticator.availabilityError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricNotEnrolled) {
            _ = try await storage.generateKey(address: address)
        }
        #expect(store.tags.isEmpty)
    }

    @Test(arguments: [BiometricPolicy.always, .session(duration: 60)])
    func refusesToSignOnceTheEnrolledBiometricsChange(policy: BiometricPolicy) async throws {
        let storage = storage(policy)
        _ = try await storage.generateKey(address: address)
        authenticator.enrollment = Data("enrollment-2".utf8)

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            _ = try await storage.signMessage(address: address, message: message)
        }
        #expect(authenticator.prompts == 0)
        #expect(store.authenticatedReads == 0)
        #expect(DeviceSignerError.biometricKeyInvalidated.isKeyLoss)
    }

    @Test func endsTheSessionOnceTheEnrolledBiometricsChange() async throws {
        let storage = storage(.session(duration: 60))
        _ = try await storage.generateKey(address: address)
        _ = try await storage.signMessage(address: address, message: message)
        authenticator.enrollment = Data("enrollment-2".utf8)

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            _ = try await storage.signMessage(address: address, message: message)
        }
        authenticator.enrollment = Data("enrollment-1".utf8)
        _ = try await storage.signMessage(address: address, message: message)

        #expect(authenticator.prompts == 2)
    }

    @Test func hidesAnInvalidatedKeyFromLookups() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrollment = Data("enrollment-2".utf8)

        #expect(await storage.getKey(address: address) == nil)
        #expect(storage.hasKey(publicKeyBase64: publicKey) == false)
        #expect(authenticator.prompts == 0)
    }

    @Test func doesNotReuseAnInvalidatedPendingKey() async throws {
        let storage = storage(.always)
        let pending = try await storage.generateKey(address: nil)
        authenticator.enrollment = Data("enrollment-2".utf8)

        #expect(storage.hasKey(publicKeyBase64: pending) == false)
    }

    @Test func keepsAKeyWithoutBiometricsWhenTheEnrolledBiometricsChange() async throws {
        let storage = storage(.none)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrollment = Data("enrollment-2".utf8)

        _ = try await storage.signMessage(address: address, message: message)

        #expect(await storage.getKey(address: address) == publicKey)
    }

    @Test func keepsAKeyWhoseEnrollmentWasNotRecorded() async throws {
        authenticator.enrollment = nil
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrollment = Data("enrollment-2".utf8)

        _ = try await storage.signMessage(address: address, message: message)

        #expect(await storage.getKey(address: address) == publicKey)
    }

    @Test func keepsTheKeyWhenTheCurrentEnrollmentCannotBeRead() async throws {
        let storage = storage(.always)
        let publicKey = try await storage.generateKey(address: address)
        authenticator.enrollment = nil

        _ = try await storage.signMessage(address: address, message: message)

        #expect(await storage.getKey(address: address) == publicKey)
    }

    @Test func sharesASessionAcrossStorageInstances() async throws {
        _ = try await storage(.session(duration: 60)).generateKey(address: address)

        _ = try await storage(.session(duration: 60)).signMessage(address: address, message: message)
        _ = try await storage(.none).signMessage(address: address, message: message)

        #expect(authenticator.prompts == 1)
    }
}

@Suite("Mapping LocalAuthentication errors")
struct BiometricErrorMappingTests {
    @Test(arguments: [
        (LAError.Code.userCancel.rawValue, DeviceSignerError.biometricCancelled),
        (LAError.Code.systemCancel.rawValue, .biometricCancelled),
        (LAError.Code.appCancel.rawValue, .biometricCancelled),
        (LAError.Code.userFallback.rawValue, .biometricCancelled),
        (LAError.Code.biometryNotEnrolled.rawValue, .biometricNotEnrolled),
        (LAError.Code.biometryNotAvailable.rawValue, .biometricUnavailable),
        (LAError.Code.passcodeNotSet.rawValue, .biometricUnavailable),
        (LAError.Code.authenticationFailed.rawValue, .biometricFailed),
        (LAError.Code.biometryLockout.rawValue, .biometricFailed)
    ])
    func mapsEachCode(code: Int, expected: DeviceSignerError) {
        let error = NSError(domain: LAErrorDomain, code: code)

        #expect(SystemBiometricAuthenticator.deviceSignerError(from: error) == expected)
    }

    @Test func treatsAnUnknownErrorAsAFailure() {
        let error = NSError(domain: NSOSStatusErrorDomain, code: -1)

        #expect(SystemBiometricAuthenticator.deviceSignerError(from: error) == .biometricFailed)
        #expect(SystemBiometricAuthenticator.deviceSignerError(from: nil) == .biometricFailed)
    }
}
