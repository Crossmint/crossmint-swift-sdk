public enum EVMChain: SpecificChain, CaseIterable, Equatable {
    public init?(_ from: String) {
        guard let knownChain = Known(rawValue: from) else { return nil }
        self = knownChain.chain
    }

    private enum Known: String {
        case ethereum
        case polygon
        case bsc
        case optimism
        case arbitrum
        case base
        case celo
        case robinhoodChain = "robinhood-chain"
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
        case skaleNebula = "skale-nebula"
        case avalanche
        case xai
        case shape
        case rari
        case viction
        case soneium
        case arbitrumSepolia = "arbitrum-sepolia"
        case avalancheFuji = "avalanche-fuji"
        case celoSepolia = "celo-sepolia"
        case robinhoodChainTestnet = "robinhood-chain-testnet"
        case arcTestnet = "arc-testnet"
        case tempoTestnet = "tempo-testnet"
        case flowTestnet = "flow-testnet"
        case curtis = "curtis"
        case barretTestnet = "barret-testnet"
        case baseSepolia = "base-sepolia"
        case bscTestnet = "bsc-testnet"
        case cotiTestnet = "coti-testnet"
        case ethereumSepolia = "ethereum-sepolia"
        case hypersonicTestnet = "hypersonic-testnet"
        case lightlinkPegasus = "lightlink-pegasus"
        case optimismSepolia = "optimism-sepolia"
        case polygonAmoy = "polygon-amoy"
        case rariTestnet = "rari-testnet"
        case shapeSepolia = "shape-sepolia"
        case skaleNebulaTestnet = "skale-nebula-testnet"
        case soneiumMinatoTestnet = "soneium-minato-testnet"
        case verifyTestnet = "verify-testnet"
        case victionTestnet = "viction-testnet"
        case xaiSepoliaTestnet = "xai-sepolia-testnet"
        case zoraSepolia = "zora-sepolia"
        case zenchainTestnet = "zenchain-testnet"

        var chain: EVMChain {
            switch self {
            case .ethereum: .ethereum
            case .polygon: .polygon
            case .bsc: .bsc
            case .optimism: .optimism
            case .arbitrum: .arbitrum
            case .base: .base
            case .celo: .celo
            case .robinhoodChain: .robinhoodChain
            case .arc: .arc
            case .tempo: .tempo
            case .flow: .flow
            case .zora: .zora
            case .arbitrumnova: .arbitrumnova
            case .apechain: .apechain
            case .apex: .apex
            case .boss: .boss
            case .coti: .coti
            case .lightlink: .lightlink
            case .skaleNebula: .skaleNebula
            case .avalanche: .avalanche
            case .xai: .xai
            case .shape: .shape
            case .rari: .rari
            case .viction: .viction
            case .soneium: .soneium
            case .arbitrumSepolia: .arbitrumSepolia
            case .avalancheFuji: .avalancheFuji
            case .celoSepolia: .celoSepolia
            case .robinhoodChainTestnet: .robinhoodChainTestnet
            case .arcTestnet: .arcTestnet
            case .tempoTestnet: .tempoTestnet
            case .flowTestnet: .flowTestnet
            case .curtis: .curtis
            case .barretTestnet: .barretTestnet
            case .baseSepolia: .baseSepolia
            case .bscTestnet: .bscTestnet
            case .cotiTestnet: .cotiTestnet
            case .ethereumSepolia: .ethereumSepolia
            case .hypersonicTestnet: .hypersonicTestnet
            case .lightlinkPegasus: .lightlinkPegasus
            case .optimismSepolia: .optimismSepolia
            case .polygonAmoy: .polygonAmoy
            case .rariTestnet: .rariTestnet
            case .shapeSepolia: .shapeSepolia
            case .skaleNebulaTestnet: .skaleNebulaTestnet
            case .soneiumMinatoTestnet: .soneiumMinatoTestnet
            case .verifyTestnet: .verifyTestnet
            case .victionTestnet: .victionTestnet
            case .xaiSepoliaTestnet: .xaiSepoliaTestnet
            case .zoraSepolia: .zoraSepolia
            case .zenchainTestnet: .zenchainTestnet
            }
        }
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

    public var chainType: ChainType {
        .evm
    }

    public var chain: Chain {
        switch self {
        case .ethereum: .ethereum
        case .polygon: .polygon
        case .bsc: .bsc
        case .optimism: .optimism
        case .arbitrum: .arbitrum
        case .base: .base
        case .celo: .celo
        case .robinhoodChain: .robinhoodChain
        case .arc: .arc
        case .tempo: .tempo
        case .flow: .flow
        case .zora: .zora
        case .arbitrumnova: .arbitrumnova
        case .apechain: .apechain
        case .apex: .apex
        case .boss: .boss
        case .coti: .coti
        case .lightlink: .lightlink
        case .skaleNebula: .skaleNebula
        case .avalanche: .avalanche
        case .xai: .xai
        case .shape: .shape
        case .rari: .rari
        case .viction: .viction
        case .soneium: .soneium
        case .arbitrumSepolia: .arbitrumSepolia
        case .avalancheFuji: .avalancheFuji
        case .celoSepolia: .celoSepolia
        case .robinhoodChainTestnet: .robinhoodChainTestnet
        case .arcTestnet: .arcTestnet
        case .tempoTestnet: .tempoTestnet
        case .flowTestnet: .flowTestnet
        case .curtis: .curtis
        case .barretTestnet: .barretTestnet
        case .baseSepolia: .baseSepolia
        case .bscTestnet: .bscTestnet
        case .cotiTestnet: .cotiTestnet
        case .ethereumSepolia: .ethereumSepolia
        case .hypersonicTestnet: .hypersonicTestnet
        case .lightlinkPegasus: .lightlinkPegasus
        case .optimismSepolia: .optimismSepolia
        case .polygonAmoy: .polygonAmoy
        case .rariTestnet: .rariTestnet
        case .shapeSepolia: .shapeSepolia
        case .skaleNebulaTestnet: .skaleNebulaTestnet
        case .soneiumMinatoTestnet: .soneiumMinatoTestnet
        case .verifyTestnet: .verifyTestnet
        case .victionTestnet: .victionTestnet
        case .xaiSepoliaTestnet: .xaiSepoliaTestnet
        case .zoraSepolia: .zoraSepolia
        case .zenchainTestnet: .zenchainTestnet
        }
    }

    public func isValid(isProductionEnvironment: Bool) -> Bool {
        isProductionEnvironment ? !isTest : isTest
    }

    public var name: String {
        switch self {
        case .ethereum: Known.ethereum.rawValue
        case .polygon: Known.polygon.rawValue
        case .bsc: Known.bsc.rawValue
        case .optimism: Known.optimism.rawValue
        case .arbitrum: Known.arbitrum.rawValue
        case .base: Known.base.rawValue
        case .celo: Known.celo.rawValue
        case .robinhoodChain: Known.robinhoodChain.rawValue
        case .arc: Known.arc.rawValue
        case .tempo: Known.tempo.rawValue
        case .flow: Known.flow.rawValue
        case .zora: Known.zora.rawValue
        case .arbitrumnova: Known.arbitrumnova.rawValue
        case .apechain: Known.apechain.rawValue
        case .apex: Known.apex.rawValue
        case .boss: Known.boss.rawValue
        case .coti: Known.coti.rawValue
        case .lightlink: Known.lightlink.rawValue
        case .skaleNebula: Known.skaleNebula.rawValue
        case .avalanche: Known.avalanche.rawValue
        case .xai: Known.xai.rawValue
        case .shape: Known.shape.rawValue
        case .rari: Known.rari.rawValue
        case .viction: Known.viction.rawValue
        case .soneium: Known.soneium.rawValue
        case .arbitrumSepolia: Known.arbitrumSepolia.rawValue
        case .avalancheFuji: Known.avalancheFuji.rawValue
        case .celoSepolia: Known.celoSepolia.rawValue
        case .robinhoodChainTestnet: Known.robinhoodChainTestnet.rawValue
        case .arcTestnet: Known.arcTestnet.rawValue
        case .tempoTestnet: Known.tempoTestnet.rawValue
        case .flowTestnet: Known.flowTestnet.rawValue
        case .curtis: Known.curtis.rawValue
        case .barretTestnet: Known.barretTestnet.rawValue
        case .baseSepolia: Known.baseSepolia.rawValue
        case .bscTestnet: Known.bscTestnet.rawValue
        case .cotiTestnet: Known.cotiTestnet.rawValue
        case .ethereumSepolia: Known.ethereumSepolia.rawValue
        case .hypersonicTestnet: Known.hypersonicTestnet.rawValue
        case .lightlinkPegasus: Known.lightlinkPegasus.rawValue
        case .optimismSepolia: Known.optimismSepolia.rawValue
        case .polygonAmoy: Known.polygonAmoy.rawValue
        case .rariTestnet: Known.rariTestnet.rawValue
        case .shapeSepolia: Known.shapeSepolia.rawValue
        case .skaleNebulaTestnet: Known.skaleNebulaTestnet.rawValue
        case .soneiumMinatoTestnet: Known.soneiumMinatoTestnet.rawValue
        case .verifyTestnet: Known.verifyTestnet.rawValue
        case .victionTestnet: Known.victionTestnet.rawValue
        case .xaiSepoliaTestnet: Known.xaiSepoliaTestnet.rawValue
        case .zoraSepolia: Known.zoraSepolia.rawValue
        case .zenchainTestnet: Known.zenchainTestnet.rawValue
        }
    }

    private var isTest: Bool {
        switch self {
        case .ethereum,
                .polygon,
                .bsc,
                .optimism,
                .arbitrum,
                .base,
                .celo,
                .robinhoodChain,
                .arc,
                .tempo,
                .flow,
                .zora,
                .arbitrumnova,
                .apechain,
                .apex,
                .boss,
                .coti,
                .lightlink,
                .skaleNebula,
                .avalanche,
                .xai,
                .shape,
                .rari,
                .viction,
                .soneium:
            false
        case .arbitrumSepolia,
                .avalancheFuji,
                .celoSepolia,
                .robinhoodChainTestnet,
                .arcTestnet,
                .tempoTestnet,
                .flowTestnet,
                .curtis,
                .barretTestnet,
                .baseSepolia,
                .bscTestnet,
                .cotiTestnet,
                .ethereumSepolia,
                .hypersonicTestnet,
                .lightlinkPegasus,
                .optimismSepolia,
                .polygonAmoy,
                .rariTestnet,
                .shapeSepolia,
                .skaleNebulaTestnet,
                .soneiumMinatoTestnet,
                .verifyTestnet,
                .victionTestnet,
                .xaiSepoliaTestnet,
                .zoraSepolia,
                .zenchainTestnet:
            true
        }
    }
}
