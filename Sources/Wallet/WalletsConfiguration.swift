//
//  WalletsConfiguration.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 23/12/26.
//

import DeviceSigner

/// The settings of a wallets client.
///
/// Use the settings to make the user confirm with Face ID or Touch ID before a device signer key signs.
/// To get a wallets client with these settings, call ``CrossmintSDK/crossmintWallets(configuration:)``.
public struct WalletsConfiguration: Sendable {
    /// When the user must use Face ID or Touch ID to sign with a device signer key.
    ///
    /// The policy applies to the device signer keys that the wallets client creates from now on.
    /// Each key keeps the policy that it got at creation. The default is ``BiometricPolicy/none``.
    ///
    /// Apps that use Face ID must set `NSFaceIDUsageDescription` in their `Info.plist`.
    public let deviceSignerBiometricPolicy: BiometricPolicy

    /// Creates the settings of a wallets client.
    ///
    /// - Parameter deviceSignerBiometricPolicy: When the user must use Face ID or Touch ID to sign
    ///   with a new device signer key. The default is ``BiometricPolicy/none``, with no Face ID or Touch ID.
    public init(deviceSignerBiometricPolicy: BiometricPolicy = .none) {
        self.deviceSignerBiometricPolicy = deviceSignerBiometricPolicy
    }
}

extension DefaultCrossmintWallets {
    package convenience init(
        service: SmartWalletService,
        configuration: WalletsConfiguration,
        makeDeviceSignerKeyStorage: (BiometricPolicy) -> any DeviceSignerKeyStorage
    ) {
        self.init(
            service: service,
            deviceSignerKeyStorage: makeDeviceSignerKeyStorage(configuration.deviceSignerBiometricPolicy)
        )
    }
}
