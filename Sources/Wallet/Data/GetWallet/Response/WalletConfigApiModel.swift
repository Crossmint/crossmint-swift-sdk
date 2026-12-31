import CrossmintCommonTypes
import Foundation
import Logger

struct WalletSignerConfigApiModel: Decodable, Sendable {
    let locator: SignerLocator
    let name: String?
    let quorum: QuorumSignerData?
    let registration: SignerRegistrationRecord?

    private enum CodingKeys: String, CodingKey {
        case locator, name, type
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        locator = try container.decode(SignerLocator.self, forKey: .locator)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        registration = try? SignerRegistrationRecord(from: decoder)
        let type = try container.decodeIfPresent(String.self, forKey: .type)
        if type == AdminSignerDataType.quorum.rawValue {
            quorum = try QuorumSignerApiModel(from: decoder).toDomain as? QuorumSignerData
        } else {
            quorum = nil
        }
    }
}

struct SignerRegistrationRecord: Decodable, Sendable {
    private struct Entry: Decodable {
        let createdAt: ApiTimestamp?
    }

    private let chainNames: Set<String>
    let latest: Date?

    private enum CodingKeys: String, CodingKey {
        case transaction, chains
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let transaction = try container.decodeIfPresent(Entry.self, forKey: .transaction)
        let chains = try container.decodeIfPresent([String: Entry].self, forKey: .chains) ?? [:]
        chainNames = Set(chains.keys)
        latest = (chains.values.map(\.createdAt) + [transaction?.createdAt]).compactMap { $0?.date }.max()
    }

    func covers(_ chain: Chain) -> Bool {
        chain.chainType != .evm || chainNames.isEmpty || chainNames.contains(chain.name)
    }
}

struct RecoveryMethodApiModel {
    let signer: AdminSignerApiModel
    let status: SignerStatus
    let chains: [String: SignerStatus]?

    func toDomain(on chain: Chain) -> RecoveryMethod? {
        guard chain.chainType == .evm else {
            return RecoveryMethod(signer: signer.toDomain, status: status)
        }
        guard let chains else {
            return RecoveryMethod(signer: signer.toDomain, status: .active)
        }
        guard let chainStatus = chains[chain.name] else { return nil }
        return RecoveryMethod(signer: signer.toDomain, status: chainStatus)
    }
}

private struct RecoveryMethodChainApiModel: Decodable {
    let status: SignerStatus
}

public struct WalletConfigApiModel: Decodable {
    public let adminSigner: AdminSignerApiModel
    let recoveryMethods: [RecoveryMethodApiModel]?
    let signers: [WalletSignerConfigApiModel]?

    enum CodingKeys: String, CodingKey {
        case adminSigner
        case recoveryMethods
        case signers = "delegatedSigners"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let recoveryMethods = try Self.decodeRecoveryMethods(from: container)
        self.recoveryMethods = recoveryMethods

        let adminSignerDecoder = try container.superDecoder(forKey: .adminSigner)
        let adminSignerType = try Self.rawSignerType(from: adminSignerDecoder)
        if AdminSignerDataType(rawValue: adminSignerType) == nil, let fallback = recoveryMethods?.first {
            Logger.smartWallet.warning(LogEvents.walletConfigAdminSignerFallback, attributes: [
                "type": adminSignerType
            ])
            adminSigner = fallback.signer
        } else {
            adminSigner = try Self.decodeSigner(from: adminSignerDecoder)
        }

        signers = try container.decodeIfPresent([WalletSignerConfigApiModel].self, forKey: .signers)
    }

    private enum AdminSignerCodingKeys: String, CodingKey {
        case type
    }

    private enum RecoveryMethodCodingKeys: String, CodingKey {
        case status
        case chains
    }

    private static func decodeRecoveryMethods(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [RecoveryMethodApiModel]? {
        guard container.contains(.recoveryMethods) else { return nil }
        var list = try container.nestedUnkeyedContainer(forKey: .recoveryMethods)
        var methods: [RecoveryMethodApiModel] = []
        while !list.isAtEnd {
            let entry = try list.superDecoder()
            let rawType = try rawSignerType(from: entry)
            guard AdminSignerDataType(rawValue: rawType) != nil else {
                Logger.smartWallet.warning(LogEvents.walletConfigRecoverySignerSkipped, attributes: [
                    "type": rawType
                ])
                continue
            }
            let container = try entry.container(keyedBy: RecoveryMethodCodingKeys.self)
            let status = try container.decodeIfPresent(SignerStatus.self, forKey: .status)
            let chains = try container.decodeIfPresent([String: RecoveryMethodChainApiModel].self, forKey: .chains)
            let signer = try decodeSigner(from: entry)
            methods.append(RecoveryMethodApiModel(
                signer: signer,
                status: status ?? .unknown,
                chains: chains?.mapValues(\.status)
            ))
        }
        return methods
    }

    static func rawSignerType(from decoder: Decoder) throws -> String {
        let typeContainer = try decoder.container(keyedBy: AdminSignerCodingKeys.self)
        return try typeContainer.decode(String.self, forKey: .type)
    }

    static func decodeSigner(from decoder: Decoder) throws -> AdminSignerApiModel {
        let typeContainer = try decoder.container(keyedBy: AdminSignerCodingKeys.self)
        let rawType = try rawSignerType(from: decoder)
        guard let type = AdminSignerDataType(rawValue: rawType) else {
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: typeContainer,
                debugDescription: "This SDK version does not support the signer type \"\(rawType)\""
            )
        }

        switch type {
        case .passkey:
            return try EvmPasskeySignerApiModel(from: decoder)
        case .email:
            return try EmailSignerApiModel(from: decoder)
        case .phone:
            return try PhoneSignerApiModel(from: decoder)
        case .apiKey:
            return try ApiKeySignerApiModel(from: decoder)
        case .externalWallet:
            return try ExternalWalletSignerApiModel(from: decoder)
        case .server:
            return try ServerSignerApiModel(from: decoder)
        case .quorum:
            return try QuorumSignerApiModel(from: decoder)
        }
    }

    func toDomain(on chain: Chain) -> WalletConfig {
        let signerQuorums = (signers ?? []).compactMap(\.quorum)
        let methods = (recoveryMethods ?? []).compactMap { $0.toDomain(on: chain) }
        guard let first = methods.first else {
            return WalletConfig(recovery: RecoveryMethod(signer: adminSigner.toDomain), signerQuorums: signerQuorums)
        }
        return WalletConfig(recovery: first, others: Array(methods.dropFirst()), signerQuorums: signerQuorums)
    }
}
