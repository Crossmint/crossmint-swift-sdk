import Foundation
import Security
import Testing
import TestsUtils
@testable import DeviceSigner

@Suite("Probing biometric-protected keys")
struct BiometricKeyProbeTests {
    private let address = "7ZN9rAofFVVP1WKqfKozsVWQYcDj2u9juYyRkrKUVR8Y"
    private let store = InMemoryKeychainItemStore()
    private let authenticator = FakeBiometricAuthenticator()

    private var walletTag: String { InMemoryKeychainItemStore.walletTag(address: address) }

    private func protectedStorage() -> KeychainKeyStorage {
        KeychainKeyStorage.inMemory(store, biometricPolicy: .always, authenticator: authenticator)
    }

    @Test func findsAProtectedKeyWithoutAuthenticating() async throws {
        let storage = protectedStorage()
        let publicKey = try await storage.generateKey(address: address)

        #expect(await storage.getKey(address: address) == publicKey)
        #expect(storage.hasKey(publicKeyBase64: publicKey))
        #expect(store.authenticatedReads == 0)
        #expect(authenticator.prompts == 0)
    }

    @Test func keepsTheProtectionWhenAPendingKeyIsMappedToTheWallet() async throws {
        let storage = protectedStorage()
        let publicKey = try await storage.generateKey(address: nil)

        try await storage.mapAddressToKey(address: address, publicKeyBase64: publicKey)

        #expect(store.protectedTags == [walletTag])
        #expect(DeviceSignerKeychainStorage(store: store).metadata(tag: walletTag)?.biometricPolicy == .always)
        #expect(await storage.getKey(address: address) == publicKey)
        #expect(store.authenticatedReads == 0)
    }

    @Test func authenticatesOnlyToSign() async throws {
        let storage = protectedStorage()
        let publicKey = try await storage.generateKey(address: address)
        let message = Data("approval-message".utf8).base64EncodedString()

        let signature = try await storage.signMessage(address: address, message: message)

        #expect(store.authenticatedReads == 1)
        #expect(authenticator.prompts == 1)
        #expect(P256SignatureCheck.verifies(
            r: signature.r, s: signature.s, publicKeyBase64: publicKey, messageBase64: message
        ))
    }

    @Test func treatsAProtectedKeyWithUnreadableMetadataAsMissingInsteadOfPrompting() async throws {
        let storage = protectedStorage()
        let publicKey = try await storage.generateKey(address: address)
        let keyData = try #require(store.items[walletTag])
        try store.save(keyData, tag: walletTag, accessControl: accessControl(), metadata: Data("{".utf8))

        #expect(await storage.getKey(address: address) == nil)
        #expect(storage.hasKey(publicKeyBase64: publicKey) == false)
        #expect(store.authenticatedReads == 0)
    }

    @Test func readsAKeySavedBeforeMetadataExisted() async throws {
        let storage = KeychainKeyStorage.inMemory(store)
        let publicKey = try await storage.generateKey(address: address)
        let keyData = try #require(store.items[walletTag])
        try store.save(keyData, tag: walletTag, accessControl: nil, metadata: nil)

        #expect(await storage.getKey(address: address) == publicKey)
        #expect(storage.hasKey(publicKeyBase64: publicKey))
    }

    @Test func doesNotLetMetadataVouchForAKeyWithoutBiometrics() async throws {
        let storage = KeychainKeyStorage.inMemory(store)
        _ = try await storage.generateKey(address: address)
        let keyData = try #require(store.items[walletTag])
        let forged = StoredKeyMetadata(publicKey: "FORGED", biometricPolicy: .none)
        try store.save(keyData, tag: walletTag, accessControl: nil, metadata: JSONEncoder().encode(forged))

        #expect(await storage.getKey(address: address) != "FORGED")
        #expect(storage.hasKey(publicKeyBase64: "FORGED") == false)
    }

    #if targetEnvironment(simulator)
    @Test func neverSignsToProbeAProtectedSecureEnclaveKey() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store, biometricPolicy: .always, authenticator: authenticator)
        let metadata = StoredKeyMetadata(publicKey: "BIOMETRIC", biometricPolicy: .always)
        try store.save(
            Data(repeating: 0xff, count: 8),
            tag: walletTag,
            accessControl: nil,
            metadata: JSONEncoder().encode(metadata)
        )

        #expect(await storage.getKey(address: address) == "BIOMETRIC")
        #expect(storage.hasKey(publicKeyBase64: "BIOMETRIC"))
        #expect(authenticator.prompts == 0)
    }
    #endif

    private func accessControl() -> SecAccessControl? {
        SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, nil)
    }
}
