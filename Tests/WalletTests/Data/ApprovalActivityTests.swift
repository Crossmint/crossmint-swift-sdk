//
//  ApprovalActivityTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import CrossmintService
import Foundation
import Testing
import TestsUtils

@testable import Wallet

@Suite("Approval Activity", .tags(.unit))
struct ApprovalActivityTests {
    private let router = HTTPFixtureRouter()
    private let approvedAt = Date(timeIntervalSince1970: 1_760_608_860)

    private func activity(in history: ApprovalHistory, json: String) async throws -> ApprovalActivityPage {
        router.respond(to: "GET", path: "/wallets/me:evm/\(history.rawValue)", json: json)
        let crossmintService = DefaultCrossmintService(
            apiKey: try ApiKey(key: "ck_staging_test123"),
            appIdentifier: "com.crossmint.tests",
            httpClient: router.client
        )
        let service = DefaultWalletService(crossmintService: crossmintService, jsonCoder: DefaultJSONCoder())
        return try await service.approvalActivity(in: history, chainType: .evm, page: 2, perPage: 50)
    }

    @Test(arguments: [ApprovalHistory.transactions, .signatures])
    func requestsThePageOfTheHistory(history: ApprovalHistory) async throws {
        _ = try await activity(in: history, json: #"{"\#(history.rawValue)": []}"#)

        let url = try #require(router.lastRequest?.url)
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Set(query) == [URLQueryItem(name: "page", value: "2"), URLQueryItem(name: "perPage", value: "50")])
    }

    @Test(arguments: [#""2025-10-16T10:01:00.000Z""#, #""2025-10-16T10:01:00Z""#, "1760608860000"])
    func readsTheDateOfAnApproval(submittedAt: String) async throws {
        let page = try await activity(in: .signatures, json: """
            {"signatures": [
                {"id": "1", "approvals": {"pending": [], "submitted": [
                    {"signer": {"locator": "device:phone"}, "submittedAt": \(submittedAt)}
                ]}}
            ]}
            """)

        #expect(page.latestApprovals == [.device(publicKey: "phone"): approvedAt])
    }

    @Test func keepsTheLatestApprovalOfEachSignerAndCountsRecordsWithoutApprovals() async throws {
        let page = try await activity(in: .transactions, json: """
            {"transactions": [
                {"approvals": {"submitted": [{"signer": "device:phone", "submittedAt": 1000}]}},
                {"approvals": {"submitted": [{"signer": "device:phone", "submittedAt": 1760608860000}]}},
                {"approvals": {"submitted": [{"signer": "device:phone", "submittedAt": 2000}]}},
                {"id": "without approvals"}
            ]}
            """)

        #expect(page.recordCount == 4)
        #expect(page.latestApprovals == [.device(publicKey: "phone"): approvedAt])
    }

    @Test(arguments: ["pending", "submitted"])
    func readsTheMembersThatApprovedForAQuorum(list: String) async throws {
        let approvals = ["pending": "[]", "submitted": "[]"].merging([list: """
            [{"signer": {"locator": "quorum:1"}, "quorumApprovals": {"submitted": [
                {"member": {"locator": "device:phone"}, "submittedAt": 1760608860000}
            ]}}]
            """]) { _, entry in entry }

        let page = try await activity(in: .transactions, json: """
            {"transactions": [{"approvals": {
                "pending": \(approvals["pending"] ?? ""), "submitted": \(approvals["submitted"] ?? "")
            }}]}
            """)

        #expect(page.latestApprovals == [.device(publicKey: "phone"): approvedAt])
    }

    @Test(arguments: [
        #"{"signer": {"locator": "device:phone"}, "submittedAt": "yesterday"}"#,
        #"{"signer": {"locator": "device:phone"}}"#,
        #"{"submittedAt": 1760608860000}"#,
        #"{"quorumApprovals": {"submitted": [{"submittedAt": 1760608860000}]}}"#
    ])
    func failsWhenOneApprovalCannotBeRead(unreadable: String) async {
        await #expect(throws: WalletError.self) {
            try await activity(in: .transactions, json: """
                {"transactions": [
                    {"approvals": {"submitted": [{"signer": "device:other", "submittedAt": 1000}]}},
                    {"approvals": {"submitted": [\(unreadable)]}}
                ]}
                """)
        }
    }
}
