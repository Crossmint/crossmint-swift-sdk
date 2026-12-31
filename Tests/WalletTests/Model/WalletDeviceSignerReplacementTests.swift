//
//  WalletDeviceSignerReplacementTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import Foundation
import Testing
import TestsUtils

@testable import Wallet

private let OLD_DEVICE = "device:old-key-of-this-phone"
private let IDLE_DEVICE = "device:idle-phone"
private let ACTIVE_DEVICE = "device:active-phone"
private let PASSKEY = "passkey:laptop"
private let SIGNER_LIMIT = WalletError.recoveryConfigRejected(code: .signerLimitExceeded, message: "Too many signers")

private func isSignerLimit(_ error: any Error) -> Bool {
    guard case .recoveryConfigRejected(code: .signerLimitExceeded, _) = error as? WalletError else { return false }
    return true
}

private func transaction<Model: TransactionApiModel>(_ fileName: String, as type: Model.Type) throws -> Model {
    try GetFromFile.getModelFrom(fileName: fileName, bundle: Bundle.module)
}

private struct Phone {
    let walletService = MockSmartWalletService()
    let storage = MockDeviceSignerKeyStorage()

    func loadWallet(
        fixture: String = "WalletSolanaEmail",
        listing signers: [String],
        fields: [String: [String: Any]] = [:],
        saved: String? = nil
    ) throws -> Wallet {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "json"))
        let fixtureData = try Data(contentsOf: url)
        walletService.getWalletFixture = fixtureData
        walletService.getWalletSignerLocators = signers
        walletService.getWalletSignerFields = fields
        walletService.removeSignerResult = try transaction(
            "RemoveSignerTransactionSuccess", as: SolanaTransactionApiModel.self
        )
        let model = try MockSmartWalletService.walletModel(
            from: fixtureData, signerLocators: signers, signerFields: fields
        )
        storage.savedLocatorsByAddress[model.address] = saved
        switch model.chainType {
        case .evm:
            return try EVMWallet(
                smartWalletService: walletService, signer: MockSigner(), baseModel: model,
                evmChain: .baseSepolia, deviceSignerKeyStorage: storage
            )
        case .stellar:
            return try StellarWallet(
                smartWalletService: walletService, signer: MockSigner(email: "alice@example.com"), baseModel: model,
                stellarChain: .stellar, deviceSignerKeyStorage: storage
            )
        default:
            return try SolanaWallet(
                smartWalletService: walletService, signer: MockSigner(), baseModel: model,
                solanaChain: .solana, deviceSignerKeyStorage: storage
            )
        }
    }

    func savedLocator(of wallet: Wallet) -> String? {
        storage.savedLocatorsByAddress[wallet.address]
    }
}

@Suite("Wallet device signer replacement", .tags(.unit))
struct WalletDeviceSignerReplacementTests {
    private let phone = Phone()
    private var walletService: MockSmartWalletService { phone.walletService }
    private var storage: MockDeviceSignerKeyStorage { phone.storage }

    @Test func removesTheOldSignerOfThisDeviceAndSavesTheNewOne() async throws {
        let wallet = try phone.loadWallet(listing: [ACTIVE_DEVICE, OLD_DEVICE], saved: OLD_DEVICE)

        try await wallet.recover()

        #expect(walletService.getWalletSignerLocators == [ACTIVE_DEVICE])
        #expect(phone.savedLocator(of: wallet) == (await wallet.localDeviceSigner())?.value)
        #expect(await !wallet.needsRecovery())
    }

    @Test(arguments: [nil, OLD_DEVICE])
    func keepsOtherSignersWhenTheOldSignerIsNotKnownOrNotListed(saved: String?) async throws {
        let wallet = try phone.loadWallet(listing: [IDLE_DEVICE, ACTIVE_DEVICE], saved: saved)

        try await wallet.recover()

        #expect(walletService.removeSignerCallCount == 0)
        #expect(phone.savedLocator(of: wallet) == (await wallet.localDeviceSigner())?.value)
    }

    @Test func triesAFailedRemovalAgainOnTheNextRecovery() async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        walletService.removeSignerError = .transactionGeneric("offline")

        try await wallet.recover()

        #expect(await !wallet.needsRecovery())
        #expect(walletService.getWalletSignerLocators == [OLD_DEVICE])

        walletService.removeSignerError = nil
        try await wallet.recover()

        #expect(walletService.getWalletSignerLocators == [])
        #expect(walletService.addSignerCallCount == 1)
        #expect(phone.savedLocator(of: wallet) == (await wallet.localDeviceSigner())?.value)
    }

    @Test func triesTheRemovalAgainWhenTheWalletCouldNotBeRead() async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        walletService.getWalletError = .walletGeneric("offline")

        try await wallet.recover()
        #expect(walletService.removeSignerCallCount == 0)

        walletService.getWalletError = nil
        try await wallet.recover()

        #expect(walletService.getWalletSignerLocators == [])
    }

    @Test func sendsNoRequestWhenTheOldSignerIsAlreadyReplaced() async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        try await wallet.recover()
        let requests = walletService.getWalletCallCount

        try await wallet.recover()

        #expect(walletService.getWalletCallCount == requests)
        #expect(walletService.removeSignerCallCount == 1)
    }

    @Test func recoversWhenTheLocatorCannotBeSaved() async throws {
        let wallet = try phone.loadWallet(listing: [ACTIVE_DEVICE])
        storage.saveSignerLocatorError = .storageError(-34018)

        try await wallet.recover()

        #expect(await !wallet.needsRecovery())
    }

    @Test(arguments: [true, false])
    func savesTheSignerOfAnExistingInstallOnlyWhenTheWalletListsIt(listed: Bool) async throws {
        let publicKey = try await storage.generateKey(address: "7ZN9rAofFVVP1WKqfKozsVWQYcDj2u9juYyRkrKUVR8Y")
        let locator = "device:\(publicKey)"
        let wallet = try phone.loadWallet(listing: listed ? [IDLE_DEVICE, locator] : [IDLE_DEVICE, ACTIVE_DEVICE])

        _ = await wallet.needsRecovery()

        #expect(phone.savedLocator(of: wallet) == (listed ? locator : nil))
    }

    @Test func waitsUntilTheNewSignerIsActive() async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        walletService.getSignerResultQueue = [registration(status: "awaiting-approval")]

        try await wallet.recover()

        #expect(walletService.getSignerCallCount == 2)
        #expect(walletService.getWalletSignerLocators == [])
    }

    @Test func keepsTheOldSignerUntilTheNewOneIsActive() async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        walletService.getSignerResult = registration(status: "failed")

        try await wallet.recover()

        #expect(walletService.removeSignerCallCount == 0)
        #expect(phone.savedLocator(of: wallet) == OLD_DEVICE)
    }

    @Test func keepsTheOldSignerThatIsOnlyOnAnotherChain() async throws {
        let wallet = try phone.loadWallet(
            fixture: "WalletEVMEmail",
            listing: [OLD_DEVICE],
            fields: [OLD_DEVICE: ["chains": ["optimism-sepolia": ["createdAt": 1_000]]]],
            saved: OLD_DEVICE
        )

        try await wallet.recover()

        #expect(walletService.removeSignerCallCount == 0)
        #expect(phone.savedLocator(of: wallet) == OLD_DEVICE)
    }

    private func registration(status: String) -> AddDelegatedSignerResponse {
        AddDelegatedSignerResponse(
            chains: nil,
            transaction: RegistrationTransaction(id: "registration", status: status)
        )
    }

    private func loadWalletWithAnApprovedPendingKey() async throws -> Wallet {
        let wallet = try phone.loadWallet(
            fixture: "WalletStellarQuorumThenEmail", listing: [OLD_DEVICE], saved: OLD_DEVICE
        )
        wallet.pendingDeviceKey = PendingDeviceKey(
            transactionId: UUID().uuidString,
            publicKeyBase64: try await storage.generateKey(address: nil),
            storage: storage
        )
        walletService.fetchTransactionResult = try transaction(
            "RemoveSignerTransactionSuccess", as: SolanaTransactionApiModel.self
        )
        walletService.removeSignerResult = try transaction(
            "StellarTransactionAwaitingQuorum", as: StellarTransactionApiModel.self
        )
        return wallet
    }

    @Test func returnsTheRemovalThatTheQuorumMembersApprove() async throws {
        let wallet = try await loadWalletWithAnApprovedPendingKey()
        let removal = try #require(walletService.removeSignerResult)

        let returned = try await wallet.recover()

        #expect(returned?.id == removal.toDomain().id)
        #expect(walletService.removeSignerLastLocator == OLD_DEVICE)
        #expect(await !wallet.needsRecovery())
        #expect(try await wallet.recover() == nil)
        #expect(walletService.removeSignerCallCount == 1)
    }

    @Test func leavesTheQuorumRemovalToRecoverWhenASendActivatesTheNewSigner() async throws {
        let wallet = try await loadWalletWithAnApprovedPendingKey()

        _ = try? await wallet.send(wallet.address, "stellar:usdc", 1, prepareOnly: true)

        #expect(await !wallet.needsRecovery())
        #expect(walletService.removeSignerCallCount == 0)
        #expect(try await wallet.recover() != nil)
        #expect(walletService.removeSignerLastLocator == OLD_DEVICE)
    }

    @Suite("when the wallet is full", .tags(.unit))
    struct SignerLimitTests {
        private let phone = Phone()
        private var walletService: MockSmartWalletService { phone.walletService }

        private func activity(_ dates: [String: TimeInterval], recordCount: Int = 1) -> ApprovalActivityPage {
            ApprovalActivityPage(
                recordCount: recordCount,
                latestApprovals: Dictionary(uniqueKeysWithValues: dates.map {
                    (SignerLocator(orUnknown: $0.key), Date(timeIntervalSince1970: $0.value))
                })
            )
        }

        @Test func removesTheSavedSignerBeforeALessActiveOne() async throws {
            let wallet = try phone.loadWallet(listing: [IDLE_DEVICE, OLD_DEVICE], saved: OLD_DEVICE)
            walletService.addSignerErrors = [SIGNER_LIMIT]
            walletService.approvalActivityPages[.transactions] = activity([OLD_DEVICE: 9_000])

            try await wallet.recover()

            #expect(walletService.getWalletSignerLocators == [IDLE_DEVICE])
            #expect(await !wallet.needsRecovery())
            #expect(phone.savedLocator(of: wallet) == (await wallet.localDeviceSigner())?.value)
        }

        @Test(arguments: [
            [IDLE_DEVICE: 1_000, ACTIVE_DEVICE: 2_000],
            [ACTIVE_DEVICE: 2_000]
        ])
        func removesTheLeastRecentlyActiveDeviceSigner(approvals: [String: TimeInterval]) async throws {
            let wallet = try phone.loadWallet(listing: [PASSKEY, ACTIVE_DEVICE, IDLE_DEVICE])
            walletService.addSignerErrors = [SIGNER_LIMIT]
            walletService.approvalActivityPages[.transactions] = activity(approvals)

            try await wallet.recover()

            #expect(walletService.getWalletSignerLocators == [PASSKEY, ACTIVE_DEVICE])
            #expect(await !wallet.needsRecovery())
        }

        @Test func countsTheRegistrationOfASignerAsActivity() async throws {
            let wallet = try phone.loadWallet(
                listing: [ACTIVE_DEVICE, IDLE_DEVICE],
                fields: [
                    ACTIVE_DEVICE: ["transaction": ["createdAt": "2026-12-01T10:00:00.000Z"]],
                    IDLE_DEVICE: ["transaction": ["createdAt": 1_000]]
                ]
            )
            walletService.addSignerErrors = [SIGNER_LIMIT]
            walletService.approvalActivityPages[.transactions] = activity([IDLE_DEVICE: 5_000])

            try await wallet.recover()

            #expect(walletService.getWalletSignerLocators == [ACTIVE_DEVICE])
        }

        @Test func considersOnlyTheSignersOfThisChainAndTheirSignaturesOnEVM() async throws {
            let otherChainDevice = "device:optimism-phone"
            let wallet = try phone.loadWallet(
                fixture: "WalletEVMEmail",
                listing: [otherChainDevice, ACTIVE_DEVICE, IDLE_DEVICE],
                fields: [
                    otherChainDevice: ["chains": ["optimism-sepolia": ["createdAt": 1_000]]],
                    ACTIVE_DEVICE: ["chains": ["base-sepolia": ["createdAt": 2_000]]],
                    IDLE_DEVICE: ["chains": ["base-sepolia": ["createdAt": 3_000]]]
                ]
            )
            walletService.addSignerErrors = [SIGNER_LIMIT]
            walletService.approvalActivityPages[.signatures] = activity([ACTIVE_DEVICE: 4_000])

            try await wallet.recover()

            #expect(walletService.getWalletSignerLocators == [otherChainDevice, ACTIVE_DEVICE])
        }

        enum Obstacle: CaseIterable {
            case noDeviceSigner, unreadableHistory, longHistory, unreadableRegistration
        }

        @Test(arguments: Obstacle.allCases)
        func removesNothingWhenNoSignerIsSafeToRemove(obstacle: Obstacle) async throws {
            let wallet = try phone.loadWallet(
                listing: [PASSKEY, IDLE_DEVICE, ACTIVE_DEVICE],
                fields: obstacle == .unreadableRegistration
                    ? [IDLE_DEVICE: ["transaction": ["createdAt": "yesterday"]]]
                    : [:]
            )
            walletService.addSignerErrors = [SIGNER_LIMIT]
            if obstacle == .noDeviceSigner {
                walletService.getWalletSignerLocators = [PASSKEY]
            }
            if obstacle == .unreadableHistory {
                walletService.approvalActivityError = .walletGeneric("Failed to decode")
            }
            if obstacle == .longHistory {
                walletService.approvalActivityPages[.transactions] = activity([ACTIVE_DEVICE: 1_000], recordCount: 50)
            }

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(walletService.removeSignerCallCount == 0)
            #expect(await wallet.needsRecovery())
        }

        @Test func removesNothingWhenAQuorumApproves() async throws {
            let wallet = try phone.loadWallet(
                fixture: "WalletStellarQuorumThenEmail", listing: [OLD_DEVICE, IDLE_DEVICE], saved: OLD_DEVICE
            )
            walletService.addSignerErrors = [SIGNER_LIMIT]

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(walletService.removeSignerCallCount == 0)
        }

        @Test func reportsTheLimitWhenTheRemovalFails() async throws {
            let wallet = try phone.loadWallet(listing: [OLD_DEVICE, IDLE_DEVICE], saved: OLD_DEVICE)
            walletService.addSignerErrors = [SIGNER_LIMIT]
            walletService.removeSignerError = .transactionGeneric("offline")

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(walletService.addSignerCallCount == 1)
        }

        @Test func removesOnlyOneSignerWhenTheWalletStaysFull() async throws {
            let wallet = try phone.loadWallet(listing: [IDLE_DEVICE, ACTIVE_DEVICE])
            walletService.addSignerError = SIGNER_LIMIT

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(walletService.removeSignerCallCount == 1)
            #expect(walletService.addSignerCallCount == 2)
        }

        @Test func reportsTheLimitAndRemovesNothingWhenAddingADeviceSigner() async throws {
            let wallet = try phone.loadWallet(listing: [OLD_DEVICE, IDLE_DEVICE], saved: OLD_DEVICE)
            walletService.addSignerErrors = [SIGNER_LIMIT]

            await #expect { try await wallet.addSigner(.device) } throws: { isSignerLimit($0) }

            #expect(walletService.removeSignerCallCount == 0)
            #expect(phone.storage.pendingKeys.isEmpty)
        }
    }
}
