//
//  WalletPendingDeviceKeyTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 29/10/26.
//

import Foundation
import Testing
import TestsUtils

@testable import Wallet

private let PENDING_TRANSACTION_ID = "cb99f2e5-e859-4cf3-88d8-f3c89f602d27"
private let OLD_DEVICE =
    "device:BEBBQkNERUZHSElKS0xNTk9QUVJTVFVWV1hZWltcXV5fYGFiY2RlZmdoaWprbG1ub3BxcnN0dXZ3eHl6e3x9fn8="

@Suite("Wallet pending device key", .tags(.unit))
struct WalletPendingDeviceKeyTests {
    private func makeWallet(
        fixture: String,
        walletService: MockSmartWalletService,
        storage: MockDeviceSignerKeyStorage
    ) throws -> StellarWallet {
        let baseModel: WalletApiModel = try GetFromFile.getModelFrom(fileName: fixture, bundle: Bundle.module)
        walletService.getWalletResult = baseModel
        return try StellarWallet(
            smartWalletService: walletService,
            signer: MockSigner(email: "alice@example.com"),
            baseModel: baseModel,
            stellarChain: .stellar,
            deviceSignerKeyStorage: storage
        )
    }

    @Test func stopsRecoveringOnceTheQuorumApprovedThePendingKey() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeWallet(
            fixture: "WalletStellarQuorumThenEmail",
            walletService: walletService,
            storage: storage
        )
        let publicKey = try await storage.generateKey(address: nil)
        wallet.pendingDeviceKey = PendingDeviceKey(
            transactionId: PENDING_TRANSACTION_ID,
            publicKeyBase64: publicKey,
            storage: storage
        )
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "RemoveSignerTransactionSuccess",
            bundle: Bundle.module
        ) as SolanaTransactionApiModel

        let pending = try await wallet.recover()

        #expect(pending == nil)
        #expect(walletService.addSignerCallCount == 0)
        #expect(await storage.getKey(address: wallet.address) == publicKey)
        #expect(await !wallet.needsRecovery())
    }

    @Test func resumesThePendingKeyAfterARelaunch() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let publicKey = try await storage.generateKey(address: nil)
        let wallet = try makeWallet(
            fixture: "WalletStellarQuorumPendingDevice",
            walletService: walletService,
            storage: storage
        )
        walletService.getSignerResponses = [
            SignerLocator.device(publicKey: publicKey).value: AddDelegatedSignerResponse(
                chains: nil,
                transaction: RegistrationTransaction(id: PENDING_TRANSACTION_ID, status: "awaiting-approval")
            )
        ]
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "StellarTransactionAwaitingQuorum",
            bundle: Bundle.module
        ) as StellarTransactionApiModel

        let pending = try await wallet.recover()

        #expect(pending?.id == PENDING_TRANSACTION_ID)
        #expect(walletService.addSignerCallCount == 0)
        #expect(await wallet.needsRecovery())
    }

    @Test func resumesThePendingKeyAfterARelaunchWhileTheOldDeviceIsStillListed() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let publicKey = try await storage.generateKey(address: nil)
        let wallet = try makeWallet(
            fixture: "WalletStellarQuorumReplacedDevice",
            walletService: walletService,
            storage: storage
        )
        walletService.getSignerResponses = [
            SignerLocator.device(publicKey: publicKey).value: AddDelegatedSignerResponse(
                chains: nil,
                transaction: RegistrationTransaction(id: PENDING_TRANSACTION_ID, status: "awaiting-approval")
            )
        ]
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "StellarTransactionAwaitingQuorum",
            bundle: Bundle.module
        ) as StellarTransactionApiModel

        #expect(await wallet.needsRecovery())
        let pending = try await wallet.recover()

        #expect(pending?.id == PENDING_TRANSACTION_ID)
        #expect(walletService.addSignerCallCount == 0)
    }

    private func makeWalletWithARestoredApprovedKey(
        walletService: MockSmartWalletService,
        storage: MockDeviceSignerKeyStorage
    ) async throws -> StellarWallet {
        let publicKey = try await storage.generateKey(address: nil)
        let wallet = try makeWallet(
            fixture: "WalletStellarQuorumReplacedDevice",
            walletService: walletService,
            storage: storage
        )
        walletService.getSignerResponses = [
            SignerLocator.device(publicKey: publicKey).value: AddDelegatedSignerResponse(
                chains: nil,
                transaction: RegistrationTransaction(id: PENDING_TRANSACTION_ID, status: "success")
            )
        ]
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "RemoveSignerTransactionSuccess",
            bundle: Bundle.module
        ) as SolanaTransactionApiModel
        return wallet
    }

    @Test func keepsTheOtherDeviceSignerWhenARestoredKeyIsApproved() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try await makeWalletWithARestoredApprovedKey(walletService: walletService, storage: storage)

        try await wallet.recover()

        #expect(await storage.getKey(address: wallet.address) != nil)
        #expect(walletService.removeSignerCallCount == 0)
    }

    @Test(arguments: [false, true])
    func returnsTheRemovalOfTheOldSignerFromRecoverOnly(sendsFirst: Bool) async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try await makeWalletWithARestoredApprovedKey(walletService: walletService, storage: storage)
        storage.savedLocatorsByAddress[wallet.address] = OLD_DEVICE
        let removal = try GetFromFile.getModelFrom(
            fileName: "StellarTransactionAwaitingQuorum",
            bundle: Bundle.module
        ) as StellarTransactionApiModel
        walletService.removeSignerResult = removal

        if sendsFirst {
            _ = try? await wallet.send(wallet.address, "stellar:usdc", 1, prepareOnly: true)
        }

        #expect(try await wallet.recover()?.id == removal.toDomain().id)
        #expect(walletService.removeSignerLastLocator == OLD_DEVICE)
        #expect(try await wallet.recover() == nil)
    }

    @Test func leavesTheOldDeviceSignerAloneOnceTheQuorumApprovesTheNewKey() async throws {
        let walletService = MockSmartWalletService()
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeWallet(
            fixture: "WalletStellarQuorumPendingDevice",
            walletService: walletService,
            storage: storage
        )
        try await wallet.useRecoveryMethod(.email("alice@example.com"))
        walletService.addSignerResult = AddDelegatedSignerResponse(
            chains: nil,
            transaction: RegistrationTransaction(id: PENDING_TRANSACTION_ID, status: "awaiting-approval")
        )
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "StellarTransactionAwaitingQuorum",
            bundle: Bundle.module
        ) as StellarTransactionApiModel
        let pending = try await wallet.recover()
        walletService.fetchTransactionResult = try GetFromFile.getModelFrom(
            fileName: "RemoveSignerTransactionSuccess",
            bundle: Bundle.module
        ) as SolanaTransactionApiModel

        _ = try await wallet.approve(transactionId: try #require(pending).id)

        #expect(await !wallet.needsRecovery())
        #expect(walletService.removeSignerCallCount == 0)
    }
}
