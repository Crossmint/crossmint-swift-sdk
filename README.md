<div align="center">
  <a href="https://www.crossmint.com">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="images/crossmint-logo-dark.svg">
      <img src="images/crossmint-logo-light.svg" alt="Crossmint" width="320">
    </picture>
  </a>

  <h1>Crossmint Swift SDK</h1>

  <p>
    Create and manage Crossmint wallets in your iOS app, on EVM chains, Solana and Stellar.
    <br />
    <br />
    <a href="https://docs.crossmint.com/wallets/quickstarts/swift">Docs</a>
    ·
    <a href="Examples/SmartWalletsDemo">Demo App</a>
    ·
    <a href="https://github.com/Crossmint/crossmint-swift-sdk/releases">Releases</a>
    ·
    <a href="https://github.com/Crossmint/crossmint-swift-sdk/issues">Issues</a>
  </p>

  <p>
    <a href="https://github.com/Crossmint/crossmint-swift-sdk/releases"><img src="https://img.shields.io/github/v/release/Crossmint/crossmint-swift-sdk?color=00C768" alt="Latest release"></a>
    <img src="https://img.shields.io/badge/iOS-15%2B-00C768" alt="iOS 15 or later">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-00C768" alt="Apache 2.0 license"></a>
  </p>
</div>

> [!NOTE]
> To add the Crossmint checkout to your app, use the [Crossmint Checkout SDK for Swift](https://github.com/Crossmint/crossmint-checkout-swift).

## Requirements

- iOS 15 or later
- Xcode 16 or later
- A [client API key](https://docs.crossmint.com/introduction/platform/api-keys/client-side), which starts with `ck_`. Never put a server key (`sk_`) in an app.

## Installation

In Xcode, select File > Add Package Dependencies and enter this URL:

```
https://github.com/Crossmint/crossmint-swift-sdk
```

Add the `CrossmintClientSDK` product to your app target.

## Quickstart

```swift
import CrossmintClient

// Call once, when the app starts
CrossmintSDK.configure(apiKey: "<YOUR_STAGING_CLIENT_API_KEY>")

// Use the JWT from your authentication provider
await CrossmintSDK.shared.setJWT(jwt)

let wallet = try await CrossmintSDK.shared.crossmintWallets.createWallet(
    chain: EVMChain.baseSepolia, // With a production key, use a mainnet chain such as .base
    recoveryMethods: [.email("user@example.com")]
)
```

To sign transactions with email or phone, add `.crossmintNonCustodialSigner()` to your root view. The [full quickstart](https://docs.crossmint.com/wallets/quickstarts/swift) covers this, sign-in and sending tokens.

## Documentation

- [Use your own authentication provider](https://docs.crossmint.com/wallets/guides/bring-your-own-auth)
- [Add signers to a wallet](https://docs.crossmint.com/wallets/guides/signers/add-signers)
- [Transfer tokens](https://docs.crossmint.com/wallets/guides/transfer-tokens)
- [Supported chains](https://docs.crossmint.com/introduction/supported-chains)
- [Swift API reference](https://docs.crossmint.com/sdk-reference/wallets/swift/classes/wallet)

## Development

Open `Crossmint SDK.xcworkspace`. To run the demo app, set `crossmintApiKey` in `Examples/SmartWalletsDemo/SmartWalletsDemo/Login/CrossmintAuthManager.swift`.

Run `make test` for the unit tests and `make lint` for SwiftLint. `swift test` fails on a Mac because the package supports only iOS.

## Support

Open an [issue](https://github.com/Crossmint/crossmint-swift-sdk/issues) or [contact the Crossmint team](https://www.crossmint.com/contact).

## License

[Apache 2.0](LICENSE)
