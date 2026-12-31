//
//  ApprovalHistoryApiModel.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import Foundation

public enum ApprovalHistory: String, Sendable {
    case transactions
    case signatures
}

public struct ApprovalActivityPage: Sendable {
    let recordCount: Int
    let latestApprovals: [SignerLocator: Date]
}

struct ApprovalHistoryApiModel: Decodable {
    private struct Record: Decodable {
        let approvals: Approvals?
    }

    private struct Approvals: Decodable {
        let pending: [PendingEntry]?
        let submitted: [SubmittedEntry]
    }

    private struct PendingEntry: Decodable {
        let quorumApprovals: QuorumApprovals?
    }

    private struct QuorumApprovals: Decodable {
        let submitted: [MemberApproval]
    }

    private struct MemberApproval: Decodable {
        let member: SignerApiModel
        let submittedAt: ApiTimestamp
    }

    private struct SubmittedEntry: Decodable {
        let approvals: [(signer: SignerApiModel, submittedAt: ApiTimestamp)]

        private enum CodingKeys: String, CodingKey {
            case quorumApprovals, signer, submittedAt
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let quorum = try container.decodeIfPresent(QuorumApprovals.self, forKey: .quorumApprovals) {
                approvals = quorum.submitted.map { ($0.member, $0.submittedAt) }
            } else {
                approvals = [(
                    try container.decode(SignerApiModel.self, forKey: .signer),
                    try container.decode(ApiTimestamp.self, forKey: .submittedAt)
                )]
            }
        }
    }

    private let records: [Record]

    private enum CodingKeys: String, CodingKey {
        case transactions, signatures
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key: CodingKeys = container.contains(.signatures) ? .signatures : .transactions
        records = try container.decode([Record].self, forKey: key)
    }

    var toDomain: ApprovalActivityPage {
        let approvals = records.compactMap(\.approvals).flatMap { approvals in
            let pendingQuorums = (approvals.pending ?? []).compactMap(\.quorumApprovals)
            return approvals.submitted.flatMap(\.approvals)
                + pendingQuorums.flatMap(\.submitted).map { ($0.member, $0.submittedAt) }
        }
        return ApprovalActivityPage(
            recordCount: records.count,
            latestApprovals: Dictionary(
                approvals.map { (SignerLocator(orUnknown: $0.signer.locator), $0.submittedAt.date) },
                uniquingKeysWith: max
            )
        )
    }
}
