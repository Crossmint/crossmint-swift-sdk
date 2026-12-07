import Foundation
import Testing
import TestsUtils
@testable import DeviceSigner

#if targetEnvironment(simulator)
private let ML_DSA_65_PUBLIC_KEY = Data(repeating: 0x5a, count: 1952).base64EncodedString()
private let ML_DSA_65_PENDING_TAG =
    "crossmint.device.pending.0499157d660bb0f7d8bef83e88378c092fbae093972d426d3600d1f6612db8c2"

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
            try await storage.generateKey(address: address, algorithms: [.mlDSA65, .p256])
        }
        #expect(store.tags.isEmpty)
    }

    @Test func mapsAPendingMLDSA65KeyFoundByTheHashOfItsPublicKey() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        let item = KeychainItem(data: Data("enclave-key".utf8), algorithm: .mlDSA65)
        try store.save(item, tag: ML_DSA_65_PENDING_TAG, accessControl: nil)

        #expect(storage.hasKey(publicKeyBase64: ML_DSA_65_PUBLIC_KEY))
        try await storage.mapAddressToKey(address: address, publicKeyBase64: ML_DSA_65_PUBLIC_KEY)

        #expect(store.items == [walletTag: item])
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
    @Test func rejectsAMessageThatIsNotBase64WhenSigningWithAnMLDSA65Key() async throws {
        let storage = SecureEnclaveKeyStorage.inMemory(store)
        let item = KeychainItem(data: Data("enclave-key".utf8), algorithm: .mlDSA65)
        try store.save(item, tag: walletTag, accessControl: nil)

        await #expect(throws: DeviceSignerError.invalidMessage) {
            try await storage.signature(for: "not base64!", address: address)
        }
    }
}
#endif
