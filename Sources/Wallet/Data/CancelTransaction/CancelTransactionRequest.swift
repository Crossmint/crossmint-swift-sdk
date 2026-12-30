//
//  CancelTransactionRequest.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintCommonTypes
import Foundation
import Http

struct CancelTransactionBody: Encodable {
    let status = TransactionStatusApiModel.cancelled.rawValue
}

extension Endpoint {
    static func cancelTransaction(chainType: ChainType, transactionId: String, body: Data) -> Endpoint {
        let unreserved = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))
        let encodedId = transactionId.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        return Endpoint(
            path: "/2025-06-09/wallets/me:\(chainType.rawValue)/transactions/\(encodedId)",
            method: .patch,
            body: body
        )
    }
}
