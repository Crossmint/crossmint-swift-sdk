import CrossmintCommonTypes
import CryptoKit
import DeviceSigner
import Foundation
import Utils

public struct DelegatedSignerEntry: Encodable {
    public enum Signer: Encodable, Equatable {
        case locator(SignerLocator)
        case device(publicKey: DevicePublicKey, name: String)
        case passkey(PasskeySignerData)
        indirect case quorum(threshold: Int, members: [Signer])

        public func encode(to encoder: Encoder) throws {
            switch self {
            case let .quorum(threshold, members):
                var container = encoder.container(keyedBy: QuorumCodingKeys.self)
                try container.encode("quorum", forKey: .type)
                try container.encode(threshold, forKey: .threshold)
                var list = container.nestedUnkeyedContainer(forKey: .members)
                for member in members {
                    if case let .locator(locator) = member, let data = locator.memberData {
                        try list.encode(AdminSignerRequestApiModel(data))
                    } else {
                        try list.encode(member)
                    }
                }
            case let .locator(locator):
                var container = encoder.singleValueContainer()
                try container.encode(locator)
            case let .passkey(data):
                var container = encoder.singleValueContainer()
                try container.encode(AdminSignerRequestApiModel(data))
            case let .device(publicKey, name):
                var container = encoder.container(keyedBy: DeviceCodingKeys.self)
                try container.encode("device", forKey: .type)
                try container.encode(publicKey, forKey: .publicKey)
                try container.encode(name, forKey: .name)
            }
        }

        private enum QuorumCodingKeys: String, CodingKey {
            case type
            case threshold
            case members
        }

        private enum DeviceCodingKeys: String, CodingKey {
            case type
            case publicKey
            case name
        }
    }

    public let signer: Signer
}

public struct DevicePublicKey: Encodable, Equatable {
    let algorithm: DeviceKeyAlgorithm
    let rawRepresentation: Data

    /// The x coordinate of a P-256 key, as hex with a `0x` prefix. Empty for other key types.
    public var x: String { coordinate(1..<33) }
    /// The y coordinate of a P-256 key, as hex with a `0x` prefix. Empty for other key types.
    public var y: String { coordinate(33..<65) }

    /// Reads a device signer public key encoded as base64.
    ///
    /// The key is a 65-byte uncompressed P-256 key (0x04, then x, then y) or a 2592-byte ML-DSA-87 key.
    /// Fails when the key has another format.
    public init?(publicKeyBase64: String) {
        guard let rawKey = Data(base64Encoded: publicKeyBase64),
              let algorithm = DeviceKeyAlgorithm(publicKeyByteCount: rawKey.count),
              algorithm != .p256 || rawKey.first == 0x04 else {
            return nil
        }
        self.algorithm = algorithm
        self.rawRepresentation = rawKey
    }

    var locator: SignerLocator {
        switch algorithm {
        case .p256:
            .device(publicKey: rawRepresentation.base64EncodedString())
        case .mlDSA87:
            .device(publicKey: Data(SHA256.hash(data: rawRepresentation)).base64EncodedString())
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch algorithm {
        case .p256:
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(x, forKey: .x)
            try container.encode(y, forKey: .y)
        case .mlDSA87:
            var container = encoder.singleValueContainer()
            try container.encode(rawRepresentation.toHexString(withPrefix: true))
        }
    }

    private func coordinate(_ range: Range<Int>) -> String {
        guard algorithm == .p256 else { return "" }
        return Data(rawRepresentation[range]).toHexString(withPrefix: true)
    }

    private enum CodingKeys: String, CodingKey {
        case x
        case y
    }
}

public struct CreateWalletParams: Encodable {
    struct InputConfig: Encodable {
        let adminSigner: AdminSignerRequestApiModel?
        let recoveryMethods: [AdminSignerRequestApiModel]?
        let delegatedSigners: [DelegatedSignerEntry]?

        init(adminSigner: any AdminSignerData, delegatedSigners: [DelegatedSignerEntry]?) {
            self.adminSigner = AdminSignerRequestApiModel(adminSigner)
            self.recoveryMethods = nil
            self.delegatedSigners = delegatedSigners
        }

        init(recoveryMethods: [any AdminSignerData], delegatedSigners: [DelegatedSignerEntry]?) {
            self.adminSigner = nil
            self.recoveryMethods = recoveryMethods.map(AdminSignerRequestApiModel.init)
            self.delegatedSigners = delegatedSigners
        }

        private enum CodingKeys: String, CodingKey {
            case adminSigner, recoveryMethods, delegatedSigners
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(adminSigner, forKey: .adminSigner)
            try container.encodeIfPresent(recoveryMethods, forKey: .recoveryMethods)
            try container.encodeIfPresent(delegatedSigners, forKey: .delegatedSigners)
        }
    }

    let chainType: ChainType
    let type: WalletType
    let config: InputConfig
}

private extension SignerLocator {
    var memberData: (any AdminSignerData)? {
        switch self {
        case .email(let email): EmailSignerData(email: email)
        case .phone(let phone): PhoneSignerData(phone: phone)
        case .externalWallet(let address): ExternalWalletSignerData(address: address)
        default: nil
        }
    }
}

extension DelegatedSignerEntry.Signer {
    static func registration(of config: SignerConfig) throws(WalletError) -> Self? {
        guard case .quorum = config else { return config.locator.map { .locator($0) } }
        return try quorum(from: config)
    }

    static func quorum(from config: SignerConfig) throws(WalletError) -> Self {
        guard case let .quorum(threshold, members) = config else {
            throw .walletGeneric("The signer is not a quorum.")
        }
        guard !members.isEmpty else {
            throw .walletGeneric("The quorum has no members.")
        }
        var memberSigners: [Self] = []
        for member in members {
            switch member {
            case .email, .phone, .externalWallet:
                guard let locator = member.locator else { continue }
                memberSigners.append(.locator(locator))
            case .passkey, .apiKey, .device, .quorum:
                throw .walletGeneric("The members of a quorum signer must be email, phone or external wallet signers.")
            }
        }
        return .quorum(threshold: threshold, members: memberSigners)
    }
}
