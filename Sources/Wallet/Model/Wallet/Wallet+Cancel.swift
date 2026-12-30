//
//  Wallet+Cancel.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import Logger

extension Wallet {
    /// Cancels a transaction that awaits approval.
    ///
    /// A cancelled transaction does not run, and signers can no longer approve it.
    /// You do not need a signer to cancel a transaction.
    ///
    /// You can safely call this method again with the same ID. If the transaction is already cancelled,
    /// the method returns it.
    ///
    /// - Parameter id: The ID of the transaction to cancel.
    /// - Returns: The ``Transaction`` with the status ``TransactionStatus/cancelled``.
    /// - Throws: ``TransactionError/transactionNotAwaitingApproval(_:)`` if it is too late to cancel the transaction.
    ///   Another ``TransactionError`` if the request fails.
    ///
    /// ## Example
    /// ```swift
    /// do throws(TransactionError) {
    ///     try await wallet.cancel(transactionId: "42bbb192-...")
    ///     print("Cancelled")
    /// } catch {
    ///     if case .transactionNotAwaitingApproval = error {
    ///         print("Too late to cancel")
    ///     } else {
    ///         print("Could not cancel:", error.message)
    ///     }
    /// }
    /// ```
    @discardableResult
    public func cancel(transactionId id: String) async throws(TransactionError) -> Transaction {
        Logger.smartWallet.info(LogEvents.walletCancelStart, attributes: ["transactionId": id])
        do {
            let transaction = try await smartWalletService.cancelTransaction(id, chainType: chain.chainType).toDomain()
            if transaction.status == .cancelled, pendingDeviceKey?.transactionId == id {
                await discardPendingDeviceKey()
            }
            Logger.smartWallet.info(LogEvents.walletCancelSuccess, attributes: ["transactionId": id])
            return transaction
        } catch {
            Logger.smartWallet.error(LogEvents.walletCancelError, attributes: [
                "transactionId": id,
                "error": "\(error)"
            ])
            throw error
        }
    }
}
