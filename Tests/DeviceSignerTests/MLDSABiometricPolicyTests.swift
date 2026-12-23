import Foundation
import Security
import Testing
import TestsUtils
@testable import DeviceSigner

#if targetEnvironment(simulator)
private let ML_DSA_ALGORITHMS: [DeviceKeyAlgorithm] = [.mlDSA65, .mlDSA87]

/// The simulator has no Secure Enclave, so these keys never produce a signature: the tests check
/// what happens before a key signs and after it fails.
@Suite("ML-DSA device keys under a biometric policy")
struct MLDSABiometricPolicyTests {
    private let address = UUID().uuidString
    private let message = Data(UUID().uuidString.utf8).base64EncodedString()
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()

    private func storage(_ policy: BiometricPolicy) -> SecureEnclaveKeyStorage {
        .inMemory(store, biometricPolicy: policy, authenticator: authenticator)
    }

    private func saveProtectedKey(
        _ algorithm: DeviceKeyAlgorithm,
        pending: Bool = false,
        sessionDuration: TimeInterval? = nil
    ) throws -> String {
        let bytes = (0..<algorithm.publicKeyByteCount).map { _ in UInt8.random(in: 0...255) }
        let publicKey = Data(bytes).base64EncodedString()
        let record = DeviceKeyRecord(
            algorithm: algorithm,
            biometrics: .init(
                publicKey: publicKey,
                sessionDuration: sessionDuration,
                enrollment: authenticator.enrolled
            )
        )
        let access = try #require(SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, nil
        ))
        try store.save(
            KeychainItem(data: Data("enclave-key".utf8), record: record),
            tag: pending
                ? DeviceSignerKeychainStorage.pendingTag(publicKeyBase64: publicKey)
                : InMemoryKeychainItemStore.walletTag(address: address),
            accessControl: access
        )
        return publicKey
    }

    @Test(arguments: ML_DSA_ALGORITHMS)
    func findsAProtectedKeyWithoutAPrompt(algorithm: DeviceKeyAlgorithm) async throws {
        let publicKey = try saveProtectedKey(algorithm)

        #expect(await storage(.always).getKey(address: address) == publicKey)
        #expect(storage(.none).hasKey(publicKeyBase64: publicKey))
        #expect(authenticator.prompts == 0)
    }

    @Test(arguments: ML_DSA_ALGORITHMS, [
        (BiometricPolicy.always, true),
        (.none, false),
        (.session(biometricExpirationTime: 60), false)
    ])
    func matchesAPendingKeyOnlyUnderThePolicyItWasCreatedWith(
        algorithm: DeviceKeyAlgorithm,
        asked: (policy: BiometricPolicy, matches: Bool)
    ) throws {
        let publicKey = try saveProtectedKey(algorithm, pending: true)

        #expect(storage(asked.policy).hasKey(publicKeyBase64: publicKey) == asked.matches)
        #expect(authenticator.prompts == 0)
    }

    @available(iOS 26, *)
    @Test(arguments: ML_DSA_ALGORITHMS)
    func checksTheBiometricsOfTheKeyWhateverPolicyTheStorageHas(algorithm: DeviceKeyAlgorithm) async throws {
        _ = try saveProtectedKey(algorithm)
        authenticator.authenticationError = .biometricCancelled

        await #expect(throws: DeviceSignerError.biometricCancelled) {
            try await storage(.none).sign(message: message, address: address)
        }
        #expect(authenticator.prompts == 1)
    }

    @available(iOS 26, *)
    @Test(arguments: ML_DSA_ALGORITHMS)
    func promptsAgainAfterASignatureFails(algorithm: DeviceKeyAlgorithm) async throws {
        _ = try saveProtectedKey(algorithm, sessionDuration: 60)
        let storage = storage(.session(biometricExpirationTime: 60))

        for _ in 0..<2 {
            await #expect(throws: DeviceSignerError.self) {
                try await storage.sign(message: message, address: address)
            }
        }
        #expect(authenticator.prompts == 2)
    }

    @available(iOS 26, *)
    @Test(arguments: ML_DSA_ALGORITHMS)
    func reportsAKeyInvalidatedByAnEnrollmentChange(algorithm: DeviceKeyAlgorithm) async throws {
        _ = try saveProtectedKey(algorithm)
        authenticator.enrolled = Data("enrollment-2".utf8)
        store.invalidateProtectedItems()

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            try await storage(.always).sign(message: message, address: address)
        }
    }

    @available(iOS 26, *)
    @Test(arguments: ML_DSA_ALGORITHMS)
    func reportsAKeyInvalidatedWhenEveryEnrollmentIsRemoved(algorithm: DeviceKeyAlgorithm) async throws {
        _ = try saveProtectedKey(algorithm)
        authenticator.authenticationError = .biometricNotEnrolled

        await #expect(throws: DeviceSignerError.biometricKeyInvalidated) {
            try await storage(.always).sign(message: message, address: address)
        }
    }
}
#endif
