//
//  WalletsConfigurationTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 23/12/26.
//

import CrossmintCommonTypes
import DeviceSigner
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallets configuration", .tags(.unit))
struct WalletsConfigurationTests {
    private let walletService = MockSmartWalletService()
    private let store = InMemoryKeychainItemStore()

    private func makeWallets(_ configuration: WalletsConfiguration) -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(
            service: walletService,
            configuration: configuration,
            makeDeviceSignerKeyStorage: { [store] in KeychainKeyStorage.inMemory(store, biometricPolicy: $0) }
        )
    }

    @Test(arguments: [
        (WalletsConfiguration(), BiometricPolicy.none),
        (WalletsConfiguration(deviceSignerBiometricPolicy: .always), .always),
        (
            WalletsConfiguration(deviceSignerBiometricPolicy: .session(biometricExpirationTime: 60)),
            .session(biometricExpirationTime: 60)
        )
    ])
    func createsDeviceKeysUnderThePolicyOfTheConfiguration(
        configuration: WalletsConfiguration,
        policy: BiometricPolicy
    ) async throws {
        let fixtureUrl = try #require(Bundle.module.url(forResource: "WalletSolanaEmail", withExtension: "json"))
        walletService.createWalletFixture = try Data(contentsOf: fixtureUrl)

        let wallet = try await makeWallets(configuration).createWallet(
            chain: Chain("solana"),
            recoveryMethods: [MockSigner()],
            options: WalletOptions(deviceSigner: true)
        )

        let key = try #require(store.record(tag: InMemoryKeychainItemStore.walletTag(address: wallet.address)))
        #expect(key.policy == policy)
    }
}
