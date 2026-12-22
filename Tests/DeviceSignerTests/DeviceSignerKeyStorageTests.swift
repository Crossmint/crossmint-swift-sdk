import Foundation
import Testing
import TestsUtils
@testable import DeviceSigner

private final class Signal: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func raise() {
        lock.lock()
        raised = true
        let ready = waiters
        waiters = []
        lock.unlock()
        ready.forEach { $0.resume() }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            let ready = raised
            if !ready { waiters.append(continuation) }
            lock.unlock()
            if ready { continuation.resume() }
        }
    }
}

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

    @Test("rename keeps the key when a second rename of the same key starts before the first ends")
    func renameKeepsTheKeyWhenTwoRenamesOverlap() async throws {
        let store = InMemoryKeychainItemStore()
        let keychain = DeviceSignerKeychainStorage(store: store)
        let data = Data("new-key".utf8)
        try keychain.save(Data("stale-key".utf8), tag: walletTag("0xabc"))
        try keychain.save(data, tag: pendingTag("PUB"))
        let firstPaused = Signal()
        let secondWaitingOrDone = Signal()
        let resumeFirst = DispatchSemaphore(value: 0)
        store.willDelete = {
            store.willDelete = nil
            firstPaused.raise()
            resumeFirst.wait()
        }

        let first = rename(in: store)
        await firstPaused.wait()
        store.willWaitForExclusiveAccess = { secondWaitingOrDone.raise() }
        let second = rename(in: store, then: secondWaitingOrDone.raise)
        await secondWaitingOrDone.wait()
        resumeFirst.signal()

        #expect(await first.value == nil)
        #expect(await second.value == nil)
        #expect(keychain.load(tag: pendingTag("PUB")) == nil)
        #expect(keychain.load(tag: walletTag("0xabc"))?.data == data)
    }

    private func rename(
        in store: InMemoryKeychainItemStore,
        then finished: @escaping @Sendable () -> Void = {}
    ) -> Task<DeviceSignerError?, Never> {
        let keychain = DeviceSignerKeychainStorage(store: store)
        let oldTag = pendingTag("PUB")
        let newTag = walletTag("0xabc")
        return Task {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    var failure: DeviceSignerError?
                    do throws(DeviceSignerError) {
                        try keychain.rename(from: oldTag, to: newTag)
                    } catch {
                        failure = error
                    }
                    finished()
                    continuation.resume(returning: failure)
                }
            }
        }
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
