//
//  Wallet+DeviceSignerReplacement.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import Foundation
import Logger

private let historyRecordsPerPage = 50
private let historyMaxPages = 4
private let activationMaxChecks = 30

extension Wallet {
    func saveDeviceSignerIfNoneSaved() async {
        guard await deviceSignerKeyStorage?.savedSignerLocator(address: address) == nil,
              let current = await localDeviceSigner() else { return }
        await saveDeviceSigner(current)
    }

    func replaceSavedDeviceSigner(quorumCanApprove: Bool) async -> Transaction? {
        await saveDeviceSignerIfNoneSaved()
        guard let saved = await deviceSignerKeyStorage?.savedSignerLocator(address: address),
              let current = await localDeviceSigner(),
              saved != current.value else { return nil }
        do {
            var removal: Transaction?
            if let old = try await listedDeviceSigners().first(where: { $0.locator.value == saved }) {
                guard isOnThisChain(old) else { return nil }
                let approver = try await authorizingRecovery()
                guard quorumCanApprove || !approver.isQuorum else { return nil }
                guard try await becomesActive(current) else {
                    throw WalletError.walletGeneric("The new device signer is not active.")
                }
                removal = try await removeDeviceSigner(old.locator, approver: approver)
            }
            await saveDeviceSigner(current)
            return removal?.status == .success ? nil : removal
        } catch {
            logRemovalFailure(error)
            return nil
        }
    }

    func makeRoomForDeviceSigner(approver: RecoveryApprover) async -> Bool {
        Logger.smartWallet.info(LogEvents.walletRecoverSignerLimitReached)
        guard !approver.isQuorum else { return false }
        do {
            guard let expendable = try await expendableDeviceSigner() else { return false }
            _ = try await removeDeviceSigner(expendable, approver: approver)
            return true
        } catch {
            logRemovalFailure(error)
            return false
        }
    }

    private func saveDeviceSigner(_ locator: SignerLocator) async {
        do {
            try await deviceSignerKeyStorage?.saveSignerLocator(locator.value, address: address)
        } catch {
            Logger.smartWallet.warning(LogEvents.walletRecoverSaveSignerLocatorError, attributes: ["error": "\(error)"])
        }
    }

    private func logRemovalFailure(_ error: any Error) {
        Logger.smartWallet.warning(LogEvents.walletRecoverStaleSignerRemovalFailed, attributes: ["error": "\(error)"])
    }

    private func listedDeviceSigners() async throws(WalletError) -> [WalletSignerConfigApiModel] {
        let model = try await smartWalletService.getWallet(GetMeWalletRequest(chainType: chain.chainType))
        return (model.config.signers ?? []).filter(\.locator.isDevice)
    }

    private func isOnThisChain(_ signer: WalletSignerConfigApiModel) -> Bool {
        guard let registration = signer.registration else { return true }
        return registration.registrationStatus(chainType: chain.chainType, chainName: chain.name) != nil
    }

    private func becomesActive(_ locator: SignerLocator) async throws -> Bool {
        for _ in 1...activationMaxChecks {
            let registration = try await smartWalletService.getSigner(locator.value, chainType: chain.chainType)
            switch registration?.registrationStatus(chainType: chain.chainType, chainName: chain.name) {
            case .active:
                return true
            case .failed, .unknown, nil:
                return false
            case .pending, .awaitingApproval:
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        return false
    }

    private func removeDeviceSigner(_ locator: SignerLocator, approver: RecoveryApprover) async throws -> Transaction {
        let removal = try await removeSigner(
            locator: locator,
            signer: approver.locator,
            approvingMembers: approver.approvingMembers
        )
        switch removal.status {
        case .success:
            Logger.smartWallet.info(LogEvents.walletRecoverStaleSignerRemoved, attributes: [
                "locator": locator.logValue
            ])
        case .pending where approver.isQuorum, .awaitingApproval where approver.isQuorum:
            break
        case .pending, .awaitingApproval, .failed, .cancelled:
            throw WalletError.walletGeneric("The removal of the device signer is \(removal.status.rawValue).")
        }
        return removal
    }

    private func expendableDeviceSigner() async throws(WalletError) -> SignerLocator? {
        let candidates = try await listedDeviceSigners().filter(isOnThisChain)
        let saved = await deviceSignerKeyStorage?.savedSignerLocator(address: address)
        if let old = candidates.first(where: { $0.locator.value == saved }) { return old.locator }
        guard candidates.allSatisfy({ $0.registration != nil }) else {
            throw .walletGeneric("Could not read when each device signer was registered.")
        }
        var lastActive = try await latestApprovals(in: .transactions)
        if chain.chainType == .evm {
            lastActive.merge(try await latestApprovals(in: .signatures), uniquingKeysWith: max)
        }
        for candidate in candidates {
            let registration = candidate.registration
            let registeredAt = registration?.transaction?.createdAt ?? registration?.chains?[chain.name]?.createdAt
            lastActive[candidate.locator] = [lastActive[candidate.locator], registeredAt].compactMap { $0 }.max()
        }
        return candidates.map(\.locator).min {
            lastActive[$0] ?? .distantPast < lastActive[$1] ?? .distantPast
        }
    }

    private func latestApprovals(in history: ApprovalHistory) async throws(WalletError) -> [SignerLocator: Date] {
        var latest: [SignerLocator: Date] = [:]
        for page in 1...historyMaxPages {
            let records = try await smartWalletService.approvals(
                in: history, chainType: chain.chainType, page: page, perPage: historyRecordsPerPage
            )
            for approvals in records.compactMap({ $0 }) {
                for approval in approvals.submitted + approvals.quorums.flatMap(\.submitted) {
                    let signer = SignerLocator(orUnknown: approval.signer)
                    latest[signer] = max(latest[signer] ?? .distantPast, approval.submittedAt)
                }
            }
            if records.count < historyRecordsPerPage { return latest }
        }
        throw .walletGeneric("The wallet has too many \(history.rawValue) to find the least recently active device.")
    }
}
