@_exported import CrossmintAuth
import CrossmintService
import DeviceSigner
import Foundation
import Http
import Logger
import SecureStorage
import Wallet

final class CrossmintClientSDK: ClientSDK, Sendable {
    private let apiKey: ApiKey
    private let secureStorage: SecureStorage
    let crossmintService: CrossmintService
    let authManager: CrossmintAuthManager
    let authClient: any AuthClient

    private let makeDeviceSignerKeyStorage: @Sendable (BiometricPolicy) -> any DeviceSignerKeyStorage

    init(
        apiKey: ApiKey,
        authManager: CrossmintAuthManager? = nil,
        httpClient: HTTPClient = .live,
        makeDeviceSignerKeyStorage: @escaping @Sendable (BiometricPolicy) -> any DeviceSignerKeyStorage
    ) {
        self.apiKey = apiKey
        self.makeDeviceSignerKeyStorage = makeDeviceSignerKeyStorage

        guard let bundleId = Bundle.main.bundleIdentifier else {
            Logger.sdk.error("Failed to initialize CrossmintClientSDK due to Bundle.main.bundleIdentifier being nil")
            fatalError("Bundle identifier is required for Crossmint SDK to function properly")
        }

        secureStorage = KeychainSecureStorage(bundleId: bundleId)
        crossmintService = DefaultCrossmintService(apiKey: apiKey, appIdentifier: bundleId, httpClient: httpClient)

        let authService = DefaultAuthService(crossmintService: crossmintService)
        let resolvedAuthManager = authManager
            ?? CrossmintAuthManager(authService: authService, secureStorage: secureStorage)
        self.authManager = resolvedAuthManager
        self.authClient = DefaultAuthClient(authService: authService, authManager: resolvedAuthManager)
    }

    func crossmintWallets(configuration: WalletsConfiguration) -> CrossmintWallets {
        DefaultCrossmintWallets(
            service: DefaultSmartWalletService(
                crossmintService: crossmintService,
                authManager: authManager
            ),
            configuration: configuration,
            makeDeviceSignerKeyStorage: makeDeviceSignerKeyStorage
        )
    }
}
