import CrossmintCommonTypes
import CrossmintService
import DeviceSigner
import Http

public enum WalletError: CrossmintError {
    case serviceError(CrossmintServiceError)
    case walletInvalidType(String)
    case walletNotFound
    case walletCreationFailed(String)
    case walletCreationCancelled
    case walletGeneric(String)
    case walletInvalidCredentials
    case walletLocatorError(String)
    case signerLocatorError(String)
    case walletInvalidSignerProvided
    case transactionNotFound
    case invalidChain(chain: Chain)
    case invalidToken(token: CryptoCurrency)
    case signerNotRegistered(String)
    /// The wallet's underlying provider does not support device signers,
    /// surfaced from the backend's stable `DEVICE_SIGNER_NOT_SUPPORTED`
    /// error code. ``Wallet/recover()`` catches it and falls back to the
    /// recovery signer.
    case deviceSignerNotSupported(String)
    /// Crossmint does not accept the type of the device signer key for this wallet.
    case deviceSignerKeyTypeNotSupported(String)
    /// The SDK or Crossmint rejected the recovery method list. `message` explains the rejection.
    case recoveryConfigRejected(code: RecoveryConfigCode, message: String)
    /// The signer is a member of more than one quorum. Name the quorum with the `signer` parameter.
    case quorumSelectionAmbiguous(quorums: [SignerLocator])
    /// This device could not create a device signer key.
    ///
    /// The associated error tells why, for example ``DeviceSignerError/biometricNotEnrolled``.
    /// Until the cause is fixed, transactions and signatures use the other signers of the wallet.
    case deviceSignerKeyCreationFailed(DeviceSignerError)

    /// The reason the SDK or Crossmint rejected a recovery method list.
    public enum RecoveryConfigCode: String, Sendable {
        /// The list is empty, or the ``CrossmintWallets`` implementation accepts one recovery method only.
        /// ``Wallet/useRecoveryMethod(_:)`` also throws this for a signer that is not a recovery method
        /// of the wallet. The SDK raises this before it calls Crossmint.
        case invalidConfig = "INVALID_RECOVERY_CONFIG"
        /// The list has more recovery signers than the chain allows.
        case signerLimitExceeded = "SIGNER_LIMIT_EXCEEDED"
        /// A signer in the request already holds another role on the wallet, for example a recovery
        /// signer passed to ``Wallet/addSigner(_:)``. Use a different signer.
        case delegatedSignerConflict = "DELEGATED_SIGNER_CONFLICT"
        /// The wallet has several recovery signers, and the operation did not name one. Call
        /// ``Wallet/useRecoveryMethod(_:)`` first.
        case signerRequired = "SIGNER_REQUIRED"
        /// The chain accepts a single recovery signer only.
        case notSupportedOnChain = "RECOVERY_NOT_SUPPORTED_ON_CHAIN"
        /// The request named both a single recovery signer and a recovery list. The SDK does not
        /// send this combination, so contact Crossmint support if you receive this code.
        case adminSignerConflict = "RECOVERY_ADMIN_SIGNER_CONFLICT"
        /// Crossmint does not accept the signer as a recovery signer. The chain can refuse the signer
        /// type. An API key recovery signer must also be the only recovery signer of the wallet.
        case signerNotAllowed = "RECOVERY_SIGNER_NOT_ALLOWED"
        /// The wallet has no other recovery method, so you cannot remove this one.
        case lastSigner = "LAST_RECOVERY_SIGNER"
        /// The wallet does not accept a quorum for this operation. For example, you cannot add a quorum to a Solana
        /// wallet with ``Wallet/addSigner(_:signer:approvingMembers:prepareOnly:)``.
        case quorumUnsupported = "QUORUM_SIGNER_UNSUPPORTED"
        /// Your Crossmint project does not have quorums on this chain.
        case quorumThresholdUnsupported = "QUORUM_THRESHOLD_UNSUPPORTED"
        /// The threshold is higher than the chain allows. The threshold of a Solana quorum must be six or less.
        case quorumThresholdTooHighForChain = "QUORUM_THRESHOLD_TOO_HIGH_FOR_CHAIN"
        /// A Solana wallet holds each key one time. The key is already a signer or a quorum member of the wallet.
        case signerKeyInUse = "SIGNER_KEY_IN_USE"
        /// The number of approving members is not equal to the threshold of the quorum.
        case quorumApprovingMembersCountMismatch = "QUORUM_APPROVING_MEMBERS_COUNT_MISMATCH"
        /// An approving member is not in the quorum, or the list has the same member two times.
        case quorumApprovingMemberInvalid = "QUORUM_APPROVING_MEMBER_INVALID"
        /// The quorum has fewer than two members.
        case quorumTooFewMembers = "QUORUM_TOO_FEW_MEMBERS"
        /// The quorum has fewer than two members or more than ten members.
        case quorumSizeInvalid = "QUORUM_SIZE_INVALID"
        /// The threshold of the quorum is larger than the number of members.
        case quorumThresholdExceedsMembers = "QUORUM_THRESHOLD_EXCEEDS_MEMBERS"
        /// The quorum has the same member more than once.
        case quorumMemberDuplicated = "QUORUM_MEMBER_DUPLICATED"
        /// A member of the quorum has a signer type that cannot be a quorum member, for example an API key.
        case quorumMemberTypeNotAllowed = "QUORUM_MEMBER_TYPE_NOT_ALLOWED"
        /// The chain does not accept the signer type of a member as a quorum member.
        case quorumMemberTypeUnsupported = "QUORUM_MEMBER_TYPE_UNSUPPORTED"
    }

    public var code: String {
        switch self {
        case .serviceError: "SERVICE_ERROR"
        case .walletInvalidType: "WALLET_INVALID_TYPE"
        case .walletNotFound: "WALLET_NOT_FOUND"
        case .walletCreationFailed: "WALLET_CREATION_FAILED"
        case .walletCreationCancelled: "WALLET_CREATION_CANCELLED"
        case .walletGeneric: "WALLET_ERROR"
        case .walletInvalidCredentials: "WALLET_INVALID_CREDENTIALS"
        case .walletLocatorError: "WALLET_LOCATOR_ERROR"
        case .signerLocatorError: "SIGNER_LOCATOR_ERROR"
        case .walletInvalidSignerProvided: "WALLET_INVALID_SIGNER"
        case .transactionNotFound: "TRANSACTION_NOT_FOUND"
        case .invalidChain: "INVALID_CHAIN"
        case .invalidToken: "INVALID_TOKEN"
        case .signerNotRegistered: "SIGNER_NOT_REGISTERED"
        case .deviceSignerNotSupported: "DEVICE_SIGNER_NOT_SUPPORTED"
        case .deviceSignerKeyTypeNotSupported: "DEVICE_SIGNER_KEY_TYPE_NOT_SUPPORTED"
        case .recoveryConfigRejected(let code, _): code.rawValue
        case .quorumSelectionAmbiguous: "QUORUM_SELECTION_AMBIGUOUS"
        case .deviceSignerKeyCreationFailed(let error): error.code
        }
    }

    public var message: String {
        switch self {
        case .serviceError(let error):
            error.message
        case .walletInvalidType(let detail), .walletGeneric(let detail), .walletCreationFailed(let detail):
            detail
        case .walletNotFound:
            "Wallet not found"
        case .walletInvalidCredentials:
            "The credentials provided are invalid for this wallet."
        case .walletLocatorError(let locator):
            "Invalid wallet locator: \(locator)"
        case .signerLocatorError(let locator):
            "Invalid signer locator: \(locator)"
        case .transactionNotFound:
            "Transaction not found"
        case .walletInvalidSignerProvided:
            "The provided admin signer and the received one do not match"
        case .walletCreationCancelled:
            "Creation cancelled."
        case .invalidChain(let chain):
            "Invalid chain: \(chain.name)"
        case .invalidToken(let token):
            "Invalid token: \(token.name)"
        case .signerNotRegistered(let locator):
            "Signer \"\(locator)\" is not registered on this wallet. Call addSigner first."
        case .deviceSignerNotSupported(let message), .deviceSignerKeyTypeNotSupported(let message),
             .recoveryConfigRejected(_, let message):
            message
        case .quorumSelectionAmbiguous(let quorums):
            "The signer is a member of these quorums: \(quorums.map(\.value).joined(separator: ", "))"
        case .deviceSignerKeyCreationFailed(let error):
            error.message
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .walletNotFound:
            "Create a wallet using wallets.getOrCreate(chain:signer:)"
        case .walletInvalidCredentials:
            "Verify your signer configuration matches the wallet's registered signer."
        case .signerNotRegistered:
            "Call addSigner before attempting operations that require this signer."
        case .invalidChain:
            "Check the list of supported chains for this environment."
        case .walletLocatorError:
            "Ensure the wallet locator is in the correct format."
        case .signerLocatorError:
            "Use the correct signer locator format, for example \"email:user@example.com\"."
        case .deviceSignerNotSupported:
            "Use the recovery signer or another registered signer for this wallet."
        case .deviceSignerKeyTypeNotSupported:
            "Use a P-256 device signer key for this wallet."
        case .recoveryConfigRejected(let code, _):
            code.recoverySuggestion
        case .quorumSelectionAmbiguous:
            "Pass the quorum to act for as signer."
        case .deviceSignerKeyCreationFailed(let error):
            error.recoverySuggestion
        default:
            nil
        }
    }

    public var underlyingError: Swift.Error? {
        switch self {
        case .serviceError(let error): error
        case .deviceSignerKeyCreationFailed(let error): error
        default: nil
        }
    }
}

extension WalletError {
    static let passkeyRecoveryNotAllowedOnSolana = WalletError.recoveryConfigRejected(
        code: .signerNotAllowed,
        message: "A passkey cannot be a recovery method on Solana. Add it with addSigner(_:) instead."
    )
}

extension WalletError.RecoveryConfigCode {
    var recoverySuggestion: String? {
        switch self {
        case .invalidConfig:
            "Check the recovery methods that you pass."
        case .signerLimitExceeded:
            "Pass fewer recovery signers."
        case .delegatedSignerConflict:
            "Use a signer that does not already hold another role on this wallet."
        case .signerRequired:
            "Call useRecoveryMethod to select which recovery method authorizes this operation."
        case .notSupportedOnChain:
            "Pass a single recovery method on this chain."
        case .signerNotAllowed:
            "Use a signer type that the chain accepts. An API key signer must be the only recovery signer."
        case .lastSigner:
            "Add another recovery method before you remove this one."
        case .quorumUnsupported:
            "Use recovery methods that each authorize on their own."
        case .quorumThresholdUnsupported:
            "Ask Crossmint to turn on quorums for this chain in your project."
        case .quorumThresholdTooHighForChain:
            "Use a threshold of six or less on Solana."
        case .signerKeyInUse:
            "Use a key that is not already a signer or a quorum member of this wallet."
        case .quorumApprovingMembersCountMismatch:
            "Name as many approving members as the threshold of the quorum."
        case .quorumApprovingMemberInvalid:
            "Name each approving member once, and only members of the quorum."
        case .quorumTooFewMembers, .quorumSizeInvalid:
            "Give the quorum between 2 and 10 members."
        case .quorumThresholdExceedsMembers:
            "Use a threshold that is not larger than the number of members."
        case .quorumMemberDuplicated:
            "Give each member of the quorum only once."
        case .quorumMemberTypeNotAllowed, .quorumMemberTypeUnsupported:
            "Use email, phone, external wallet, passkey or server signers as quorum members."
        case .adminSignerConflict:
            nil
        }
    }
}

extension WalletError: CrossmintMappableError {
    public static func fromServiceError(_ error: CrossmintServiceError) -> WalletError {
        .serviceError(error)
    }

    public static func fromNetworkError(_ error: NetworkError) -> WalletError {
        let message = error.serviceErrorMessage ?? error.localizedDescription
        return switch error {
        case .notFound:
            .walletNotFound
        case .forbidden:
            .serviceError(.invalidApiKey(message))
        default:
            .walletGeneric(message)
        }
    }
}
