public enum Chain: AnyChain, Equatable, Sendable, Hashable {
    public init(_ from: String) {
        let types: [any SpecificChain.Type] = [
            EVMChain.self, SolanaChain.self, StellarChain.self
        ]

        let firstMatchingTypeThatProducesAValidChain = types.compactMap { type in
            type.init(from)
        }.first

        self = firstMatchingTypeThatProducesAValidChain?.chain ?? .unknown(name: from)
    }

    case ethereum
    case polygon
    case bsc
    case optimism
    case arbitrum
    case base
    case celo
    case robinhoodChain
    case arc
    case tempo
    case flow
    case zora
    case arbitrumnova
    case apechain
    case apex
    case boss
    case coti
    case lightlink
    case skaleNebula
    case avalanche
    case xai
    case shape
    case rari
    case viction
    case soneium
    case arbitrumSepolia
    case avalancheFuji
    case celoSepolia
    case robinhoodChainTestnet
    case arcTestnet
    case tempoTestnet
    case flowTestnet
    case curtis
    case barretTestnet
    case baseSepolia
    case bscTestnet
    case cotiTestnet
    case ethereumSepolia
    case hypersonicTestnet
    case lightlinkPegasus
    case optimismSepolia
    case polygonAmoy
    case rariTestnet
    case shapeSepolia
    case skaleNebulaTestnet
    case soneiumMinatoTestnet
    case verifyTestnet
    case victionTestnet
    case xaiSepoliaTestnet
    case zoraSepolia
    case zenchainTestnet

    case stellar
    case solana

    case unknown(name: String)

    private var specificChain: (any SpecificChain) {
        switch self {
        case .ethereum:
            EVMChain.ethereum
        case .polygon:
            EVMChain.polygon
        case .bsc:
            EVMChain.bsc
        case .optimism:
            EVMChain.optimism
        case .arbitrum:
            EVMChain.arbitrum
        case .base:
            EVMChain.base
        case .celo:
            EVMChain.celo
        case .robinhoodChain:
            EVMChain.robinhoodChain
        case .arc:
            EVMChain.arc
        case .tempo:
            EVMChain.tempo
        case .flow:
            EVMChain.flow
        case .zora:
            EVMChain.zora
        case .arbitrumnova:
            EVMChain.arbitrumnova
        case .apechain:
            EVMChain.apechain
        case .apex:
            EVMChain.apex
        case .boss:
            EVMChain.boss
        case .coti:
            EVMChain.coti
        case .lightlink:
            EVMChain.lightlink
        case .skaleNebula:
            EVMChain.skaleNebula
        case .avalanche:
            EVMChain.avalanche
        case .xai:
            EVMChain.xai
        case .shape:
            EVMChain.shape
        case .rari:
            EVMChain.rari
        case .viction:
            EVMChain.viction
        case .soneium:
            EVMChain.soneium
        case .arbitrumSepolia:
            EVMChain.arbitrumSepolia
        case .avalancheFuji:
            EVMChain.avalancheFuji
        case .celoSepolia:
            EVMChain.celoSepolia
        case .robinhoodChainTestnet:
            EVMChain.robinhoodChainTestnet
        case .arcTestnet:
            EVMChain.arcTestnet
        case .tempoTestnet:
            EVMChain.tempoTestnet
        case .flowTestnet:
            EVMChain.flowTestnet
        case .curtis:
            EVMChain.curtis
        case .barretTestnet:
            EVMChain.barretTestnet
        case .baseSepolia:
            EVMChain.baseSepolia
        case .bscTestnet:
            EVMChain.bscTestnet
        case .cotiTestnet:
            EVMChain.cotiTestnet
        case .ethereumSepolia:
            EVMChain.ethereumSepolia
        case .hypersonicTestnet:
            EVMChain.hypersonicTestnet
        case .lightlinkPegasus:
            EVMChain.lightlinkPegasus
        case .optimismSepolia:
            EVMChain.optimismSepolia
        case .polygonAmoy:
            EVMChain.polygonAmoy
        case .rariTestnet:
            EVMChain.rariTestnet
        case .shapeSepolia:
            EVMChain.shapeSepolia
        case .skaleNebulaTestnet:
            EVMChain.skaleNebulaTestnet
        case .soneiumMinatoTestnet:
            EVMChain.soneiumMinatoTestnet
        case .verifyTestnet:
            EVMChain.verifyTestnet
        case .victionTestnet:
            EVMChain.victionTestnet
        case .xaiSepoliaTestnet:
            EVMChain.xaiSepoliaTestnet
        case .zoraSepolia:
            EVMChain.zoraSepolia
        case .zenchainTestnet:
            EVMChain.zenchainTestnet
        case .stellar:
            StellarChain.stellar
        case .solana:
            SolanaChain.solana
        case .unknown(name: let name):
            UnknownChain.unknown(name: name)
        }
    }

    public var name: String {
        specificChain.name
    }

    public var chainType: ChainType {
        specificChain.chainType
    }

    public func isValid(isProductionEnvironment: Bool) -> Bool {
        specificChain.isValid(isProductionEnvironment: isProductionEnvironment)
    }
}
