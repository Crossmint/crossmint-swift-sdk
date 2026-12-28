//
//  WalletLoadingTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 15/12/26.
//

import CrossmintCommonTypes
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallet Loading", .tags(.unit))
struct WalletLoadingTests {
    private let walletService = MockSmartWalletService()

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(
            service: walletService,
            deviceSignerKeyStorage: MockDeviceSignerKeyStorage()
        )
    }

    private func loadWallet(fixture: String, chain: String, options: WalletOptions? = nil) async throws -> Wallet {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "json"))
        walletService.getWalletFixture = try Data(contentsOf: url)
        return try #require(try await makeWallets().getWallet(chain: Chain(chain), options: options))
    }

    @Test func buildsAnEmailSignerFromTheApiRecoveryMethod() async throws {
        let wallet = try await loadWallet(fixture: "WalletSolanaEmail", chain: "solana")

        let signer = try #require(wallet.signer as? SolanaEmailSigner)
        #expect(signer.email == "solana.user@example.com")
    }

    @Test func buildsAPhoneSignerWithoutAChannelFromTheApiRecoveryMethod() async throws {
        let wallet = try await loadWallet(fixture: "WalletEVMPhone", chain: "base-sepolia")

        let signer = try #require(wallet.signer as? PhoneSigner)
        #expect(signer.phone == "+14155552671")
        #expect(signer.channel == nil)
    }

    @Test func buildsAnApiKeySignerFromTheApiRecoveryMethod() async throws {
        let wallet = try await loadWallet(fixture: "WalletEVMApiKey", chain: "base-sepolia")

        let signer = try #require(wallet.signer as? ApiKeySigner)
        #expect(signer.adminSigner.address == "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb")
    }

    @Test func buildsTheSignerFromTheFirstRecoveryMethodThatIsNotAQuorum() async throws {
        let wallet = try await loadWallet(fixture: "WalletStellarQuorumThenEmail", chain: "stellar")

        let signer = try #require(wallet.signer as? StellarEmailSigner)
        #expect(signer.email == "carol@example.com")
    }

    @Test func leavesTheSignerUnsetForAPasskeyRecoveryMethod() async throws {
        let wallet = try await loadWallet(fixture: "WalletPasskey", chain: "base-sepolia")

        #expect(wallet.signer == nil)
    }

    @Test(arguments: [
        ("WalletPasskey", "base-sepolia", "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb", "base-sepolia:usdc", nil),
        (
            "WalletStellarPasskey",
            "stellar",
            "GDQP2KPQGKIHYJGXNUIYOMHARUARCA7DJT5FO2FFOOKY3B2WSQHG4W37",
            "stellar:usdc",
            "passkey:v-Qxh--c2nOkUyBYJHRaXCwSOJw"
        )
    ])
    func sendsWithAPasskeyRecoveryMethodWhenThePasskeyHostIsSet(
        fixture: String,
        chain: String,
        recipient: String,
        token: String,
        expectedSigner: String?
    ) async throws {
        let wallet = try await loadWallet(
            fixture: fixture,
            chain: chain,
            options: WalletOptions(passkeyHost: "example.com")
        )
        #expect(wallet.signer is PasskeySigner)

        _ = try? await wallet.send(recipient, token, 1)

        let request = try #require(walletService.transferTokenLastRequest)
        #expect(request.signer == expectedSigner)
    }

    @Test func rejectsSendingBeforeCreatingTheTransactionWhenNoSignerIsAvailable() async throws {
        let wallet = try await loadWallet(fixture: "WalletPasskey", chain: "base-sepolia")

        await #expect {
            _ = try await wallet.send("0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb", "base-sepolia:usdc", 1)
        } throws: { error in
            guard case .transactionCreationFailedNoSigner = error as? TransactionError else { return false }
            return true
        }
        #expect(walletService.transferTokenCallCount == 0)
    }

    @Test(arguments: [
        (locators: ["email:delegated@example.com"], expectedSigner: "email:delegated@example.com"),
        (locators: ["passkey:credential-id"], expectedSigner: "passkey:credential-id"),
        (locators: ["email:first@example.com", "email:second@example.com"], expectedSigner: nil),
        (locators: ["device:BPublicKey"], expectedSigner: nil),
        (locators: ["external-wallet:0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb"], expectedSigner: nil)
    ])
    func sendsWithTheOnlyDelegatedSignerTheSdkCanBuild(locators: [String], expectedSigner: String?) async throws {
        walletService.getWalletSignerLocators = locators
        let wallet = try await loadWallet(
            fixture: "WalletEVMPhone",
            chain: "base-sepolia",
            options: WalletOptions(passkeyHost: "example.com")
        )

        _ = try? await wallet.send("0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb", "base-sepolia:usdc", 1)

        let request = try #require(walletService.transferTokenLastRequest)
        #expect(request.signer == expectedSigner)
    }

    @Test func sendsWithTheDeviceSignerOverTheOnlyDelegatedSignerWhenTheDeviceSignerIsOn() async throws {
        walletService.getWalletSignerLocators = ["email:delegated@example.com"]
        let wallet = try await loadWallet(
            fixture: "WalletEVMPhone",
            chain: "base-sepolia",
            options: WalletOptions(deviceSigner: true)
        )

        _ = try? await wallet.send("0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb", "base-sepolia:usdc", 1)

        let request = try #require(walletService.transferTokenLastRequest)
        #expect(request.signer?.hasPrefix("device:") == true)
    }

    @Test func sendsWithTheRecoverySignerWhenTheOnlyDelegatedPasskeyHasNoHost() async throws {
        walletService.getWalletSignerLocators = ["passkey:credential-id"]
        let wallet = try await loadWallet(fixture: "WalletEVMPhone", chain: "base-sepolia")

        _ = try? await wallet.send("0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb", "base-sepolia:usdc", 1)

        let request = try #require(walletService.transferTokenLastRequest)
        #expect(request.signer == nil)
    }

    @Test func leavesTheSignerUnsetForAnExternalWalletRecoveryMethod() async throws {
        let wallet = try await loadWallet(fixture: "WalletEVMKeypair", chain: "base-sepolia")

        #expect(wallet.signer == nil)
    }

    @Test func returnsNilWhenTheWalletDoesNotExist() async throws {
        walletService.getWalletError = .walletNotFound

        let wallet = try await makeWallets().getWallet(chain: Chain("solana"), options: nil)

        #expect(wallet == nil)
    }

    @Test func rejectsRegisteringASignerBeforeUseSignerWhenTheSdkCannotDriveTheRecoverySigner() async throws {
        let wallet = try await loadWallet(fixture: "WalletPasskey", chain: "base-sepolia")

        await #expect { try await wallet.addSigner(.email("alice@example.com")) } throws: { error in
            guard case .walletGeneric(let message) = error as? WalletError else { return false }
            return message.contains("useSigner")
        }
        #expect(walletService.addSignerCallCount == 0)
    }
}
