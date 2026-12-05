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

    private func storage(_ policy: BiometricPolicy) -> KeychainKeyStorage {
        KeychainKeyStorage.inMemory(store, biometricPolicy: policy, authenticator: authenticator)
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
        #expect(storage(.none).hasKey(publicKeyBase64: publicKey))
    }

    @Test func reusesAPendingKeyCreatedUnderTheSamePolicy() async throws {
        let publicKey = try await storage(.always).generateKey(address: nil)

        #expect(storage(.always).hasKey(publicKeyBase64: publicKey))
        #expect(storage(.none).hasKey(publicKeyBase64: publicKey) == false)
    }

    @Test(arguments: [DeviceSignerError.biometricCancelled, .biometricFailed, .biometricUnavailable])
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
}

@Suite("Mapping LocalAuthentication errors")
struct BiometricErrorMappingTests {
    @Test(arguments: [
        (LAError.Code.userCancel.rawValue, DeviceSignerError.biometricCancelled),
        (LAError.Code.systemCancel.rawValue, .biometricCancelled),
        (LAError.Code.appCancel.rawValue, .biometricCancelled),
        (LAError.Code.userFallback.rawValue, .biometricCancelled),
        (LAError.Code.biometryNotEnrolled.rawValue, .biometricUnavailable),
        (LAError.Code.biometryNotAvailable.rawValue, .biometricUnavailable),
        (LAError.Code.passcodeNotSet.rawValue, .biometricUnavailable),
        (LAError.Code.authenticationFailed.rawValue, .biometricFailed),
        (LAError.Code.biometryLockout.rawValue, .biometricFailed),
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
