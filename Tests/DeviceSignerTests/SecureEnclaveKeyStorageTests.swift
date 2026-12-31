import Foundation
import Testing
import TestsUtils
@testable import DeviceSigner

#if targetEnvironment(simulator)
private let ML_DSA_PENDING_TAGS: [(DeviceKeyAlgorithm, String)] = [
    (.mlDSA65, "crossmint.device.pending.0499157d660bb0f7d8bef83e88378c092fbae093972d426d3600d1f6612db8c2"),
    (.mlDSA87, "crossmint.device.pending.8de8d8e4e01a3bfbf6649c453b5595d0252d8bd5e3cbcc5af5217b24f5c600ac")
]

@Suite("SecureEnclaveKeyStorage over an in-memory store")
struct SecureEnclaveKeyStorageTests {
    private let address = "7ZN9rAofFVVP1WKqfKozsVWQYcDj2u9juYyRkrKUVR8Y"
    private let store = InMemoryKeychainItemStore()
    private let unusableItem = KeychainItem(data: Data(repeating: 0xff, count: 8), algorithm: .p256)

    private var walletTag: String { "\(DeviceSignerKeychainStorage.walletKeyPrefix)\(address)" }

    @Test func cannotGenerateAKeyWithoutTheHardware() async {
        let storage = SecureEnclaveKeyStorage.inMemory(store)

        #expect(storage.isAvailable() == false)
        await #expect {
            try await storage.generateKey(address: address)
        } throws: { error in
            guard case .keyGenerationFailed = error as? DeviceSignerError else { return false }
            return true
        }
        await #expect(throws: DeviceSignerError.keyGenerationFailed) {
            try await storage.generateKey(address: address, allowing: [.mlDSA87, .mlDSA65, .p256])
        }
        #expect(store.tags.isEmpty)
    }

    @Test(arguments: ML_DSA_PENDING_TAGS)
    func mapsAPendingMLDSAKeyFoundByTheHashOfItsPublicKey(
        algorithm: DeviceKeyAlgorithm,
        pendingTag: String
    ) async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        let publicKey = Data(repeating: 0x5a, count: algorithm.publicKeyByteCount).base64EncodedString()
        let item = KeychainItem(data: Data("enclave-key".utf8), algorithm: algorithm)
        try store.save(item, tag: pendingTag, accessControl: nil)

        #expect(storage.hasKey(publicKeyBase64: publicKey))
        try await storage.mapAddressToKey(address: address, publicKeyBase64: publicKey)

        #expect(store.items == [walletTag: item])
    }

    @Test func keepsTheSignerLocatorAfterTheKeyIsDeletedAndDoesNotListItAsAKey() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)

        try await storage.saveSignerLocator("device:key", address: address)
        try await storage.deleteKey(address: address)

        #expect(await storage.savedSignerLocator(address: address) == "device:key")
        #expect(await storage.savedSignerLocator(address: "other-wallet") == nil)
        #expect(await storage.getKey(address: address) == nil)
        #expect(storage.publicKeys().isEmpty)
    }

    @Test func treatsAnItemTheEnclaveCannotUseAsMissingWhenReading() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        try store.save(unusableItem, tag: walletTag, accessControl: nil)

        #expect(await storage.getKey(address: address) == nil)
        #expect(storage.hasKey(publicKeyBase64: "BAAA") == false)
    }

    @Test func reportsSigningFailedWhenAskedToSignWithAnItemTheEnclaveCannotUse() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        try store.save(unusableItem, tag: walletTag, accessControl: nil)

        await #expect {
            try await storage.signMessage(address: address, message: Data("m".utf8).base64EncodedString())
        } throws: { error in
            guard case .signingFailed(let operation, _) = error as? DeviceSignerError else { return false }
            return operation == "Secure Enclave key reconstruction"
        }
    }

    @available(iOS 26, *)
    @Test(arguments: [DeviceKeyAlgorithm.mlDSA65, .mlDSA87])
    func rejectsAMessageThatIsNotBase64WhenSigningWithAnMLDSAKey(algorithm: DeviceKeyAlgorithm) async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        let item = KeychainItem(data: Data("enclave-key".utf8), algorithm: algorithm)
        try store.save(item, tag: walletTag, accessControl: nil)

        await #expect(throws: DeviceSignerError.invalidMessage) {
            try await storage.sign(message: "not base64!", address: address)
        }
    }
}
#endif
