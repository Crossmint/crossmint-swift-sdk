import CrossmintCommonTypes
import CryptoKit
import DeviceSigner
import Logger

public final class DefaultCrossmintWallets: CrossmintWallets, Sendable {
    private let smartWalletService: SmartWalletService
    private let deviceSignerKeyStorage: DeviceSignerKeyStorage

    public init(
        service: SmartWalletService,
        deviceSignerKeyStorage: DeviceSignerKeyStorage
    ) {
        self.smartWalletService = service
        self.deviceSignerKeyStorage = deviceSignerKeyStorage

        Logger.smartWallet.info(LogEvents.sdkInitialized)
    }

    public func getWallet(
        chain: Chain,
        options: WalletOptions? = nil
    ) async throws(WalletError) -> Wallet? {
        try await getWallet(chain: chain, recovery: nil, options: options)
    }

    @available(*, deprecated, message: "Use getWallet(chain:options:). The recovery signer comes from the API.")
    public func getWallet(
        chain: Chain,
        recovery: any Signer,
        options: WalletOptions? = nil
    ) async throws(WalletError) -> Wallet? {
        try await getWallet(chain: chain, recovery: .single(recovery), options: options)
    }

    @available(*, deprecated, message: "Use createWallet(chain:recoveryMethods:options:).")
    public func createWallet(
        chain: Chain,
        recovery: any Signer,
        options: WalletOptions? = nil
    ) async throws(WalletError) -> Wallet {
        try await createWallet(chain: chain, recovery: .single(recovery), signers: [], options: options)
    }

    public func createWallet(
        chain: Chain,
        recoveryMethods: [any Signer],
        options: WalletOptions? = nil
    ) async throws(WalletError) -> Wallet {
        try await createWallet(chain: chain, recovery: .list(recoveryMethods), signers: [], options: options)
    }

    public func createWallet(
        chain: Chain,
        recoveryMethods: [any Signer],
        signers: [SignerConfig],
        options: WalletOptions? = nil
    ) async throws(WalletError) -> Wallet {
        try await createWallet(chain: chain, recovery: .list(recoveryMethods), signers: signers, options: options)
    }

    private func getWallet(
        chain: Chain,
        recovery: RecoveryInput?,
        options: WalletOptions?
    ) async throws(WalletError) -> Wallet? {
        try assertValid(chain)
        let recovery = try recovery?.resolved(for: chain)

        Logger.smartWallet.debug(LogEvents.walletGetStart, attributes: [
            "chain": chain.name,
            "signerType": recovery?.active.signerType.rawValue ?? "api"
        ])

        let deviceSignerStorage = self.deviceSignerStorage(for: options)
        let walletApiModel: WalletApiModel
        do {
            walletApiModel = try await smartWalletService.getWallet(GetMeWalletRequest(chainType: chain.chainType))
        } catch WalletError.walletNotFound {
            return nil
        }

        Logger.smartWallet.debug(LogEvents.walletGetSuccess, attributes: [
            "chain": chain.name,
            "address": walletApiModel.address
        ])

        if let storage = deviceSignerStorage {
            await assignPendingDeviceSignerKey(storage: storage, walletApiModel: walletApiModel, chain: chain)
        }

        let delegatedLocators = walletApiModel.config.signers?.map(\.locator) ?? []
        let recoveryConfig = walletApiModel.config.toDomain(on: chain)
        let signableRecovery = recoveryConfig.recoveryMethods.first { !($0 is QuorumSignerData) }
        let defaults = await SignerFactory.defaults(
            recovery: signableRecovery ?? recoveryConfig.recovery,
            delegated: deviceSignerStorage == nil ? delegatedLocators : [],
            chainType: walletApiModel.chainType,
            passkeyHost: options?.passkeyHost
        )
        let defaultSigner = recovery?.active ?? defaults.recovery
        let wallet = try buildWallet(
            from: walletApiModel,
            chain: chain,
            signer: defaultSigner,
            options: options,
            deviceSignerStorage: deviceSignerStorage
        )
        wallet.selectedSigner = defaults.delegated

        for signer in [defaultSigner, defaults.delegated].compactMap({ $0 }) {
            await loadNonCustodialSigner(signer)
        }

        return wallet
    }

    private func createWallet(
        chain: Chain,
        recovery: RecoveryInput,
        signers: [SignerConfig],
        options: WalletOptions?
    ) async throws(WalletError) -> Wallet {
        try assertValid(chain)
        let recovery = try recovery.resolved(for: chain)
        let deviceSignerListed = signers.contains { if case .device = $0 { true } else { false } }
        let deviceSignerStorage = options?.deviceSigner == true || deviceSignerListed ? deviceSignerKeyStorage : nil
        let creation = try await createWalletApiModel(
            recovery: recovery,
            signers: signers,
            chainType: chain.chainType,
            walletType: .smart,
            options: options,
            deviceSignerStorage: deviceSignerStorage
        )

        let defaultSigner = await recovery.defaultSigner(for: creation.model.config.toDomain(on: chain).recovery)
        let wallet = try buildWallet(
            from: creation.model,
            chain: chain,
            signer: defaultSigner,
            options: options,
            deviceSignerStorage: deviceSignerStorage,
            deviceSignerUnsupported: creation.deviceSignerRejected
        )

        await loadNonCustodialSigner(defaultSigner)

        return wallet
    }

    private func loadNonCustodialSigner(_ signer: any Signer) async {
        do {
            try await (signer as? any NonCustodialSigner)?.load()
        } catch {
            Logger.smartWallet.warning(
                """
There was an error initializing the non-custodial signer. \(error.errorDescription)
Review if the .crossmintNonCustodialSigner() modifier is used as expected.
"""
            )
        }
    }

    private func assertValid(_ chain: Chain) throws(WalletError) {
        guard isValid(chain) else {
            Logger.smartWallet.error(LogEvents.walletFactoryInvalidChain, attributes: [
                "error": "The chain \(chain.name) is not supported for the current environment"
            ])
            throw WalletError.invalidChain(chain: chain)
        }
    }

    private func isValid(_ chain: AnyChain) -> Bool {
        chain.isValid(isProductionEnvironment: smartWalletService.isProductionEnvironment)
    }

    private func initializeSigner(
        _ effectiveSigner: any Signer
    ) async throws(WalletError) {
        do {
            try await effectiveSigner.initialize(smartWalletService)
        } catch {
            if case let .passkey(passkeyError) = error {
                switch passkeyError {
                case .notSupported:
                    throw .walletCreationFailed("Passkeys not supported")
                case .cancelled:
                    throw .walletCreationCancelled
                case .invalidUser:
                    throw .walletCreationFailed("Invalid user")
                case .timedOut:
                    throw .walletCreationFailed("Timeout")
                case .userVerificationMissing:
                    throw .walletCreationFailed("Passkey created without user verification")
                case .unknown, .requestFailed, .invalidChallenge, .badConfiguration:
                    throw .walletCreationFailed("Error initializing admin signer.")
                }
            }
            throw .walletCreationFailed("Error initializing admin signer.")
        }
    }

    private func createWalletApiModel(
        recovery: RecoveryInput,
        signers: [SignerConfig],
        chainType: ChainType,
        walletType: WalletType,
        options: WalletOptions?,
        deviceSignerStorage: (any DeviceSignerKeyStorage)? = nil
    ) async throws(WalletError) -> (model: WalletApiModel, deviceSignerRejected: Bool) {
        Logger.smartWallet.debug(LogEvents.walletCreateStart, attributes: [
            "chainType": chainType.rawValue,
            "signerType": recovery.active.signerType.rawValue,
            "recoverySignerCount": "\(recovery.signers.count)"
        ])

        for signer in recovery.signers {
            try await initializeSigner(signer)
        }
        let requestedSigners = try await delegatedSignerEntries(for: signers)

        options?.experimentalCallbacks?.onWalletCreationStart()

        let pendingDeviceSigner = await prepareDeviceSignerEntry(storage: deviceSignerStorage, chainType: chainType)
        do {
            let creation = try await createWalletRetryingOnRejectedDeviceSigner(
                chainType: chainType,
                walletType: walletType,
                recovery: recovery,
                requestedSigners: requestedSigners,
                pendingDeviceSigner: pendingDeviceSigner
            )

            if let deviceSigner = creation.deviceSigner {
                await mapPendingKey(
                    deviceSigner.key.publicKeyBase64,
                    to: creation.model.address,
                    storage: deviceSigner.storage
                )
            }

            let createSigners = creation.model.config.signers?.map(\.locator.logValue) ?? []
            let delegatedSignerLocators = createSigners.isEmpty ? "none" : createSigners.joined(separator: ", ")
            Logger.smartWallet.debug(LogEvents.walletCreateSuccess, attributes: [
                "chainType": chainType.rawValue,
                "address": creation.model.address,
                "delegatedSigners": delegatedSignerLocators
            ])

            return (creation.model, deviceSignerRejected: pendingDeviceSigner != nil && creation.deviceSigner == nil)
        } catch {
            await pendingDeviceSigner?.discard()
            Logger.smartWallet.error(LogEvents.walletCreateError, attributes: [
                "chainType": chainType.rawValue,
                "error": "\(error)"
            ])
            throw error
        }
    }

    private func delegatedSignerEntries(
        for signers: [SignerConfig]
    ) async throws(WalletError) -> [DelegatedSignerEntry] {
        var entries: [DelegatedSignerEntry] = []
        for config in signers {
            switch config {
            case .device:
                continue
            case .quorum:
                entries.append(DelegatedSignerEntry(signer: try .quorum(from: config)))
            case .passkey(let name, let host, _):
                let passkeySigner = PasskeySigner(name: name, host: host)
                try await initializeSigner(passkeySigner)
                entries.append(DelegatedSignerEntry(signer: .passkey(await passkeySigner.adminSigner)))
            case .email, .phone, .externalWallet, .apiKey:
                guard let locator = config.locator else { continue }
                entries.append(DelegatedSignerEntry(signer: .locator(locator)))
            }
        }
        return entries
    }

    private func createWalletRetryingOnRejectedDeviceSigner(
        chainType: ChainType,
        walletType: WalletType,
        recovery: RecoveryInput,
        requestedSigners: [DelegatedSignerEntry],
        pendingDeviceSigner: PendingDeviceSigner?
    ) async throws(WalletError) -> (model: WalletApiModel, deviceSigner: PendingDeviceSigner?) {
        do {
            let model = try await requestWalletCreation(
                chainType: chainType,
                walletType: walletType,
                recovery: recovery,
                delegatedSigners: requestedSigners + [pendingDeviceSigner?.entry].compactMap { $0 }
            )
            return (model, pendingDeviceSigner)
        } catch WalletError.deviceSignerNotSupported where pendingDeviceSigner != nil {
            await pendingDeviceSigner?.discard()
            Logger.smartWallet.info(LogEvents.walletCreateDeviceSignerUnsupportedRetry, attributes: [
                "chainType": chainType.rawValue
            ])
            let model = try await requestWalletCreation(
                chainType: chainType,
                walletType: walletType,
                recovery: recovery,
                delegatedSigners: requestedSigners
            )
            return (model, nil)
        } catch {
            guard case .deviceSignerKeyTypeNotSupported = error,
                  let pendingDeviceSigner, pendingDeviceSigner.key.algorithm != .p256 else { throw error }
            await pendingDeviceSigner.discard()
            Logger.smartWallet.info(LogEvents.walletCreateDeviceSignerKeyTypeFallback, attributes: [
                "chainType": chainType.rawValue,
                "reason": error.code
            ])
            guard let p256Signer = await p256DeviceSigner(storage: pendingDeviceSigner.storage) else { throw error }
            do {
                let model = try await requestWalletCreation(
                    chainType: chainType,
                    walletType: walletType,
                    recovery: recovery,
                    delegatedSigners: requestedSigners + [p256Signer.entry]
                )
                return (model, p256Signer)
            } catch {
                await p256Signer.discard()
                throw error
            }
        }
    }

    private func mapPendingKey(
        _ publicKeyBase64: String,
        to address: String,
        storage: any DeviceSignerKeyStorage
    ) async {
        do {
            try await storage.mapAddressToKey(address: address, publicKeyBase64: publicKeyBase64)
        } catch {
            try? await storage.deletePendingKey(publicKeyBase64: publicKeyBase64)
            Logger.smartWallet.warning(LogEvents.walletAddDelegatedSignerError, attributes: [
                "error": "\(error)"
            ])
        }
    }

    private func requestWalletCreation(
        chainType: ChainType,
        walletType: WalletType,
        recovery: RecoveryInput,
        delegatedSigners: [DelegatedSignerEntry]
    ) async throws(WalletError) -> WalletApiModel {
        let config = await recovery.inputConfig(delegatedSigners: delegatedSigners.isEmpty ? nil : delegatedSigners)
        return try await smartWalletService.createWallet(
            CreateWalletParams(chainType: chainType, type: walletType, config: config)
        )
    }

    private func assignPendingDeviceSignerKey(
        storage: any DeviceSignerKeyStorage,
        walletApiModel: WalletApiModel,
        chain: Chain
    ) async {
        let existingPublicKeyBase64 = await storage.getKey(address: walletApiModel.address)
        guard !isDeviceSignerRegistered(existingPublicKeyBase64, in: walletApiModel) else { return }
        let signerLocators = (walletApiModel.config.signers ?? []).map(\.locator)
        guard let heldKey = storage.heldKey(listedIn: signerLocators),
              await isApproved(heldKey.locator, on: chain) else { return }

        do {
            try await storage.mapAddressToKey(
                address: walletApiModel.address,
                publicKeyBase64: heldKey.publicKeyBase64
            )
            Logger.smartWallet.info(LogEvents.walletAddDelegatedSignerSuccess, attributes: [
                "address": walletApiModel.address
            ])
        } catch {
            Logger.smartWallet.warning(LogEvents.walletAddDelegatedSignerError, attributes: [
                "error": "\(error)"
            ])
        }
    }

    private func isApproved(_ locator: SignerLocator, on chain: Chain) async -> Bool {
        guard let registration = try? await smartWalletService.getSigner(locator.value, chainType: chain.chainType)
        else { return false }
        return registration.registrationStatus(chainType: chain.chainType, chainName: chain.name) == .active
    }

    private func deviceSignerStorage(for options: WalletOptions?) -> (any DeviceSignerKeyStorage)? {
        guard options?.deviceSigner == true else { return nil }
        return deviceSignerKeyStorage
    }

    private func isDeviceSignerRegistered(_ publicKeyBase64: String?, in wallet: WalletApiModel) -> Bool {
        guard let keyBase64 = publicKeyBase64, let publicKey = DevicePublicKey(publicKeyBase64: keyBase64) else {
            return false
        }
        return wallet.config.signers?.contains(where: { $0.locator == publicKey.locator }) ?? false
    }

}

extension DefaultCrossmintWallets {
    private func buildWallet(
        from walletApiModel: WalletApiModel,
        chain: Chain,
        signer: (any Signer)?,
        options: WalletOptions?,
        deviceSignerStorage: (any DeviceSignerKeyStorage)?,
        deviceSignerUnsupported: Bool = false
    ) throws(WalletError) -> Wallet {
        let wallet: Wallet
        switch walletApiModel.chainType {
        case .evm:
            guard let evmChain: EVMChain = EVMChain(chain.name) else {
                throw WalletError.walletInvalidType("The wallet received is not compatible with EVM")
            }
            wallet = try EVMWallet(
                smartWalletService: smartWalletService,
                signer: signer,
                baseModel: walletApiModel,
                evmChain: evmChain,
                onTransactionStart: options?.experimentalCallbacks?.onTransactionStart,
                deviceSignerKeyStorage: deviceSignerStorage,
                deviceSignerUnsupported: deviceSignerUnsupported
            )
        case .solana:
            guard let solanaChain: SolanaChain = SolanaChain(chain.name) else {
                throw WalletError.walletInvalidType("The wallet received is not compatible with Solana")
            }
            wallet = try SolanaWallet(
                smartWalletService: smartWalletService,
                signer: signer,
                baseModel: walletApiModel,
                solanaChain: solanaChain,
                onTransactionStart: options?.experimentalCallbacks?.onTransactionStart,
                deviceSignerKeyStorage: deviceSignerStorage,
                deviceSignerUnsupported: deviceSignerUnsupported
            )
        case .stellar:
            guard let stellarChain: StellarChain = StellarChain(chain.name) else {
                throw WalletError.walletInvalidType("The wallet received is not compatible with Stellar")
            }
            wallet = try StellarWallet(
                smartWalletService: smartWalletService,
                signer: signer,
                baseModel: walletApiModel,
                stellarChain: stellarChain,
                onTransactionStart: options?.experimentalCallbacks?.onTransactionStart,
                deviceSignerKeyStorage: deviceSignerStorage,
                deviceSignerUnsupported: deviceSignerUnsupported
            )
        case .unknown:
            throw .walletGeneric("Unknown wallet chain: \(chain.name)")
        }
        wallet.configuredDeviceSignerKeyStorage = deviceSignerKeyStorage
        return wallet
    }
}

extension DefaultCrossmintWallets {
    private struct PendingDeviceSigner {
        let entry: DelegatedSignerEntry
        let key: DeviceKey
        let storage: any DeviceSignerKeyStorage

        func discard() async {
            try? await storage.deletePendingKey(publicKeyBase64: key.publicKeyBase64)
        }
    }

    private func prepareDeviceSignerEntry(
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
            // The device signer is best-effort at creation; the wallet is created without one.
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

    private func p256DeviceSigner(storage: any DeviceSignerKeyStorage) async -> PendingDeviceSigner? {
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
