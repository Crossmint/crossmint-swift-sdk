//
//  DefaultCrossmintWallets+DeviceSigner.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 22/12/26.
//

import CrossmintCommonTypes
import DeviceSigner
import Logger

extension DefaultCrossmintWallets {
    struct PendingDeviceSigner {
        let entry: DelegatedSignerEntry
        let key: DeviceKey
        let storage: any DeviceSignerKeyStorage

        func discard() async {
            try? await storage.deletePendingKey(publicKeyBase64: key.publicKeyBase64)
        }
    }

    func prepareDeviceSignerEntry(
        storage: (any DeviceSignerKeyStorage)?,
        chainType: ChainType
    ) async -> PendingDeviceSigner? {
        guard let storage else {
            Logger.smartWallet.debug(LogEvents.walletCreateDeviceSignerSkipped)
            return nil
        }
        do {
            let key = try await generateNewWalletKey(in: storage, chainType: chainType)
            return try await pendingDeviceSigner(for: key, storage: storage)
        } catch {
            Logger.smartWallet.warning(LogEvents.walletAddDelegatedSignerError, attributes: [
                "error": "\(error)"
            ])
            return nil
        }
    }

    private func pendingDeviceSigner(
        for key: DeviceKey,
        storage: any DeviceSignerKeyStorage
    ) async throws(WalletError) -> PendingDeviceSigner {
        guard let publicKey = DevicePublicKey(publicKeyBase64: key.publicKeyBase64) else {
            throw WalletError.walletCreationFailed("Invalid device signer public key")
        }
        let entry = DelegatedSignerEntry(signer: .device(publicKey: publicKey, name: await storage.deviceName))
        Logger.smartWallet.info(LogEvents.walletCreateDeviceSignerPrepared, attributes: [
            "keyType": key.algorithm.rawValue,
            "publicKeyBase64Prefix": String(key.publicKeyBase64.prefix(16))
        ])
        return PendingDeviceSigner(entry: entry, key: key, storage: storage)
    }

    private func generateNewWalletKey(
        in storage: any DeviceSignerKeyStorage,
        chainType: ChainType
    ) async throws(DeviceSignerError) -> DeviceKey {
        guard chainType == .stellar else { return try await generateP256Key(in: storage) }
        do {
            return try await storage.generateKey(address: nil, allowing: [.mlDSA87])
        } catch {
            Logger.smartWallet.info(LogEvents.walletCreateDeviceSignerKeyTypeFallback, attributes: [
                "chainType": chainType.rawValue,
                "reason": error.code
            ])
            return try await generateP256Key(in: storage)
        }
    }

    private func generateP256Key(in storage: any DeviceSignerKeyStorage) async throws(DeviceSignerError) -> DeviceKey {
        DeviceKey(publicKeyBase64: try await storage.generateKey(address: nil), algorithm: .p256)
    }

    func p256DeviceSigner(storage: any DeviceSignerKeyStorage) async -> PendingDeviceSigner? {
        do {
            let key = try await generateP256Key(in: storage)
            return try await pendingDeviceSigner(for: key, storage: storage)
        } catch {
            Logger.smartWallet.warning(LogEvents.walletAddDelegatedSignerError, attributes: [
                "error": "\(error)"
            ])
            return nil
        }
    }
}
