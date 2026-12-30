import CrossmintCommonTypes
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Wallet chain validation", .tags(.unit))
struct DefaultCrossmintWalletsChainValidationTests {
    private let walletService = MockSmartWalletService()

    private func makeWallets() -> DefaultCrossmintWallets {
        DefaultCrossmintWallets(
            service: walletService,
            deviceSignerKeyStorage: MockDeviceSignerKeyStorage()
        )
    }

    @Test(arguments: ["bitcoin", "", "base_sepolia", "scroll-sepolia", "polygon-mumbai"])
    func rejectsAnUnknownChainBeforeCallingTheApi(chain: String) async throws {
        let wallets = makeWallets()

        await #expect {
            _ = try await wallets.createWallet(
                chain: Chain(chain),
                recoveryMethods: [MockSigner(email: "alice@example.com")],
                options: nil
            )
        } throws: { error in
            guard case .invalidChain = error as? WalletError else { return false }
            return true
        }
        #expect(walletService.createWalletCallCount == 0)
    }
}
