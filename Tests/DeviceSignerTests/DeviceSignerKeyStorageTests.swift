import Foundation
import Testing
import TestsUtils
@testable import DeviceSigner

@Suite("DeviceSigner keychain storage")
struct DeviceSignerKeychainStorageTests {

    private func pendingTag(_ publicKey: String) -> String {
        "\(DeviceSignerKeychainStorage.pendingKeyPrefix)\(publicKey)"
    }

    private func walletTag(_ address: String) -> String {
        "\(DeviceSignerKeychainStorage.walletKeyPrefix)\(address)"
    }

    @Test("SoftwareDeviceSignerKeyStorage stays available as an alias for KeychainKeyStorage")
    func softwareDeviceSignerKeyStorageAliasIsAvailable() {
        let storage: any DeviceSignerKeyStorage = SoftwareDeviceSignerKeyStorage()
        #expect(storage is KeychainKeyStorage)
    }

    @Test("rename is a no-op when the destination already holds a key")
    func renameIdempotentWhenDestinationExists() throws {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        let data = Data("already-mapped".utf8)
        try keychain.save(data, tag: walletTag("0xabc"))

        try keychain.rename(from: pendingTag("PUB"), to: walletTag("0xabc"))

        #expect(keychain.load(tag: walletTag("0xabc"))?.data == data)
    }

    @Test("rename replaces a stale key already at the wallet-address tag")
    func renameReplacesAStaleWalletKey() throws {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        let data = Data("new-key".utf8)
        try keychain.save(Data("stale-key".utf8), tag: walletTag("0xabc"))
        try keychain.save(data, tag: pendingTag("PUB"))

        try keychain.rename(from: pendingTag("PUB"), to: walletTag("0xabc"))

        #expect(keychain.load(tag: pendingTag("PUB")) == nil)
        #expect(keychain.load(tag: walletTag("0xabc"))?.data == data)
    }

    @Test("rename throws keyNotFound when no key exists anywhere")
    func renameThrowsKeyNotFoundWhenNothingPresent() {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())

        var caught: DeviceSignerError?
        do {
            try keychain.rename(from: pendingTag("PUB"), to: walletTag("0xabc"))
        } catch {
            caught = error
        }
        guard case .keyNotFound = caught else {
            Issue.record("expected keyNotFound, got \(String(describing: caught))")
            return
        }
    }

    @Test("hasMatchingKey is true for a pending key")
    func hasMatchingKeyTrueForPending() throws {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        try keychain.save(Data("k".utf8), tag: pendingTag("PUB"))
        #expect(keychain.hasMatchingKey(publicKeyBase64: "PUB", pendingKeyPolicy: .none) { _ in nil } == true)
    }

    @Test("hasMatchingKey is true for a key already mapped to an address")
    func hasMatchingKeyTrueForMappedWallet() throws {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        let keyData = Data("mapped".utf8)
        try keychain.save(keyData, tag: walletTag("0xabc"))
        let matches = keychain.hasMatchingKey(publicKeyBase64: "PUB", pendingKeyPolicy: .none) {
            $0.data == keyData ? "PUB" : nil
        }
        #expect(matches)
    }

    @Test(
        "publicKeys lists a pending key only under the policy it was created with, and every mapped key",
        arguments: [
            (BiometricPolicy.none, BiometricPolicy.none, true),
            (.always, .always, true),
            (.none, .always, false),
            (.always, .none, false)
        ]
    )
    func publicKeysListAPendingKeyOnlyUnderItsPolicy(
        createdWith: BiometricPolicy,
        listedWith: BiometricPolicy,
        listsPendingKey: Bool
    ) throws {
        let keychain = DeviceSignerKeychainStorage(
            store: InMemoryKeychainItemStore(),
            authenticator: FakeBiometricAuthenticator()
        )
        let protection = try keychain.protection(for: createdWith)
        try keychain.save(
            Data("pending".utf8),
            tag: pendingTag("PENDING"),
            record: protection.record(algorithm: .p256, publicKey: "PENDING")
        )
        try keychain.save(
            Data("mapped".utf8),
            tag: walletTag("0xabc"),
            record: protection.record(algorithm: .p256, publicKey: "MAPPED")
        )

        let publicKeys = keychain.publicKeys(pendingKeyPolicy: listedWith) {
            String(data: $0.data, encoding: .utf8)?.uppercased()
        }

        #expect(Set(publicKeys) == (listsPendingKey ? ["PENDING", "MAPPED"] : ["MAPPED"]))
    }

    @Test("hasMatchingKey is false when no key material is present")
    func hasMatchingKeyFalseWhenAbsent() {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        #expect(keychain.hasMatchingKey(publicKeyBase64: "PUB", pendingKeyPolicy: .none) { _ in nil } == false)
    }

    @Test("hasMatchingKey reflects real presence, not generation history")
    func hasMatchingKeyFalseAfterDeletion() throws {
        let keychain = DeviceSignerKeychainStorage(store: InMemoryKeychainItemStore())
        try keychain.save(Data("k".utf8), tag: pendingTag("PUB"))
        #expect(keychain.hasMatchingKey(publicKeyBase64: "PUB", pendingKeyPolicy: .none) { _ in nil } == true)

        try keychain.delete(tag: pendingTag("PUB"))
        #expect(keychain.hasMatchingKey(publicKeyBase64: "PUB", pendingKeyPolicy: .none) { _ in nil } == false)
    }
}
