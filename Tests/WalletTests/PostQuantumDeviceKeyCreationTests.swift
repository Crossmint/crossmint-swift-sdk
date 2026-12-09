//
//  PostQuantumDeviceKeyCreationTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 09/12/26.
//

import CrossmintCommonTypes
import CryptoKit
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallet Creation with a post-quantum device key", .tags(.unit))
struct PostQuantumDeviceKeyCreationTests {
    private let walletService = MockSmartWalletService()
    private let keyStorage = MockDeviceSignerKeyStorage()

    init() {
        keyStorage.supportsMLDSA87 = true
    }

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(service: walletService, deviceSignerKeyStorage: keyStorage)
    }

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private var mlDSALocator: String {
        "device:" + Data(SHA256.hash(data: MockDeviceSignerKeyStorage.ML_DSA_87_PUBLIC_KEY)).base64EncodedString()
    }

    @Test func asksForAnMLDSA87KeyBeforeP256ForANewStellarWallet() async throws {
        walletService.createWalletFixture = try loadFixture("WalletStellarRecoveryMethods")

        let wallet = try await makeWallets().createWallet(
            chain: Chain("stellar"),
            recoveryMethods: [MockSigner(email: "alice@example.com")],
            options: WalletOptions(deviceSigner: true)
        )

        #expect(keyStorage.lastAllowedAlgorithms == [.mlDSA87, .p256])
        let entries = try #require(walletService.lastCreateWalletParams?.config.delegatedSigners)
        let expectedKey = try #require(
            DevicePublicKey(publicKeyBase64: MockDeviceSignerKeyStorage.ML_DSA_87_PUBLIC_KEY.base64EncodedString())
        )
        #expect(entries.map(\.signer) == [.device(publicKey: expectedKey, name: "Test Device")])
        try await wallet.useSigner(.device)
        #expect(await wallet.selectedSigner?.locator?.value == mlDSALocator)
    }

    @Test(arguments: [
        ("solana", "WalletSolanaEmail"),
        ("base-sepolia", "WalletEVMEmail")
    ])
    func keepsP256ForANewEVMOrSolanaWallet(chain: String, fixture: String) async throws {
        walletService.createWalletFixture = try loadFixture(fixture)

        let wallet = try await makeWallets().createWallet(
            chain: Chain(chain),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        let publicKeyBase64 = try #require(await keyStorage.getKey(address: wallet.address))
        #expect(Data(base64Encoded: publicKeyBase64)?.count == 65)
    }

    @Test func assignsAPendingMLDSA87KeyListedByItsHashOnGetWallet() async throws {
        _ = try await keyStorage.generateKey(address: nil, allowing: [.mlDSA87])
        walletService.getWalletFixture = try loadFixture("WalletStellarRecoveryMethods")
        walletService.getWalletSignerLocators = [mlDSALocator]

        let wallet = try #require(
            try await makeWallets().getWallet(chain: Chain("stellar"), options: WalletOptions(deviceSigner: true))
        )

        #expect(
            await keyStorage.getKey(address: wallet.address)
                == MockDeviceSignerKeyStorage.ML_DSA_87_PUBLIC_KEY.base64EncodedString()
        )
        #expect(keyStorage.pendingKeys.isEmpty)
    }
}
