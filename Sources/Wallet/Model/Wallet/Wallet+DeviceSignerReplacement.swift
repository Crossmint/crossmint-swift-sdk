//
//  Wallet+DeviceSignerReplacement.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import DeviceSigner
import Foundation
import Logger

private let historyRecordsPerPage = 50
private let historyMaxPages = 4
private let activationMaxChecks = 30

private enum DeviceSignerRemoval {
    case removed
    case awaitingMembers(Transaction)
    case failed
}

extension Wallet {
    func replaceSavedDeviceSigner(quorumCanApprove: Bool) async -> Transaction? {
        guard let storage = deviceSignerKeyStorage,
              let saved = await savedDeviceSigner(),
              let current = await localDeviceSigner(),
              saved != current else { return nil }
        let approver: RecoveryApprover
        do {
            guard let listed = try await listedDeviceSigners().first(where: { $0.locator == saved }) else {
                await deviceSignerService.saveSignerLocator(current, in: storage)
                return nil
            }
            guard listed.registration?.covers(chain) ?? true else { return nil }
            approver = try await authorizingRecovery()
            guard quorumCanApprove || !approver.isQuorum else { return nil }
            guard try await becomesActive(current) else {
                logRemovalFailure(of: saved, reason: "The new device signer is not active.")
                return nil
            }
        } catch {
            logRemovalFailure(of: saved, reason: "\(error)")
            return nil
        }
        switch await removeDeviceSigner(saved, approver: approver) {
        case .removed:
            await deviceSignerService.saveSignerLocator(current, in: storage)
            return nil
        case .awaitingMembers(let removal):
            await deviceSignerService.saveSignerLocator(current, in: storage)
            return removal
        case .failed:
            return nil
        }
    }

    func makeRoomForDeviceSigner(approver: RecoveryApprover) async -> Bool {
        Logger.smartWallet.info(LogEvents.walletRecoverSignerLimitReached)
        guard !approver.isQuorum else { return false }
        let expendable: SignerLocator?
        do {
            expendable = try await expendableDeviceSigner()
        } catch {
            Logger.smartWallet.warning(LogEvents.walletRecoverStaleSignerRemovalFailed, attributes: [
                "error": "\(error)"
            ])
            return false
        }
        guard let expendable,
              case .removed = await removeDeviceSigner(expendable, approver: approver) else { return false }
        return true
    }

    private func savedDeviceSigner() async -> SignerLocator? {
        await deviceSignerKeyStorage?.savedSignerLocator(address: address).map { SignerLocator(orUnknown: $0) }
    }

    private func listedDeviceSigners() async throws(WalletError) -> [WalletSignerConfigApiModel] {
        let model = try await smartWalletService.getWallet(GetMeWalletRequest(chainType: chain.chainType))
        return (model.config.signers ?? []).filter(\.locator.isDevice)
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

    private func removeDeviceSigner(
        _ locator: SignerLocator,
        approver: RecoveryApprover
    ) async -> DeviceSignerRemoval {
        let removal: Transaction
        do {
            removal = try await removeSigner(
                locator: locator,
                signer: approver.locator,
                approvingMembers: approver.approvingMembers
            )
        } catch {
            logRemovalFailure(of: locator, reason: "\(error)")
            return .failed
        }
        switch removal.status {
        case .success:
            Logger.smartWallet.info(LogEvents.walletRecoverStaleSignerRemoved, attributes: [
                "locator": locator.logValue
            ])
            return .removed
        case .pending where approver.isQuorum, .awaitingApproval where approver.isQuorum:
            return .awaitingMembers(removal)
        case .pending, .awaitingApproval, .failed, .cancelled:
            logRemovalFailure(of: locator, reason: removal.status.rawValue)
            return .failed
        }
    }

    private func logRemovalFailure(of locator: SignerLocator, reason: String) {
        Logger.smartWallet.warning(LogEvents.walletRecoverStaleSignerRemovalFailed, attributes: [
            "locator": locator.logValue,
            "error": reason
        ])
    }

    private func expendableDeviceSigner() async throws(WalletError) -> SignerLocator? {
        let candidates = try await listedDeviceSigners().filter { $0.registration?.covers(chain) ?? true }
        if let saved = await savedDeviceSigner(), candidates.contains(where: { $0.locator == saved }) {
            return saved
        }
        guard !candidates.isEmpty else { return nil }
        guard candidates.allSatisfy({ $0.registration != nil }) else {
            throw .walletGeneric("Could not read when each device signer was registered.")
        }
        let latestApprovals = try await latestApprovals()
        let lastActive = { (signer: WalletSignerConfigApiModel) -> Date in
            max(signer.registration?.latest ?? .distantPast, latestApprovals[signer.locator] ?? .distantPast)
        }
        return candidates.min { lastActive($0) < lastActive($1) }?.locator
    }

    private func latestApprovals() async throws(WalletError) -> [SignerLocator: Date] {
        let transactions = try await latestApprovals(in: .transactions)
        guard chain.chainType == .evm else { return transactions }
        return transactions.merging(try await latestApprovals(in: .signatures), uniquingKeysWith: max)
    }

    private func latestApprovals(in history: ApprovalHistory) async throws(WalletError) -> [SignerLocator: Date] {
        var latest: [SignerLocator: Date] = [:]
        for page in 1...historyMaxPages {
            let activity = try await smartWalletService.approvalActivity(
                in: history,
                chainType: chain.chainType,
                page: page,
                perPage: historyRecordsPerPage
            )
            latest.merge(activity.latestApprovals, uniquingKeysWith: max)
            if activity.recordCount < historyRecordsPerPage { return latest }
        }
        throw .walletGeneric("The wallet has too many \(history.rawValue) to find the least recently active device.")
    }
}
