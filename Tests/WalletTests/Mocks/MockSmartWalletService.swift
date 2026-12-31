import CrossmintCommonTypes
import CrossmintService
import Foundation
import TestsUtils
@testable import Wallet

struct CorruptedFixtureError: Error, CustomStringConvertible {
    let description: String
}

extension DelegatedSignerEntry.Signer {
    /// The locator string the backend derives for this entry.
    func locatorValue() throws -> String {
        switch self {
        case .locator(let locator): locator.value
        case .device(let publicKey, _): publicKey.locator.value
        case .passkey(let data): SignerLocator.passkey(credentialId: data.id).value
        case .quorum: "quorum:00000000-0000-4000-8000-000000000000"
        }
    }
}

final class MockSmartWalletService: SmartWalletService, @unchecked Sendable {
    init() {
        NetworkKillSwitch.install()
    }

    var isProductionEnvironment: Bool { false }

    // MARK: - getWallet

    var getWalletResult: WalletApiModel?
    var getWalletError: WalletError?
    var getWalletCallCount = 0
    var getWalletFixture: Data?
    var getWalletSignerLocators: [String]?
    /// Extra JSON fields of a listed signer, by locator.
    var getWalletSignerFields: [String: [String: Any]] = [:]

    func getWallet(_ request: GetMeWalletRequest) async throws(WalletError) -> WalletApiModel {
        getWalletCallCount += 1
        if let getWalletError {
            throw getWalletError
        }
        if let getWalletResult {
            return getWalletResult
        }
        guard let getWalletFixture else {
            throw WalletError.walletGeneric("not implemented")
        }
        do {
            return try Self.walletModel(
                from: getWalletFixture,
                signerLocators: getWalletSignerLocators,
                signerFields: getWalletSignerFields
            )
        } catch {
            throw WalletError.walletGeneric("Failed to decode getWallet fixture: \(error)")
        }
    }

    // MARK: - getSigner

    // signers() looks up signer states concurrently from a task group, so the
    // tracking and gating state below is lock-guarded.
    private let getSignerLock = NSLock()
    private var _getSignerResult: AddDelegatedSignerResponse? =
        AddDelegatedSignerResponse(chains: nil, transaction: nil)
    private var _getSignerResponses: [String: AddDelegatedSignerResponse] = [:]
    private var _getSignerError: WalletError?
    private var _getSignerResultQueue: [AddDelegatedSignerResponse] = []
    private var _getSignerErrorLocators: Set<String> = []
    private var _getSignerCallCount = 0
    private var _getSignerLocators: [String] = []
    private var _getSignerGatedLocator: String?
    private var _getSignerGateContinuation: CheckedContinuation<Void, Never>?
    private var _getSignerUngatedLookupCompleted = false

    /// Fallback response when no per-locator entry exists in ``getSignerResponses``.
    var getSignerResult: AddDelegatedSignerResponse? {
        get { withGetSignerLock { _getSignerResult } }
        set { withGetSignerLock { _getSignerResult = newValue } }
    }

    /// Per-locator responses, taking precedence over ``getSignerResult``.
    var getSignerResponses: [String: AddDelegatedSignerResponse] {
        get { withGetSignerLock { _getSignerResponses } }
        set { withGetSignerLock { _getSignerResponses = newValue } }
    }

    /// When set, getSigner throws for every locator.
    var getSignerError: WalletError? {
        get { withGetSignerLock { _getSignerError } }
        set { withGetSignerLock { _getSignerError = newValue } }
    }

    var lastGetSignerLocator: String? {
        withGetSignerLock { _getSignerLocators.last }
    }

    /// Locators for which getSigner throws instead of returning a response.
    var getSignerErrorLocators: Set<String> {
        get { withGetSignerLock { _getSignerErrorLocators } }
        set { withGetSignerLock { _getSignerErrorLocators = newValue } }
    }

    var getSignerCallCount: Int {
        withGetSignerLock { _getSignerCallCount }
    }

    var getSignerLocators: [String] {
        withGetSignerLock { _getSignerLocators }
    }

    /// When set, this locator's lookup suspends until another locator's lookup has
    /// completed, so completion order is deterministically inverted for ordering tests.
    var getSignerGatedLocator: String? {
        get { withGetSignerLock { _getSignerGatedLocator } }
        set { withGetSignerLock { _getSignerGatedLocator = newValue } }
    }

    func getSigner(
        _ signerLocator: String,
        chainType: ChainType
    ) async throws(WalletError) -> AddDelegatedSignerResponse? {
        let gated: Bool = withGetSignerLock {
            _getSignerCallCount += 1
            _getSignerLocators.append(signerLocator)
            return signerLocator == _getSignerGatedLocator
        }
        if gated {
            await withCheckedContinuation { continuation in
                let resumeNow: Bool = withGetSignerLock {
                    if _getSignerUngatedLookupCompleted { return true }
                    _getSignerGateContinuation = continuation
                    return false
                }
                if resumeNow { continuation.resume() }
            }
        }
        defer {
            if !gated {
                let continuation: CheckedContinuation<Void, Never>? = withGetSignerLock {
                    _getSignerUngatedLookupCompleted = true
                    let pending = _getSignerGateContinuation
                    _getSignerGateContinuation = nil
                    return pending
                }
                continuation?.resume()
            }
        }
        if let getSignerError {
            throw getSignerError
        }
        if getSignerErrorLocators.contains(signerLocator) {
            throw WalletError.walletGeneric("getSigner failed")
        }
        let queued: AddDelegatedSignerResponse? = withGetSignerLock {
            _getSignerResultQueue.isEmpty ? nil : _getSignerResultQueue.removeFirst()
        }
        return queued ?? getSignerResponses[signerLocator] ?? getSignerResult
    }

    private func withGetSignerLock<T>(_ body: () -> T) -> T {
        getSignerLock.lock()
        defer { getSignerLock.unlock() }
        return body()
    }

    // MARK: - addSigner

    var addSignerResult: AddDelegatedSignerResponse = AddDelegatedSignerResponse(chains: nil, transaction: nil)
    var addSignerError: WalletError?
    /// Errors of the first calls, in order. Later calls use ``addSignerError``.
    var addSignerErrors: [WalletError] = []
    var addSignerCallCount = 0
    var lastAddSignerEntry: DelegatedSignerEntry?
    var lastAddSignerDeployImmediately: Bool?
    var lastAddSignerApprover: SignerLocator?

    func addSigner(
        _ entry: DelegatedSignerEntry,
        chainType: ChainType,
        chainName: String,
        deployImmediately: Bool?
    ) async throws(WalletError) -> AddDelegatedSignerResponse {
        try await addSigner(
            entry,
            chainType: chainType,
            chainName: chainName,
            deployImmediately: deployImmediately,
            approval: nil
        )
    }

    var lastAddSignerApprovingMembers: [SignerLocator]?

    func addSigner(
        _ entry: DelegatedSignerEntry,
        chainType: ChainType,
        chainName: String,
        deployImmediately: Bool?,
        approval: SignerChangeApproval?
    ) async throws(WalletError) -> AddDelegatedSignerResponse {
        lastAddSignerApprovingMembers = approval?.approvingMembers
        addSignerCallCount += 1
        lastAddSignerEntry = entry
        lastAddSignerDeployImmediately = deployImmediately
        lastAddSignerApprover = approval?.approver
        if !addSignerErrors.isEmpty {
            throw addSignerErrors.removeFirst()
        }
        if let addSignerError {
            throw addSignerError
        }
        return addSignerResult
    }

    // MARK: - registerTypedSigner

    var registerTypedSignerResult = AddDelegatedSignerResponse(chains: nil, transaction: nil)
    var registerTypedSignerCallCount = 0
    var lastRegisterTypedSignerDeployImmediately: Bool?
    var lastRegisterTypedSignerApprover: SignerLocator?

    func registerTypedSigner(
        _ signer: any AdminSignerData,
        chainType: ChainType,
        chainName: String,
        deployImmediately: Bool?
    ) async throws(WalletError) -> AddDelegatedSignerResponse {
        try await registerTypedSigner(
            signer,
            chainType: chainType,
            chainName: chainName,
            deployImmediately: deployImmediately,
            approval: nil
        )
    }

    func registerTypedSigner(
        _ signer: any AdminSignerData,
        chainType: ChainType,
        chainName: String,
        deployImmediately: Bool?,
        approval: SignerChangeApproval?
    ) async throws(WalletError) -> AddDelegatedSignerResponse {
        registerTypedSignerCallCount += 1
        lastRegisterTypedSignerDeployImmediately = deployImmediately
        lastRegisterTypedSignerApprover = approval?.approver
        return registerTypedSignerResult
    }

    // MARK: - approveSignature

    var approveSignatureCallCount = 0
    var lastApproveSignatureRequest: SignRequest?

    func approveSignature(_ request: SignRequest) async throws(SignatureError) {
        approveSignatureCallCount += 1
        lastApproveSignatureRequest = request
    }

    // MARK: - createWallet

    var createWalletFixture: Data?
    var createWalletErrors: [WalletError] = []
    var createWalletCallCount = 0
    var allCreateWalletParams: [CreateWalletParams] = []
    var lastCreateWalletParams: CreateWalletParams? { allCreateWalletParams.last }

    func createWallet(_ request: CreateWalletParams) async throws(WalletError) -> WalletApiModel {
        createWalletCallCount += 1
        allCreateWalletParams.append(request)
        if !createWalletErrors.isEmpty {
            throw createWalletErrors.removeFirst()
        }
        guard let createWalletFixture else {
            throw WalletError.walletGeneric("not implemented")
        }
        do {
            return try Self.walletModel(
                from: createWalletFixture,
                signerLocators: request.config.delegatedSigners?.map { try $0.signer.locatorValue() }
            )
        } catch {
            throw WalletError.walletGeneric("Failed to decode createWallet fixture: \(error)")
        }
    }

    // MARK: - fetchTransaction / signTransaction

    var fetchTransactionResult: (any TransactionApiModel)?
    var fetchTransactionResults: [any TransactionApiModel] = []
    var lastFetchTransactionRequest: FetchTransactionRequest?
    var signTransactionCallCount = 0
    var lastSignTransactionRequest: SignRequest?

    func fetchTransaction(
        _ fetchTransactionRequest: FetchTransactionRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        lastFetchTransactionRequest = fetchTransactionRequest
        if !fetchTransactionResults.isEmpty {
            return fetchTransactionResults.removeFirst()
        }
        guard let fetchTransactionResult else {
            throw TransactionError.transactionGeneric("not implemented")
        }
        return fetchTransactionResult
    }

    func signTransaction(_ request: SignRequest) async throws(TransactionError) -> any TransactionApiModel {
        signTransactionCallCount += 1
        lastSignTransactionRequest = request
        guard let fetchTransactionResult else {
            throw TransactionError.transactionGeneric("not implemented")
        }
        return fetchTransactionResult
    }

    // MARK: - listTransactions

    var listTransactionsResult: [Transaction] = []
    var listTransactionsError: TransactionError?
    var listTransactionsCallCount = 0
    var lastListTransactionsRequest: ListTransactionsRequest?

    func listTransactions(
        _ request: ListTransactionsRequest
    ) async throws(TransactionError) -> [Transaction] {
        listTransactionsCallCount += 1
        lastListTransactionsRequest = request
        if let listTransactionsError {
            throw listTransactionsError
        }
        return listTransactionsResult
    }

    // MARK: - removeSigner

    var removeSignerResult: (any TransactionApiModel)?
    var removeSignerError: TransactionError?
    var removeSignerCallCount = 0
    var removeSignerLastLocator: String?
    var removeSignerLastApprover: SignerLocator?

    func removeSigner(
        _ signerLocator: String,
        chainType: ChainType,
        chainName: String
    ) async throws(TransactionError) -> any TransactionApiModel {
        try await removeSigner(signerLocator, chainType: chainType, chainName: chainName, approval: nil)
    }

    var removeSignerLastApprovingMembers: [SignerLocator]?

    func removeSigner(
        _ signerLocator: String,
        chainType: ChainType,
        chainName: String,
        approval: SignerChangeApproval?
    ) async throws(TransactionError) -> any TransactionApiModel {
        removeSignerLastApprovingMembers = approval?.approvingMembers
        removeSignerCallCount += 1
        removeSignerLastLocator = signerLocator
        removeSignerLastApprover = approval?.approver
        if let removeSignerError {
            throw removeSignerError
        }
        guard let removeSignerResult else {
            throw TransactionError.transactionGeneric("not implemented")
        }
        if removeSignerResult.toDomain().status == .success {
            getWalletSignerLocators?.removeAll { $0 == signerLocator }
        }
        return removeSignerResult
    }

    // MARK: - approvalActivity

    /// The page that every page request of a history gets. A full page makes the history endless.
    var approvalActivityPages: [ApprovalHistory: ApprovalActivityPage] = [:]
    var approvalActivityError: WalletError?

    func approvalActivity(
        in history: ApprovalHistory,
        chainType: ChainType,
        page: Int,
        perPage: Int
    ) async throws(WalletError) -> ApprovalActivityPage {
        if let approvalActivityError {
            throw approvalActivityError
        }
        return approvalActivityPages[history] ?? ApprovalActivityPage(recordCount: 0, latestApprovals: [:])
    }

    // MARK: - addRecoveryMethod / removeRecoveryMethod

    var addRecoveryMethodResult: (any TransactionApiModel)?
    var addRecoveryMethodError: WalletError?
    var addRecoveryMethodCallCount = 0
    var lastAddRecoveryMethod: (any AdminSignerData)?
    var lastAddRecoveryMethodApprover: SignerLocator?

    func addRecoveryMethod(
        _ recoveryMethod: any AdminSignerData,
        chainType: ChainType,
        chainName: String,
        approval: SignerChangeApproval
    ) async throws(WalletError) -> any TransactionApiModel {
        addRecoveryMethodCallCount += 1
        lastAddRecoveryMethod = recoveryMethod
        lastAddRecoveryMethodApprover = approval.approver
        if let addRecoveryMethodError {
            throw addRecoveryMethodError
        }
        guard let addRecoveryMethodResult else {
            throw WalletError.walletGeneric("not implemented")
        }
        return addRecoveryMethodResult
    }

    var removeRecoveryMethodResult: (any TransactionApiModel)?
    var removeRecoveryMethodError: WalletError?
    var removeRecoveryMethodCallCount = 0
    var lastRemoveRecoveryMethodLocator: SignerLocator?
    var lastRemoveRecoveryMethodApprover: SignerLocator?

    func removeRecoveryMethod(
        _ locator: SignerLocator,
        chainType: ChainType,
        chainName: String,
        approval: SignerChangeApproval
    ) async throws(WalletError) -> any TransactionApiModel {
        removeRecoveryMethodCallCount += 1
        lastRemoveRecoveryMethodLocator = locator
        lastRemoveRecoveryMethodApprover = approval.approver
        if let removeRecoveryMethodError {
            throw removeRecoveryMethodError
        }
        guard let removeRecoveryMethodResult else {
            throw WalletError.walletGeneric("not implemented")
        }
        return removeRecoveryMethodResult
    }

    // MARK: - Unused stubs

    func getBalance(_ params: GetBalanceQueryParams) async throws(WalletError) -> Balances {
        throw WalletError.walletGeneric("not implemented")
    }

    func getNFTs(_ params: GetNTFQueryParams) async throws(WalletError) -> [NFT] {
        throw WalletError.walletGeneric("not implemented")
    }

    var createTransactionResult: (any TransactionApiModel)?
    var createTransactionLastRequest: CreateTransactionRequest?

    func createTransaction(
        _ request: CreateTransactionRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        createTransactionLastRequest = request
        guard let createTransactionResult else {
            throw TransactionError.transactionGeneric("not implemented")
        }
        return createTransactionResult
    }

    func fund(_ request: FundWalletRequest) async throws(WalletError) {}

    var transferTokenCallCount = 0
    var transferTokenLastRequest: TransferTokenRequest?
    var transferTokenResult: (any TransactionApiModel)?

    func transferToken(
        _ request: TransferTokenRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        transferTokenCallCount += 1
        transferTokenLastRequest = request
        guard let transferTokenResult else {
            throw TransactionError.transactionGeneric("not implemented")
        }
        return transferTokenResult
    }

    var createSignatureResult: (any SignatureApiModel)?
    var fetchSignatureResults: [any SignatureApiModel] = []

    func createSignature(
        _ request: CreateSignatureRequest
    ) async throws(SignatureError) -> any SignatureApiModel {
        guard let createSignatureResult else { throw SignatureError.unknown }
        return createSignatureResult
    }

    func fetchSignature(
        _ signatureId: String,
        chainType: ChainType
    ) async throws(SignatureError) -> any SignatureApiModel {
        guard !fetchSignatureResults.isEmpty else { throw SignatureError.unknown }
        return fetchSignatureResults.removeFirst()
    }

    func listTransfers(_ params: ListTransfersQueryParams) async throws(WalletError) -> TransferListResult {
        throw WalletError.walletGeneric("not implemented")
    }
}

extension MockSmartWalletService {
    /// Writes the given signer locators into the fixture wallet's config,
    /// mirroring what the backend reports for a wallet with delegated signers.
    static func walletModel(
        from fixture: Data,
        signerLocators: [String]?,
        signerFields: [String: [String: Any]] = [:]
    ) throws -> WalletApiModel {
        var json = try JSONSerialization.jsonObject(with: fixture) as? [String: Any] ?? [:]
        if let signerLocators {
            var config = json["config"] as? [String: Any] ?? [:]
            config["delegatedSigners"] = signerLocators.map { locator in
                ["locator": locator, "signer": locator].merging(signerFields[locator] ?? [:]) { _, field in field }
            }
            json["config"] = config
        }
        let patched = try JSONSerialization.data(withJSONObject: json)
        return try DefaultJSONCoder().decode(WalletApiModel.self, from: patched)
    }
}

extension MockSmartWalletService {
    /// Responses of the first lookups, in order. Later lookups use the other results.
    var getSignerResultQueue: [AddDelegatedSignerResponse] {
        get { withGetSignerLock { _getSignerResultQueue } }
        set { withGetSignerLock { _getSignerResultQueue = newValue } }
    }
}
