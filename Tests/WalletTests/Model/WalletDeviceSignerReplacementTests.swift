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
        walletService.removeSignerResult = try GetFromFile.getModelFrom(
            fileName: "RemoveSignerTransactionSuccess",
            bundle: Bundle.module
        ) as SolanaTransactionApiModel
        let model = try MockSmartWalletService.walletModel(
            from: fixtureData, signerLocators: signers, signerFields: fields
        )
        storage.savedLocatorsByAddress[model.address] = saved
        if model.chainType == .evm {
            return try EVMWallet(
                smartWalletService: walletService, signer: MockSigner(), baseModel: model,
                evmChain: .baseSepolia, deviceSignerKeyStorage: storage
            )
        }
        return try SolanaWallet(
            smartWalletService: walletService, signer: MockSigner(), baseModel: model,
            solanaChain: .solana, deviceSignerKeyStorage: storage
        )
    }
}

private func signers(of wallet: Wallet) async throws -> [String] {
    try await wallet.signers().map(\.locator.value)
}

@Suite("Wallet device signer replacement", .tags(.unit))
struct WalletDeviceSignerReplacementTests {
    private let phone = Phone()
    private var walletService: MockSmartWalletService { phone.walletService }

    enum Failure: CaseIterable {
        case readingTheWallet, removingTheSigner
    }

    @Test(arguments: Failure.allCases)
    func removesTheOldSignerOnTheNextRecoveryAfterAFailure(failure: Failure) async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        switch failure {
        case .readingTheWallet: walletService.getWalletError = .walletGeneric("offline")
        case .removingTheSigner: walletService.removeSignerError = .transactionGeneric("offline")
        }

        try await wallet.recover()
        #expect(await !wallet.needsRecovery())

        walletService.getWalletError = nil
        walletService.removeSignerError = nil
        try await wallet.recover()

        #expect(try await signers(of: wallet) == [])
    }

    @Test(arguments: [("success", []), ("failed", [OLD_DEVICE])])
    func removesTheOldSignerOnlyOnceTheNewOneIsActive(finalStatus: String, remaining: [String]) async throws {
        let wallet = try phone.loadWallet(listing: [OLD_DEVICE], saved: OLD_DEVICE)
        walletService.getSignerResultQueue = [registration(status: "awaiting-approval")]
        walletService.getSignerResult = registration(status: finalStatus)

        try await wallet.recover()

        #expect(try await signers(of: wallet) == remaining)
    }

    private func registration(status: String) -> AddDelegatedSignerResponse {
        AddDelegatedSignerResponse(
            chains: nil,
            transaction: RegistrationTransaction(id: "registration", status: status)
        )
    }

    @Suite("when the wallet is full", .tags(.unit))
    struct SignerLimitTests {
        private let phone = Phone()
        private var walletService: MockSmartWalletService { phone.walletService }

        init() {
            walletService.addSignerErrors = [SIGNER_LIMIT]
        }

        private func activity(_ dates: [String: TimeInterval], recordCount: Int = 1) -> ApprovalActivityPage {
            ApprovalActivityPage(
                recordCount: recordCount,
                latestApprovals: Dictionary(uniqueKeysWithValues: dates.map {
                    (SignerLocator(orUnknown: $0.key), Date(timeIntervalSince1970: $0.value))
                })
            )
        }

        private func registered(_ dates: [String: TimeInterval], on chain: String? = nil) -> [String: [String: Any]] {
            dates.mapValues { date in
                let entry = ["createdAt": date * 1_000]
                return chain.map { ["chains": [$0: entry]] } ?? ["transaction": entry]
            }
        }

        @Test func removesTheOldSignerOfThisDeviceBeforeALessActiveOne() async throws {
            let wallet = try phone.loadWallet(listing: [IDLE_DEVICE, OLD_DEVICE], saved: OLD_DEVICE)
            walletService.approvalActivityPages[.transactions] = activity([OLD_DEVICE: 9_000])

            try await wallet.recover()

            #expect(try await signers(of: wallet) == [IDLE_DEVICE])
            #expect(await !wallet.needsRecovery())
        }

        @Test(arguments: [
            (registrations: [:], approvals: [IDLE_DEVICE: 1_000, ACTIVE_DEVICE: 2_000]),
            (registrations: [:], approvals: [ACTIVE_DEVICE: 2_000]),
            (registrations: [IDLE_DEVICE: 1_000, ACTIVE_DEVICE: 9_000], approvals: [IDLE_DEVICE: 5_000])
        ] as [(registrations: [String: TimeInterval], approvals: [String: TimeInterval])])
        func removesTheLeastRecentlyActiveDeviceSigner(
            registrations: [String: TimeInterval],
            approvals: [String: TimeInterval]
        ) async throws {
            let wallet = try phone.loadWallet(
                listing: [PASSKEY, ACTIVE_DEVICE, IDLE_DEVICE], fields: registered(registrations)
            )
            walletService.approvalActivityPages[.transactions] = activity(approvals)

            try await wallet.recover()

            #expect(try await signers(of: wallet) == [PASSKEY, ACTIVE_DEVICE])
            #expect(await !wallet.needsRecovery())
        }

        @Test func countsSignaturesAndKeepsTheSignersOfOtherChainsOnEVM() async throws {
            let otherChainFields = registered([OLD_DEVICE: 1_000], on: "optimism-sepolia")
            let wallet = try phone.loadWallet(
                fixture: "WalletEVMEmail",
                listing: [OLD_DEVICE, ACTIVE_DEVICE, IDLE_DEVICE],
                fields: registered([ACTIVE_DEVICE: 2_000, IDLE_DEVICE: 3_000], on: "base-sepolia")
                    .merging(otherChainFields) { $1 },
                saved: OLD_DEVICE
            )
            walletService.approvalActivityPages[.signatures] = activity([ACTIVE_DEVICE: 4_000])

            try await wallet.recover()

            #expect(try await signers(of: wallet) == [OLD_DEVICE, ACTIVE_DEVICE])
        }

        enum Obstacle: CaseIterable {
            case unreadableHistory, longHistory, unreadableRegistration, quorumApproval, failedRemoval
        }

        @Test(arguments: Obstacle.allCases)
        func reportsTheLimitWhenItCannotMakeRoom(obstacle: Obstacle) async throws {
            let wallet = try phone.loadWallet(
                fixture: obstacle == .quorumApproval ? "WalletSolanaQuorum" : "WalletSolanaEmail",
                listing: [IDLE_DEVICE, ACTIVE_DEVICE],
                fields: obstacle == .unreadableRegistration
                    ? [IDLE_DEVICE: ["transaction": ["createdAt": "yesterday"]]]
                    : [:]
            )
            switch obstacle {
            case .unreadableHistory:
                walletService.approvalActivityError = .walletGeneric("Failed to decode")
            case .longHistory:
                walletService.approvalActivityPages[.transactions] = activity([ACTIVE_DEVICE: 1_000], recordCount: 50)
            case .failedRemoval:
                walletService.removeSignerError = .transactionGeneric("offline")
            case .unreadableRegistration, .quorumApproval:
                break
            }

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(try await signers(of: wallet) == [IDLE_DEVICE, ACTIVE_DEVICE])
            #expect(await wallet.needsRecovery())
        }

        @Test func removesOnlyOneSignerWhenTheWalletStaysFull() async throws {
            let wallet = try phone.loadWallet(listing: [IDLE_DEVICE, ACTIVE_DEVICE])
            walletService.addSignerError = SIGNER_LIMIT

            await #expect { try await wallet.recover() } throws: { isSignerLimit($0) }

            #expect(try await signers(of: wallet).count == 1)
        }

        @Test func reportsTheLimitWithoutMakingRoomForAnAddedDeviceSigner() async throws {
            let wallet = try phone.loadWallet(listing: [OLD_DEVICE, IDLE_DEVICE], saved: OLD_DEVICE)

            await #expect { try await wallet.addSigner(.device) } throws: { isSignerLimit($0) }

            #expect(try await signers(of: wallet) == [OLD_DEVICE, IDLE_DEVICE])
        }
    }
}
