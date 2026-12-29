import CrossmintCommonTypes
import DeviceSigner
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallet Creation", .tags(.unit))
struct DefaultCrossmintWalletsTests {
    private let walletService = MockSmartWalletService()
    private let keyStorage = MockDeviceSignerKeyStorage()

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(
            service: walletService,
            deviceSignerKeyStorage: keyStorage
        )
    }

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private func loadSolanaWalletFixture() throws -> Data {
        try loadFixture("WalletSolanaEmail")
    }

    private func createStellarWallet() async throws -> Wallet {
        try await makeWallets().createWallet(
            chain: Chain("stellar"),
            recoveryMethods: [MockSigner(email: "alice@example.com")],
            options: WalletOptions(deviceSigner: true)
        )
    }

    @Test
    func includesDeviceSignerInSolanaCreateRequest() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        let entries = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        #expect(entries.count == 1)
        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        let expectedKey = try #require(DevicePublicKey(publicKeyBase64: publicKeyBase64))
        #expect(entries[0].signer == .device(publicKey: expectedKey, name: "Test Device"))
        #expect(walletService.createWalletCallCount == 1)
        #expect(await wallet.needsRecovery() == false)
        try await wallet.useSigner(.device)
        #expect(await wallet.selectedSigner?.locator == .device(publicKey: publicKeyBase64))
    }

    @Test
    func assignsAPendingDeviceKeyToAnExistingWalletOnGetWallet() async throws {
        let pendingKeyBase64 = try await keyStorage.generateKey(address: nil)
        walletService.getWalletFixture = try loadSolanaWalletFixture()
        walletService.getWalletSignerLocators = ["device:\(pendingKeyBase64)"]

        let wallet = try #require(
            try await makeWallets().getWallet(chain: Chain("solana"), options: WalletOptions(deviceSigner: true))
        )

        #expect(await keyStorage.getKey(address: wallet.address) == pendingKeyBase64)
        #expect(keyStorage.pendingKeys.isEmpty)
        #expect(await wallet.needsRecovery() == false)
    }

    @Test
    func keepsAPendingDeviceKeyUnassignedOnGetWalletUntilItsRegistrationIsApproved() async throws {
        let pendingKeyBase64 = try await keyStorage.generateKey(address: nil)
        let deviceLocator = "device:\(pendingKeyBase64)"
        walletService.getWalletFixture = try loadSolanaWalletFixture()
        walletService.getWalletSignerLocators = [deviceLocator]
        walletService.getSignerResponses = [
            deviceLocator: AddDelegatedSignerResponse(
                chains: nil,
                transaction: RegistrationTransaction(
                    id: "cb99f2e5-e859-4cf3-88d8-f3c89f602d27",
                    status: "awaiting-approval"
                )
            )
        ]

        let wallet = try #require(
            try await makeWallets().getWallet(chain: Chain("solana"), options: WalletOptions(deviceSigner: true))
        )

        #expect(await keyStorage.getKey(address: wallet.address) == nil)
        #expect(await wallet.needsRecovery())
    }

    @Test
    func retriesOnceWithoutDeviceSignerWhenProviderRejectsIt() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()
        walletService.createWalletErrors = [.deviceSignerNotSupported("not supported")]

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        #expect(walletService.createWalletCallCount == 2)
        #expect(walletService.allCreateWalletParams[0].config.delegatedSigners != nil)
        #expect(walletService.allCreateWalletParams[1].config.delegatedSigners == nil)
        #expect(keyStorage.pendingKeys.isEmpty)
        #expect(keyStorage.keysByAddress.isEmpty)
        #expect(await wallet.needsRecovery() == false)
        await #expect {
            try await wallet.useSigner(.device)
        } throws: { error in
            guard case .deviceSignerNotSupported = error as? WalletError else { return false }
            return true
        }
        #expect(walletService.addSignerCallCount == 0)
    }

    @Test
    func surfacesOtherCreateErrorsWithoutRetrying() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()
        walletService.createWalletErrors = [.walletGeneric("backend down")]
        let wallets = makeWallets()

        await #expect {
            _ = try await wallets.createWallet(
                chain: Chain("solana"),
                recoveryMethods: [MockSigner()],
                options: WalletOptions(deviceSigner: true)
            )
        } throws: { error in
            guard case .walletGeneric = error as? WalletError else { return false }
            return true
        }
        #expect(walletService.createWalletCallCount == 1)
        #expect(keyStorage.deletePendingKeyCallCount == 1)
        #expect(keyStorage.pendingKeys.isEmpty)
    }

    @Test
    func discardsThePendingKeyWhenMappingItToTheWalletAddressFails() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()
        keyStorage.mapAddressToKeyError = .storageError(-1)

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        #expect(keyStorage.deletePendingKeyCallCount == 1)
        #expect(keyStorage.pendingKeys.isEmpty)
        #expect(await keyStorage.getKey(address: wallet.address) == nil)
    }

    @Test
    func createsWalletWithoutDeviceSignerWhenKeyGenerationFails() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()
        keyStorage.generateKeyError = .keyGenerationFailed

        _ = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        #expect(walletService.createWalletCallCount == 1)
        #expect(walletService.lastCreateWalletParams?.config.delegatedSigners == nil)
        #expect(walletService.addSignerCallCount == 0)
    }

    @Test
    func createsALaterDeviceKeyInTheStorageOfTheWallets() async throws {
        walletService.getWalletFixture = try loadSolanaWalletFixture()
        let wallet = try #require(try await makeWallets().getWallet(chain: Chain("solana")))

        try await wallet.addSigner(.device)

        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        let publicKey = try #require(DevicePublicKey(publicKeyBase64: publicKeyBase64))
        #expect(walletService.lastAddSignerEntry?.signer == .device(publicKey: publicKey, name: "Test Device"))
    }

    @Test
    func omitsDeviceSignerWhenNotRequested() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: false)
        )

        #expect(walletService.lastCreateWalletParams?.config.delegatedSigners == nil)
        #expect(keyStorage.pendingKeys.isEmpty)
        #expect(keyStorage.keysByAddress.isEmpty)
        #expect(wallet.deviceSignerKeyStorage == nil)
    }

    @Test
    func sendsEachSignerAsALocator() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()

        _ = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            signers: [
                .phone("+14155552671", channel: .whatsapp),
                .email("alice@example.com"),
                .externalWallet("0xABC")
            ],
            options: nil
        )

        let entries = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        #expect(entries.map(\.signer) == [
            .locator(.phone("+14155552671")),
            .locator(.email("alice@example.com")),
            .locator(.externalWallet(address: "0xABC"))
        ])
    }

    @Test(arguments: [false, true])
    func registersOneDeviceSignerWhenTheSignerListHasDevice(deviceSignerOption: Bool) async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            signers: [.device, .email("alice@example.com")],
            options: WalletOptions(deviceSigner: deviceSignerOption)
        )

        let entries = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        let deviceKey = try #require(DevicePublicKey(publicKeyBase64: publicKeyBase64))
        #expect(entries.count == 2)
        #expect(entries.contains { $0.signer == .device(publicKey: deviceKey, name: "Test Device") })
        #expect(entries.contains { $0.signer == .locator(.email("alice@example.com")) })
    }

    @Test
    func keepsTheSignersWhenTheProviderRejectsTheDeviceSigner() async throws {
        walletService.createWalletFixture = try loadSolanaWalletFixture()
        walletService.createWalletErrors = [.deviceSignerNotSupported("not supported")]

        _ = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            signers: [.email("alice@example.com")],
            options: WalletOptions(deviceSigner: true)
        )

        let retried = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        #expect(retried.map(\.signer) == [.locator(.email("alice@example.com"))])
    }

    @Test
    func registersAnMLDSA87DeviceKeyForANewStellarWallet() async throws {
        keyStorage.supportedMLDSAAlgorithms = [.mlDSA65, .mlDSA87]
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")

        let wallet = try await createStellarWallet()

        let entries = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        let expectedKey = try #require(
            DevicePublicKey(publicKeyBase64: MockDeviceSignerKeyStorage.mlDSAPublicKey(.mlDSA87).base64EncodedString())
        )
        #expect(entries.map(\.signer) == [.device(publicKey: expectedKey, name: "Test Device")])
        try await wallet.useSigner(.device)
        #expect(await wallet.selectedSigner?.locator?.value == MockDeviceSignerKeyStorage.mlDSALocator(.mlDSA87))
    }

    @Test
    func registersAP256DeviceKeyForANewStellarWalletWhenTheDeviceCannotMakeMLDSA87() async throws {
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")

        let wallet = try await createStellarWallet()

        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        #expect(Data(base64Encoded: publicKeyBase64)?.count == 65)
        #expect(walletService.createWalletCallCount == 1)
    }

    @Test(arguments: [
        ("solana", "WalletSolanaEmail"),
        ("base-sepolia", "WalletEVMEmail")
    ])
    func keepsP256ForANewEVMOrSolanaWallet(chain: String, fixture: String) async throws {
        keyStorage.supportedMLDSAAlgorithms = [.mlDSA65, .mlDSA87]
        walletService.createWalletFixture = try loadFixture(fixture)

        let wallet = try await makeWallets().createWallet(
            chain: Chain(chain),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        #expect(Data(base64Encoded: publicKeyBase64)?.count == 65)
    }

    @Test
    func retriesOnceWithAP256DeviceKeyWhenTheMLDSAKeyTypeIsRejected() async throws {
        keyStorage.supportedMLDSAAlgorithms = [.mlDSA87]
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")
        walletService.createWalletErrors = [.deviceSignerKeyTypeNotSupported("not supported")]
        let mlDSAKeyBase64 = MockDeviceSignerKeyStorage.mlDSAPublicKey(.mlDSA87).base64EncodedString()

        let wallet = try await createStellarWallet()

        #expect(walletService.createWalletCallCount == 2)
        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        let p256Key = try #require(DevicePublicKey(publicKeyBase64: publicKeyBase64))
        let mlDSAKey = try #require(DevicePublicKey(publicKeyBase64: mlDSAKeyBase64))
        let sentKeys = walletService.allCreateWalletParams.map { $0.config.delegatedSigners?.map(\.signer) }
        #expect(sentKeys == [
            [.device(publicKey: mlDSAKey, name: "Test Device")],
            [.device(publicKey: p256Key, name: "Test Device")]
        ])
        #expect(Data(base64Encoded: publicKeyBase64)?.count == 65)
        #expect(!keyStorage.hasKey(publicKeyBase64: mlDSAKeyBase64))
        #expect(await wallet.needsRecovery() == false)
    }

    @Test
    func surfacesTheP256RetryErrorWhenTheMLDSAKeyTypeIsRejected() async throws {
        keyStorage.supportedMLDSAAlgorithms = [.mlDSA87]
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")
        walletService.createWalletErrors = [
            .deviceSignerKeyTypeNotSupported("not supported"),
            .walletGeneric("backend down")
        ]

        await #expect {
            _ = try await createStellarWallet()
        } throws: { error in
            guard case .walletGeneric = error as? WalletError else { return false }
            return true
        }
        #expect(walletService.createWalletCallCount == 2)
        #expect(keyStorage.pendingKeys.isEmpty)
        #expect(keyStorage.keysByAddress.isEmpty)
    }

    @Test(arguments: MockDeviceSignerKeyStorage.ML_DSA_ALGORITHMS)
    func assignsAPendingMLDSAKeyListedByItsHashOnGetWallet(algorithm: DeviceKeyAlgorithm) async throws {
        keyStorage.supportedMLDSAAlgorithms = [algorithm]
        _ = try await keyStorage.generateKey(address: nil, allowing: [algorithm])
        walletService.getWalletFixture = try loadFixture("WalletStellarRecoveryMethods")
        walletService.getWalletSignerLocators = [MockDeviceSignerKeyStorage.mlDSALocator(algorithm)]

        let wallet = try #require(
            try await makeWallets().getWallet(chain: Chain("stellar"), options: WalletOptions(deviceSigner: true))
        )

        #expect(
            await keyStorage.getKey(address: wallet.address)
                == MockDeviceSignerKeyStorage.mlDSAPublicKey(algorithm).base64EncodedString()
        )
        #expect(keyStorage.pendingKeys.isEmpty)
    }
}

@Suite("Wallet Creation with a recovery signer list", .tags(.unit))
struct RecoverySignerListCreationTests {
    private let walletService = MockSmartWalletService()

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(
            service: walletService,
            deviceSignerKeyStorage: MockDeviceSignerKeyStorage()
        )
    }

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    @Test(arguments: [
        ("solana", "WalletSolanaRecoveryMethods", 2),
        ("solana", "WalletSolanaRecoveryMethods", 1),
        ("base-sepolia", "WalletEVMEmail", 2),
        ("base-sepolia", "WalletEVMEmail", 1)
    ])
    func sendsTheListUnderRecoveryMethods(
        chain: String,
        fixture: String,
        count: Int
    ) async throws {
        walletService.createWalletFixture = try loadFixture(fixture)
        let signers = (0..<count).map { MockSigner(email: "signer\($0)@example.com") }

        _ = try await makeWallets().createWallet(chain: Chain(chain), recoveryMethods: signers, options: nil)

        let config = try #require(walletService.lastCreateWalletParams?.config)
        #expect(config.adminSigner == nil)
        #expect(config.recoveryMethods?.count == count)
    }

    @Test func keepsASingleRecoveryMethodAsIsOnAChainThatAcceptsAList() throws {
        let resolved = try RecoveryInput.single(MockSigner()).resolved(for: Chain("solana"))

        guard case .single = resolved else {
            Issue.record("A single recovery method must stay single on Solana")
            return
        }
    }

    @Test func sendsASingleRecoveryMethodUnderAdminSigner() async throws {
        let config = await RecoveryInput.single(MockSigner()).inputConfig(delegatedSigners: nil)

        #expect(config.adminSigner != nil)
        #expect(config.recoveryMethods == nil)
    }

    @Test func activatesTheApiFirstRecoverySignerNotTheCallerFirst() async throws {
        walletService.createWalletFixture = try loadFixture("WalletSolanaRecoveryMethods")
        let alice = MockSigner(email: "alice@example.com")
        let bob = MockSigner(email: "bob@example.com")

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [bob, alice],
            options: nil
        )

        #expect(wallet.signer as? MockSigner === alice)
    }

    @Test func fallsBackToTheCallerFirstSignerWhenNoneMatchesTheApi() async throws {
        walletService.createWalletFixture = try loadFixture("WalletSolanaRecoveryMethods")
        let carol = MockSigner(email: "carol@example.com")
        let dave = MockSigner(email: "dave@example.com")

        let wallet = try await makeWallets().createWallet(
            chain: Chain("solana"),
            recoveryMethods: [carol, dave],
            options: nil
        )

        #expect(wallet.signer as? MockSigner === carol)
    }

    @Test func initializesEverySignerBeforeCreating() async throws {
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")
        let alice = MockSigner(email: "alice@example.com")
        let bob = MockSigner(email: "bob@example.com")

        _ = try await makeWallets().createWallet(chain: Chain("stellar"), recoveryMethods: [alice, bob], options: nil)

        #expect(alice.initializeCallCount == 1)
        #expect(bob.initializeCallCount == 1)
    }

    @Test func rejectsAnEmptyList() async throws {
        let wallets = makeWallets()

        await #expect {
            _ = try await wallets.createWallet(chain: Chain("solana"), recoveryMethods: [any Signer](), options: nil)
        } throws: { error in
            guard case .recoveryConfigRejected(let code, _) = error as? WalletError else { return false }
            return code == .invalidConfig
        }
        #expect(walletService.createWalletCallCount == 0)
    }

    @Test func rejectsAPasskeyRecoveryMethodOnSolanaBeforeCallingTheApi() async throws {
        let wallets = makeWallets()

        await #expect {
            _ = try await wallets.createWallet(
                chain: Chain("solana"),
                recoveryMethods: [PasskeySigner(name: "alice", host: "example.com")],
                options: nil
            )
        } throws: { error in
            guard case .recoveryConfigRejected(let code, _) = error as? WalletError else { return false }
            return code == .signerNotAllowed
        }
        #expect(walletService.createWalletCallCount == 0)
    }

    private func sentRecoveryConfig() throws -> SentRecoveryConfig {
        let config = try #require(walletService.lastCreateWalletParams?.config)
        return try JSONDecoder().decode(SentRecoveryConfig.self, from: JSONEncoder().encode(config))
    }

    @Test(arguments: [
        ExternalWalletRecoveryCase(
            chain: "base-sepolia",
            fixture: "WalletEVMKeypair",
            address: "0x1234567890123456789012345678901234567890"
        ),
        ExternalWalletRecoveryCase(
            chain: "solana",
            fixture: "WalletSolanaKeypair",
            address: "EX2jMfAdfUKSqh7415jsTzGE1KMepXPeqM4vXyCpVXGc"
        ),
        ExternalWalletRecoveryCase(
            chain: "stellar",
            fixture: "WalletStellarExternalWallet",
            address: "GDQP2KPQGKIHYJGXNUIYOMHARUARCA7DJT5FO2FFOOKY3B2WSQHG4W37"
        )
    ])
    func sendsAnExternalWalletRecoverySigner(_ recovery: ExternalWalletRecoveryCase) async throws {
        walletService.createWalletFixture = try loadFixture(recovery.fixture)

        let wallet = try await makeWallets().createWallet(
            chain: Chain(recovery.chain),
            recoveryMethods: [ExternalWalletSigner(address: recovery.address, onSign: { _ in "" })],
            options: nil
        )

        #expect(try sentRecoveryConfig().methods == [.init(type: "external-wallet", address: recovery.address)])
        #expect(wallet.signer is ExternalWalletSigner)
    }
}

struct ExternalWalletRecoveryCase: Sendable, CustomTestStringConvertible {
    let chain: String
    let fixture: String
    let address: String

    var testDescription: String { chain }
}

private struct SentRecoveryConfig: Decodable {
    struct Method: Decodable, Equatable {
        let type: String
        let address: String?
    }

    let adminSigner: Method?
    let recoveryMethods: [Method]?

    var methods: [Method] { (adminSigner.map { [$0] } ?? []) + (recoveryMethods ?? []) }
}
