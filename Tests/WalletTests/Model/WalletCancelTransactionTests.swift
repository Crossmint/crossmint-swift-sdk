//
//  WalletCancelTransactionTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import CrossmintService
import Foundation
import Testing
import TestsUtils

@testable import Wallet

private let TRANSACTION_ID = "5b1d3e0c-7a42-4c8e-9f16-2e7d8a9b0c31"
private let TOO_LATE = "Transaction '5b1d3e0c-7a42-4c8e-9f16-2e7d8a9b0c31' is no longer awaiting approval"

@Suite("Wallet cancel", .tags(.unit))
struct WalletCancelTransactionTests {
    private let router = HTTPFixtureRouter()

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: try #require(Bundle.module.url(forResource: name, withExtension: "json")))
    }

    private func makeService() throws -> DefaultSmartWalletService {
        DefaultSmartWalletService(
            crossmintService: DefaultCrossmintService(
                apiKey: try ApiKey(key: "ck_staging_test123"),
                appIdentifier: "com.crossmint.tests",
                httpClient: router.client
            ),
            authManager: MockAuthManager()
        )
    }

    private func makeWallet(
        _ name: String,
        storage: MockDeviceSignerKeyStorage? = nil
    ) throws -> Wallet {
        let model: WalletApiModel = try GetFromFile.getModelFrom(fileName: name, bundle: Bundle.module)
        let service = try makeService()
        switch model.chainType {
        case .solana:
            return try SolanaWallet(
                smartWalletService: service, signer: nil, baseModel: model, solanaChain: .solana,
                deviceSignerKeyStorage: storage
            )
        case .stellar:
            return try StellarWallet(
                smartWalletService: service, signer: nil, baseModel: model, stellarChain: .stellar,
                deviceSignerKeyStorage: storage
            )
        default:
            return try EVMWallet(
                smartWalletService: service, signer: nil, baseModel: model, evmChain: .baseSepolia
            )
        }
    }

    @Test(arguments: [
        ("WalletEVMEmail", "evm", "TransactionAwaitingApiKeyApproval"),
        ("WalletSolanaEmail", "solana", "SolanaQuorumTransactionCancelled"),
        ("WalletStellarRecoveryMethods", "stellar", "StellarTransactionAwaitingQuorum")
    ])
    func cancelsTheTransactionOnEachChain(wallet: String, chain: String, response: String) async throws {
        let body = try #require(String(bytes: try fixture(response), encoding: .utf8))
            .replacingOccurrences(of: "\"awaiting-approval\"", with: "\"cancelled\"")
        router.respond(
            to: "PATCH", path: "/2025-06-09/wallets/me:\(chain)/transactions/\(TRANSACTION_ID)", json: body
        )

        let transaction = try await makeWallet(wallet).cancel(transactionId: TRANSACTION_ID)

        #expect(transaction.status == .cancelled)
        let sent = try #require(router.lastRequest?.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: sent) == ["status": "cancelled"])
    }

    @Test(arguments: [
        ("WalletSolanaEmail", "SolanaQuorumTransactionCancelled", "0.5"),
        ("WalletStellarRecoveryMethods", "StellarTransactionAwaitingQuorum", "1")
    ])
    func cancelsATransferThatHasNoAmount(wallet: String, response: String, amount: String) async throws {
        let body = try #require(String(bytes: try fixture(response), encoding: .utf8))
            .replacingOccurrences(of: "\"amount\": \"\(amount)\",", with: "")
            .replacingOccurrences(of: "\"awaiting-approval\"", with: "\"cancelled\"")
        router.respond(to: "PATCH", json: body)

        let transaction = try await makeWallet(wallet).cancel(transactionId: TRANSACTION_ID)

        #expect(transaction.status == .cancelled)
    }

    @Test(arguments: [
        (409, #"{"error":true,"message":"\#(TOO_LATE)"}"#, "TRANSACTION_NOT_AWAITING_APPROVAL", TOO_LATE),
        (409, #"{"code":"TRANSACTION_EXPIRED","message":"Expired"}"#, "TRANSACTION_EXPIRED", "Expired"),
        (404, #"{"error":true,"message":"Not Found"}"#, "TRANSACTION_ERROR", "Not Found")
    ])
    func namesTheReasonThatTheCancelFailed(status: Int, body: String, code: String, message: String) async throws {
        router.respond(to: "PATCH", status: status, json: body)
        let wallet = try makeWallet("WalletSolanaEmail")

        let error = await #expect(throws: TransactionError.self) {
            try await wallet.cancel(transactionId: TRANSACTION_ID)
        }

        #expect(error?.code == code)
        #expect(error?.message == message)
    }

    @Test func leavesAConflictOnAnApprovalAsItIs() async throws {
        router.respond(status: 409, json: #"{"error":true,"message":"Signature already submitted"}"#)

        let error = await #expect(throws: TransactionError.self) {
            try await makeService().signTransaction(.init(
                transactionId: TRANSACTION_ID, apiRequest: SignRequestApi(approvals: []), chainType: .solana
            ))
        }

        #expect(error?.code == "TRANSACTION_ERROR")
    }

    @Test func sendsAnIdWithReservedCharactersAsOnePathSegment() async throws {
        router.respond(to: "PATCH", status: 404, json: #"{"error":true,"message":"not found"}"#)
        let wallet = try makeWallet("WalletSolanaEmail")

        _ = try? await wallet.cancel(transactionId: "../tx 1")

        #expect(router.lastRequest?.url?.absoluteString.contains("/transactions/..%2Ftx%201") == true)
    }

    private func pendingKey(
        ofTransaction id: String,
        on wallet: Wallet,
        in storage: MockDeviceSignerKeyStorage
    ) async throws -> String {
        let publicKey = try await storage.generateKey(address: nil)
        wallet.pendingDeviceKey = PendingDeviceKey(transactionId: id, publicKeyBase64: publicKey, storage: storage)
        return publicKey
    }

    @Test func deletesTheDeviceKeyThatTheCancelledTransactionRegisters() async throws {
        router.respond(to: "PATCH", body: try fixture("SolanaQuorumTransactionCancelled"))
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeWallet("WalletSolanaEmail", storage: storage)
        let publicKey = try await pendingKey(ofTransaction: TRANSACTION_ID, on: wallet, in: storage)

        try await wallet.cancel(transactionId: TRANSACTION_ID)

        #expect(!storage.hasKey(publicKeyBase64: publicKey))
    }

    @Test(arguments: [
        ("another-transaction", 200, "SolanaQuorumTransactionCancelled"),
        (TRANSACTION_ID, 200, "SolanaQuorumTransferAwaitingApproval"),
        (TRANSACTION_ID, 409, "SolanaQuorumTransferAwaitingApproval")
    ])
    func keepsTheDeviceKeyWhenItsTransactionIsNotCancelled(owner: String, status: Int, response: String) async throws {
        router.respond(to: "PATCH", status: status, body: try fixture(response))
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeWallet("WalletSolanaEmail", storage: storage)
        let publicKey = try await pendingKey(ofTransaction: owner, on: wallet, in: storage)

        _ = try? await wallet.cancel(transactionId: TRANSACTION_ID)

        #expect(storage.hasKey(publicKeyBase64: publicKey))
    }

    @Test func sendRegistersANewDeviceKeyAfterTheRegistrationIsCancelled() async throws {
        let walletService = MockSmartWalletService()
        let model = try MockSmartWalletService.walletModel(
            from: try fixture("WalletSolanaQuorum"), signerLocators: ["email:carol@example.com"]
        )
        walletService.getWalletResult = model
        walletService.addSignerResult = AddDelegatedSignerResponse(
            chains: nil, transaction: RegistrationTransaction(id: TRANSACTION_ID, status: "awaiting-approval")
        )
        walletService.cancelTransactionResult = try GetFromFile.getModelFrom(
            fileName: "SolanaQuorumTransactionCancelled", bundle: Bundle.module
        ) as SolanaTransactionApiModel
        walletService.transferTokenResult = try GetFromFile.getModelFrom(
            fileName: "SolanaQuorumTransferAwaitingApproval", bundle: Bundle.module
        ) as SolanaTransactionApiModel
        let wallet = try SolanaWallet(
            smartWalletService: walletService, signer: MockSigner(email: "alice@example.com"), baseModel: model,
            solanaChain: .solana, deviceSignerKeyStorage: MockDeviceSignerKeyStorage()
        )
        _ = try await wallet.send("recipient", "solana:usdc", 1, prepareOnly: true)
        _ = try await wallet.send("recipient", "solana:usdc", 1, prepareOnly: true)
        #expect(walletService.addSignerCallCount == 1)

        try await wallet.cancel(transactionId: TRANSACTION_ID)
        _ = try await wallet.send("recipient", "solana:usdc", 1, prepareOnly: true)

        #expect(walletService.addSignerCallCount == 2)
    }

    @Test func keepsAKeyThatRecoveryRegisteredWhileTheOldOneWasDeleted() async throws {
        router.respond(to: "PATCH", body: try fixture("SolanaQuorumTransactionCancelled"))
        let storage = MockDeviceSignerKeyStorage()
        let wallet = try makeWallet("WalletSolanaEmail", storage: storage)
        _ = try await pendingKey(ofTransaction: TRANSACTION_ID, on: wallet, in: storage)
        storage.onDeletePendingKey = {
            wallet.pendingDeviceKey = PendingDeviceKey(
                transactionId: "replacement", publicKeyBase64: "replacement", storage: storage
            )
        }

        try await wallet.cancel(transactionId: TRANSACTION_ID)

        #expect(wallet.pendingDeviceKey?.transactionId == "replacement")
    }
}
