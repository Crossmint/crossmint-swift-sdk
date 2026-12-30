import CrossmintCommonTypes
import CrossmintService
import Http

public enum TransactionError: CrossmintError {
    case serviceError(CrossmintServiceError)
    case transactionNotFound
    case transactionCreationFailed
    case userCancelled
    case invalidApprovals(expected: Int, actual: Int)
    case transactionCreationFailedNoSigner
    case transactionSigningFailedNoSigner
    case transactionSigningFailedNoMessage
    case transactionSigningFailedInvalidKey
    case transactionSigningFailed(Error)
    case transactionGeneric(String)
    /// The transaction expired before it got all the approvals. Create a new transaction.
    case transactionExpired(String)
    /// The transaction was cancelled before it got all its approvals. Send the transaction again.
    case transactionCancelled(String)
    /// The transaction no longer awaits approval, so you cannot cancel it. It can still complete.
    /// Get the transaction and read its status before you send it again.
    case transactionNotAwaitingApproval(String)
    /// The signer is a member of a quorum. A member can approve a transaction.
    /// A member cannot create a transaction.
    case signerIsQuorumMember(String)
    /// The active signer is a member of more than one quorum. Name the quorum with the `signer` parameter.
    case quorumSelectionAmbiguous(quorums: [SignerLocator])

    public var code: String {
        switch self {
        case .serviceError: "SERVICE_ERROR"
        case .transactionNotFound: "TRANSACTION_NOT_FOUND"
        case .transactionCreationFailed: "TRANSACTION_CREATION_FAILED"
        case .userCancelled: "USER_CANCELLED"
        case .invalidApprovals: "INVALID_APPROVALS"
        case .transactionCreationFailedNoSigner: "TRANSACTION_CREATION_FAILED_NO_SIGNER"
        case .transactionSigningFailedNoSigner: "TRANSACTION_SIGNING_FAILED_NO_SIGNER"
        case .transactionSigningFailedNoMessage: "TRANSACTION_SIGNING_FAILED_NO_MESSAGE"
        case .transactionSigningFailedInvalidKey: "TRANSACTION_SIGNING_FAILED_INVALID_KEY"
        case .transactionSigningFailed: "TRANSACTION_SIGNING_FAILED"
        case .transactionGeneric: "TRANSACTION_ERROR"
        case .transactionExpired: "TRANSACTION_EXPIRED"
        case .transactionCancelled: "TRANSACTION_CANCELLED"
        case .transactionNotAwaitingApproval: "TRANSACTION_NOT_AWAITING_APPROVAL"
        case .signerIsQuorumMember: "SIGNER_IS_QUORUM_MEMBER"
        case .quorumSelectionAmbiguous: "QUORUM_SELECTION_AMBIGUOUS"
        }
    }

    public var message: String {
        switch self {
        case .serviceError(let error):
            error.message
        case .invalidApprovals(let expected, let actual):
            "Invalid approvals. Expected: \(expected), Actual: \(actual)"
        case .transactionNotFound:
            "Transaction not found"
        case .transactionCreationFailed:
            "Transaction creation failed"
        case .transactionCreationFailedNoSigner:
            "Transaction creation failed: no signer"
        case .transactionGeneric(let detail),
             .transactionExpired(let detail),
             .transactionCancelled(let detail),
             .transactionNotAwaitingApproval(let detail),
             .signerIsQuorumMember(let detail):
            detail
        case .transactionSigningFailed:
            "Transaction signing failed"
        case .transactionSigningFailedNoSigner:
            "Transaction signing failed: no signer"
        case .transactionSigningFailedNoMessage:
            "Transaction signing failed: no message"
        case .transactionSigningFailedInvalidKey:
            "Transaction signing failed: invalid key"
        case .userCancelled:
            "The user cancelled the signing"
        case .quorumSelectionAmbiguous(let quorums):
            "The signer is a member of these quorums: \(quorums.map(\.value).joined(separator: ", "))"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .transactionCreationFailedNoSigner:
            "Call useSigner(_:) before you send a transaction. "
                + "For a passkey, you can also set passkeyHost in WalletOptions when you get the wallet."
        case .transactionSigningFailedNoSigner:
            "Ensure a signer is configured before initiating a transaction."
        case .transactionSigningFailedInvalidKey:
            "Verify that the signing key is valid and has not been revoked."
        case .transactionExpired, .transactionCancelled:
            "Send the transaction again."
        case .transactionNotAwaitingApproval:
            "Call getTransaction(id:) to read the current status before you send the transaction again."
        case .signerIsQuorumMember:
            "Name the quorum as the signer."
        case .quorumSelectionAmbiguous:
            "Pass the quorum to act for as signer."
        default:
            nil
        }
    }

    public var underlyingError: Swift.Error? {
        switch self {
        case .serviceError(let error): error
        case .transactionSigningFailed(let error): error
        default: nil
        }
    }
}

extension TransactionError: CrossmintMappableError {
    public static func fromServiceError(_ error: CrossmintServiceError) -> TransactionError {
        .serviceError(error)
    }

    public static func fromNetworkError(_ error: NetworkError) -> TransactionError {
        let message = error.serviceErrorMessage ?? error.localizedDescription
        return switch error {
        case .forbidden:
            .serviceError(.invalidApiKey(message))
        case .timeout:
            .serviceError(.timeout)
        default:
            .transactionGeneric(message)
        }
    }
}

extension TransactionError {
    static func fromAPI(code: String?, message: String?) -> TransactionError? {
        let mapped: [TransactionError] = [
            .transactionExpired(message ?? "The transaction expired"),
            .transactionCancelled(message ?? "The transaction was cancelled"),
            .signerIsQuorumMember(message ?? "The signer is a quorum member")
        ]
        return mapped.first { $0.code == code }
    }
}
