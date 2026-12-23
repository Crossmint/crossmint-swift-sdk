// swift-tools-version: 6.0

import PackageDescription

let basePlugins: [PackageDescription.Target.PluginUsage] = [
    .plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")
]

let baseDependencies: [PackageDescription.Target.Dependency] = [
    "Logger",
    "Utils"
]

let package = Package(
    name: "CrossmintSDK",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "CrossmintClientSDK",
            targets: [
                "CrossmintClient"
            ]
        ),
        .library(
            name: "CrossmintDeviceSigner",
            targets: [
                "DeviceSigner"
            ]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/21-DOT-DEV/swift-secp256k1", exact: "0.20.0"),
        .package(url: "https://github.com/bitflying/SwiftKeccak", exact: "0.1.2"),
        .package(url: "https://github.com/attaswift/BigInt", from: "5.4.0"),
        .package(url: "https://github.com/ekscrypto/SwiftEmailValidator", exact: "1.0.4"),
        .package(url: "https://github.com/valpackett/SwiftCBOR", exact: "0.5.0"),
        // Plugins
        // If the Swiftlint version is updated, update the binary in the Makefile.
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", exact: "0.59.1")
    ],
    targets: [
        .target(
            name: "CrossmintClient",
            dependencies: baseDependencies + [
                "CrossmintService",
                "Wallet",
                "CrossmintAuth",
                "CrossmintCommonTypes",
                "SecureStorage",
                "DeviceSigner"
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ],
            plugins: basePlugins
        ),
        .target(
            name: "CrossmintCommonTypes",
            dependencies: ["Utils"],
            plugins: basePlugins
        ),
        .target(
            name: "CrossmintService",
            dependencies: ["Utils", "Http"],
            plugins: basePlugins
        ),
        .target(
            name: "Http",
            dependencies: baseDependencies,
            plugins: basePlugins
        ),
        .target(
            name: "Logger",
            dependencies: [
                "Utils"
            ],
            plugins: basePlugins
        ),
        .target(
            name: "DeviceSigner"
        ),
        .target(
            name: "Wallet",
            dependencies: baseDependencies + [
                "Http",
                "CrossmintService",
                "CrossmintAuth",
                "CrossmintCommonTypes",
                "Passkeys",
                "DeviceSigner",
                .product(name: "P256K", package: "swift-secp256k1"),
                .product(name: "libsecp256k1", package: "swift-secp256k1"),
                .product(name: "SwiftKeccak", package: "SwiftKeccak"),
                .product(name: "BigInt", package: "BigInt"),
                "Web"
            ],
            plugins: basePlugins
        ),
        .target(
            name: "Utils",
            dependencies: [
                .product(name: "SwiftEmailValidator", package: "SwiftEmailValidator"),
                .product(name: "BigInt", package: "BigInt")
            ],
            plugins: basePlugins
        ),
        .target(
            name: "CrossmintAuth",
            dependencies: baseDependencies + ["CrossmintService", "Http", "SecureStorage"],
            path: "Sources/CrossmintAuth",
            plugins: basePlugins
        ),
        .target(
            name: "SecureStorage",
            dependencies: ["Logger"],
            plugins: basePlugins
        ),
        .target(
            name: "Passkeys",
            dependencies: [
                "Utils",
                .product(name: "SwiftCBOR", package: "SwiftCBOR"),
                .product(name: "BigInt", package: "BigInt")
            ],
            plugins: basePlugins
        ),
        .target(
            name: "Web",
            dependencies: baseDependencies + ["CrossmintAuth", "CrossmintCommonTypes"],
            plugins: basePlugins
        ),
        //
        // MARK: - Tests
        //
        .testTarget(
            name: "CrossmintCommonTypesTests",
            dependencies: [
                "CrossmintCommonTypes"
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "CrossmintServiceTests",
            dependencies: [
                "Http",
                "TestsUtils",
                "CrossmintService"
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "WalletTests",
            dependencies: [
                "Wallet",
                "TestsUtils",
                "Web"
            ],
            resources: [
                .process("Resources/WalletPasskey.json"),
                .process("Resources/WalletPasskeyWithDelegatedPasskey.json"),
                .process("Resources/WalletPasskeyWithTwoDelegatedPasskeys.json"),
                .process("Resources/Balances/BalancesBreakdown.json"),
                .process("Resources/Balances/BalancesRepeatedToken.json"),
                .process("Resources/Balances/BalancesMalformedBreakdown.json"),
                .process("Resources/WalletEVMKeypair.json"),
                .process("Resources/WalletSolanaFireblocks.json"),
                .process("Resources/WalletSolanaKeypair.json"),
                .process("Resources/Transaction/CreateTransactionAwaitingApproval.json"),
                .process("Resources/Transaction/SolanaQuorumTransactionCancelled.json"),
                .process("Resources/Transaction/SolanaQuorumTransferAwaitingApproval.json"),
                .process("Resources/Transaction/TransactionAwaitingApiKeyApproval.json"),
                .process("Resources/Transaction/SignTransactionResponse.json"),
                .process("Resources/Transaction/FailedTransactionResponse.json"),
                .process("Resources/Transaction/CreateSolanaTransactionResponse.json"),
                .process("Resources/Transaction/CreateStellarTransactionResponse.json"),
                .process("Resources/Transaction/StellarTransactionAwaitingQuorum.json"),
                .process("Resources/Transaction/StellarTransactionQuorumApproved.json"),
                .process("Resources/Transaction/StellarTransactionAwaitingOneOfTwoMembers.json"),
                .process("Resources/Transaction/SolanaSignerRegistrationAwaitingApproval.json"),
                .process("Resources/Transaction/SolanaTransactionAwaitingDeviceApproval.json"),
                .process("Resources/Transaction/ListTransactionsResponse.json"),
                .process("Resources/Transaction/ListSolanaTransactionsResponse.json"),
                .process("Resources/Transaction/ListTransactionsResponseWithBadRow.json"),
                .process("Resources/Transaction/GetTransactionResponse.json"),
                .process("Resources/Transaction/RemoveSignerTransactionSuccess.json"),
                .process("Resources/Transaction/RecoveryMethodTransactionFailed.json"),
                .process("Resources/Transaction/AddRecoveryMethodResponse.json"),
                .process("Resources/Transaction/EVMAddRecoveryMethodResponse.json"),
                .process("Resources/Signature/CreateSignatureAwaitingApproval.json"),
                .process("Resources/Signature/SignatureAwaitingQuorum.json"),
                .process("Resources/Signature/SignatureQuorumApproved.json"),
                .process("Resources/Signature/SignatureFailed.json"),
                .process("Resources/Signature/SignatureAwaitingDeviceApproval.json"),
                .process("Resources/WalletEVMApiKey.json"),
                .process("Resources/WalletEVMApiKeyWithDelegatedSigners.json"),
                .process("Resources/WalletEVMEmail.json"),
                .process("Resources/WalletEVMRecoveryMethods.json"),
                .process("Resources/WalletEVMRecoveryMethodsOnOtherChain.json"),
                .process("Resources/WalletSolanaEmail.json"),
                .process("Resources/WalletSolanaSigners.json"),
                .process("Resources/WalletSolanaUnknownSigner.json"),
                .process("Resources/WalletEVMSigners.json"),
                .process("Resources/WalletEVMNamedSigners.json"),
                .process("Resources/WalletSolanaEmailWithStaleDeviceSigner.json"),
                .process("Resources/WalletEVMPhone.json"),
                .process("Resources/WalletSolanaRecoveryMethods.json"),
                .process("Resources/WalletSolanaFailedRecoveryMethod.json"),
                .process("Resources/WalletStellarRecoveryMethods.json"),
                .process("Resources/WalletStellarExternalWallet.json"),
                .process("Resources/WalletStellarPasskey.json"),
                .process("Resources/WalletStellarQuorum.json"),
                .process("Resources/WalletStellarQuorumWithPasskey.json"),
                .process("Resources/WalletStellarTwoQuorumsSharedPasskey.json"),
                .process("Resources/WalletEVMQuorum.json"),
                .process("Resources/WalletSolanaQuorum.json"),
                .process("Resources/WalletStellarTwoQuorums.json"),
                .process("Resources/WalletStellarQuorumThenEmail.json"),
                .process("Resources/WalletStellarQuorumPendingDevice.json"),
                .process("Resources/WalletStellarTwoSignerQuorums.json"),
                .process("Resources/WalletStellarQuorumReplacedDevice.json"),
                .process("Resources/WalletSolanaUnsupportedSigners.json"),
                .process("Resources/WalletSolanaOnlyUnsupportedSigner.json"),
                .process("Resources/WalletSolanaInvalidAdminSigner.json"),
                .process("Resources/Transfer/ListTransfersResponse.json")
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "UtilsTests",
            dependencies: [
                "Utils"
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "WebTests",
            dependencies: [
                "Web",
                "TestsUtils",
                "CrossmintAuth",
                "CrossmintCommonTypes"
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "DeviceSignerTests",
            dependencies: [
                "DeviceSigner",
                "TestsUtils"
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "IntegrationTests",
            dependencies: [
                "CrossmintAuth",
                "CrossmintCommonTypes",
                "CrossmintService",
                "DeviceSigner",
                "Http",
                "SecureStorage",
                "Wallet",
                .product(name: "SwiftKeccak", package: "SwiftKeccak")
            ],
            plugins: basePlugins
        ),
        .testTarget(
            name: "LoggerTests",
            dependencies: [
                "Logger"
            ],
            plugins: basePlugins
        ),
        .target(
            name: "TestsUtils",
            dependencies: [
                "CrossmintAuth",
                "CrossmintService",
                "DeviceSigner",
                "Http",
                "Web",
                .product(name: "P256K", package: "swift-secp256k1")
            ]
        )
    ]
)
