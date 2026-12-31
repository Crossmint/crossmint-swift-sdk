//
//  ApprovalHistoryApiModel.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

public enum ApprovalHistory: String, Sendable {
    case transactions
    case signatures
}

struct ApprovalHistoryApiModel: Decodable {
    private struct Record: Decodable {
        let approvals: Approvals?
    }

    private enum CodingKeys: String, CodingKey {
        case transactions, signatures
    }

    let approvals: [Transaction.Approvals?]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key: CodingKeys = container.contains(.signatures) ? .signatures : .transactions
        approvals = try container.decode([Record].self, forKey: key).map { $0.approvals?.toDomain }
    }
}
