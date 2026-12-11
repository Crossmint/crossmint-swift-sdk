//
//  PostQuantumDeviceKeyCreationTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 09/12/26.
//

import CrossmintCommonTypes
import DeviceSigner
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallet Creation with a post-quantum device key", .tags(.unit))
struct PostQuantumDeviceKeyCreationTests {
    private let walletService = MockSmartWalletService()
    private let keyStorage = MockDeviceSignerKeyStorage()

    init() {
        keyStorage.supportedMLDSAAlgorithms = [.mlDSA65, .mlDSA87]
    }

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(service: walletService, deviceSignerKeyStorage: keyStorage)
    }

    private func loadFixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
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
            DevicePublicKey(publicKeyBase64: MockDeviceSignerKeyStorage.mlDSAPublicKey(.mlDSA87).base64EncodedString())
        )
        #expect(entries.map(\.signer) == [.device(publicKey: expectedKey, name: "Test Device")])
        try await wallet.useSigner(.device)
        #expect(await wallet.selectedSigner?.locator?.value == MockDeviceSignerKeyStorage.mlDSALocator(.mlDSA87))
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

    @Test(arguments: MockDeviceSignerKeyStorage.ML_DSA_ALGORITHMS)
    func assignsAPendingMLDSAKeyListedByItsHashOnGetWallet(algorithm: DeviceKeyAlgorithm) async throws {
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
