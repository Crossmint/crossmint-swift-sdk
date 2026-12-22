import CrossmintCommonTypes
import DeviceSigner
import Foundation
import Testing
import TestsUtils

@testable import Wallet

private func makeSolanaWallet(
    walletService: MockSmartWalletService,
    storage: MockDeviceSignerKeyStorage
) throws -> SolanaWallet {
    let baseModel: WalletApiModel = try GetFromFile.getModelFrom(
        fileName: "WalletSolanaEmail",
        bundle: Bundle.module
    )
    return try SolanaWallet(
        smartWalletService: walletService,
        signer: MockSigner(),
        baseModel: baseModel,
        solanaChain: .solana,
        onTransactionStart: nil,
        deviceSignerKeyStorage: storage
    )
}

@Suite("Wallet localDeviceSigner", .tags(.unit))
struct WalletLocalDeviceSignerTests {

    @Test func returnsTheDeviceLocatorWhenTheStorageHoldsTheWalletKey() async throws {
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeSolanaWallet(walletService: MockSmartWalletService(), storage: storage)
        let publicKeyBase64 = try await storage.generateKey(address: wallet.address)

        #expect(await wallet.localDeviceSigner() == .device(publicKey: publicKeyBase64))
    }

    @Test func returnsNilWhenTheStorageHasNoKeyForTheWallet() async throws {
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeSolanaWallet(walletService: MockSmartWalletService(), storage: storage)

        #expect(await wallet.localDeviceSigner() == nil)
    }

    @Test(arguments: MockDeviceSignerKeyStorage.ML_DSA_ALGORITHMS)
    func keepsAnMLDSAKeyThatTheWalletStillListsAfterAnApproval(algorithm: DeviceKeyAlgorithm) async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        storage.supportedMLDSAAlgorithms = [algorithm]
        let fixture = try Data(contentsOf: try #require(
            Bundle.module.url(forResource: "WalletStellarRecoveryMethods", withExtension: "json")
        ))
        let locator = MockDeviceSignerKeyStorage.mlDSALocator(algorithm)
        let baseModel = try MockSmartWalletService.walletModel(from: fixture, signerLocators: [locator])
        walletService.getWalletResult = baseModel
        _ = try await storage.generateKey(address: baseModel.address, allowing: [algorithm])
        let wallet = try StellarWallet(
            smartWalletService: walletService,
            signer: MockSigner(email: "alice@example.com"),
            baseModel: baseModel,
            stellarChain: .stellar,
            deviceSignerKeyStorage: storage
        )
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "RemoveSignerTransactionSuccess",
            bundle: Bundle.module
        ) as SolanaTransactionApiModel

        _ = try await wallet.approve(transactionId: "cb99f2e5-e859-4cf3-88d8-f3c89f602d27")

        #expect(await wallet.localDeviceSigner()?.value == locator)
        #expect(storage.deleteKeyCallCount == 0)
    }
}
