import CrossmintCommonTypes
import CryptoKit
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

    @Test func keepsAnMLDSA87KeyThatTheWalletStillListsAfterAnApproval() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        storage.supportsMLDSA87 = true
        let fixture = try Data(contentsOf: try #require(
            Bundle.module.url(forResource: "WalletStellarRecoveryMethods", withExtension: "json")
        ))
        let hash = Data(SHA256.hash(data: MockDeviceSignerKeyStorage.ML_DSA_87_PUBLIC_KEY)).base64EncodedString()
        let baseModel = try MockSmartWalletService.walletModel(from: fixture, signerLocators: ["device:\(hash)"])
        walletService.getWalletResult = baseModel
        _ = try await storage.generateKey(address: baseModel.address, allowing: [.mlDSA87])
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

        #expect(await wallet.localDeviceSigner() == .device(publicKey: hash))
        #expect(storage.deleteKeyCallCount == 0)
    }
}
