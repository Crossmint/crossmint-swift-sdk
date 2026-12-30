import CrossmintCommonTypes
import CrossmintService
import Http
import Logger

struct DefaultTransactionService: TransactionService {
    let crossmintService: CrossmintService
    let jsonCoder: JSONCoder

    func createTransaction(
        _ request: CreateTransactionRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        let bodyData = try jsonCoder.encodeRequest(request.request, errorType: TransactionError.self)
        let endpoint = Endpoint.createTransaction(
            chainType: request.chainType,
            body: bodyData
        )
        return try await executeTransactionRequest(endpoint: endpoint, mapping: request.chainType.mappingType)
    }

    func signTransaction(
        _ request: SignRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        let bodyData = try jsonCoder.encodeRequest(request.apiRequest, errorType: TransactionError.self)
        let endpoint = Endpoint.approveTransaction(
            chainType: request.chainType,
            transactionId: request.transactionId,
            body: bodyData
        )
        return try await executeTransactionRequest(endpoint: endpoint, mapping: request.chainType.mappingType)
    }

    func fetchTransaction(
        _ request: FetchTransactionRequest
    ) async throws(TransactionError) -> any TransactionApiModel {
        let endpoint = Endpoint.fetchTransaction(
            chainType: request.chainType,
            transactionId: request.transactionId
        )
        return try await executeTransactionRequest(endpoint: endpoint, mapping: request.chainType.mappingType)
    }

    func cancelTransaction(
        _ transactionId: String,
        chainType: ChainType
    ) async throws(TransactionError) -> any TransactionApiModel {
        let bodyData = try jsonCoder.encodeRequest(CancelTransactionBody(), errorType: TransactionError.self)
        let endpoint = Endpoint.cancelTransaction(chainType: chainType, transactionId: transactionId, body: bodyData)
        return try await executeTransactionRequest(
            endpoint: endpoint,
            mapping: chainType.mappingType
        ) { networkError in
            guard case .invalidStatusCode(409, _) = networkError else { return nil }
            return .transactionNotAwaitingApproval(
                networkError.serviceErrorMessage ?? "The transaction no longer awaits approval"
            )
        }
    }

    func listTransactions(
        _ request: ListTransactionsRequest
    ) async throws(TransactionError) -> [Transaction] {
        Logger.smartWallet.info(LogEvents.apiListTransactionsStart, attributes: [
            "chain": request.chainType.rawValue
        ])
        let endpoint = Endpoint.listTransactions(
            chainType: request.chainType,
            page: request.page,
            perPage: request.perPage
        )
        do {
            let transactions = try await executeTransactionListRequest(
                endpoint: endpoint,
                mapping: request.chainType.mappingType
            )
            Logger.smartWallet.info(LogEvents.apiListTransactionsSuccess, attributes: [
                "count": "\(transactions.count)"
            ])
            return transactions
        } catch {
            Logger.smartWallet.warning(LogEvents.apiListTransactionsError, attributes: ["error": "\(error)"])
            throw error
        }
    }

    private func executeTransactionRequest<T: WalletTypeTransactionMapping>(
        endpoint: Endpoint,
        mapping: T.Type,
        uncodedError: (NetworkError) -> TransactionError? = { _ in nil }
    ) async throws(TransactionError) -> any TransactionApiModel {
        let data = try await crossmintService.executeRequestForRawData(
            endpoint,
            errorType: TransactionError.self
        ) { networkError in
            TransactionError.fromAPI(code: networkError.serviceErrorCode, message: networkError.serviceErrorMessage)
                ?? uncodedError(networkError)
        }
        do {
            return try jsonCoder.decode(T.APIModel.self, from: data)
        } catch {
            throw TransactionError.transactionGeneric("Failed to decode transaction response: \(error)")
        }
    }

    private func executeTransactionListRequest<T: WalletTypeTransactionMapping>(
        endpoint: Endpoint,
        mapping: T.Type
    ) async throws(TransactionError) -> [Transaction] {
        let response: TransactionListApiModel<T.APIModel> = try await crossmintService.executeRequest(
            endpoint,
            errorType: TransactionError.self
        )
        if !response.decodingErrors.isEmpty {
            Logger.smartWallet.warning(LogEvents.apiListTransactionsRowDecodeError, attributes: [
                "dropped": "\(response.decodingErrors.count)",
                "errors": response.decodingErrors.map { "\($0)" }.joined(separator: "; ")
            ])
        }
        return response.transactions.map { $0.toDomain() }
    }
}
