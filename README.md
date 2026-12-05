## Crossmint Swift SDK

### First Steps
Once the project is cloned, it's ready to be opened with Xcode. To do this, simply double-click the `Crossmint SDK.xcworkspace` file. This will open the SDK along with a small companion demo app that can be used as a test bed.
The app will start out of the box, but it will start showing error dialogs as soon as the API is used. To fix that, we need to add a couple of environment variables: `CROSSMINT_API_KEY` and `CROSSMINT_WHITELISTED_DOMAIN`. 

Take a look at the following screenshot to see a valid configuration. (As you can see, there is another environment variable that it's used to show all the network logs in Xcode)

[![Xcode screenshot showing the scheme configuration](/images/crossmint-demo-environment-setup.png)

### Device Signer Biometrics
Device signer keys sign without a prompt by default. To require Face ID or Touch ID, pass a `BiometricPolicy` when you configure the SDK, and turn the device signer on for the wallet:

```swift
CrossmintSDK.configure(
    apiKey: apiKey,
    deviceSignerKeyStorage: .default(biometricPolicy: .session(duration: 60))
)

let wallet = try await CrossmintSDK.shared.crossmintWallets.createWallet(
    chain: EVMChain.baseSepolia,
    recoveryMethods: [.email(email)],
    options: WalletOptions(deviceSigner: true)
)
```

The storage only sets the policy of device keys created from then on. Pass the same option to `getWallet(chain:options:)`. Without `deviceSigner: true` (or `.device` in `signers`), no device key is created at wallet creation.

| Policy | Prompt |
| --- | --- |
| `.none` (default) | Never. |
| `.always` | Every signature. |
| `.session(duration:)` | Once, then the key signs without a prompt for `duration` seconds. |

- The policy is fixed when a key is created. Existing keys keep theirs, and signing always follows the key's own policy, whichever storage signs.
- iOS lets one biometric check last at most 300 seconds (`BiometricPolicy.maximumSessionDuration`). Longer sessions are capped at 300 seconds; zero or negative durations behave like `.always`. A session also ends when the app quits, the key is replaced, or a signature fails.
- Looking a key up (`getKey`, `hasKey`) never shows a prompt.
- Add `NSFaceIDUsageDescription` to your app's `Info.plist`. Without it, iOS terminates the app the first time it asks for Face ID.

Handle the biometric errors so users aren't stuck. Wallet calls wrap them: transactions throw `TransactionError.transactionSigningFailed(error)`, signatures throw `SignatureError.signingFailed(underlyingError:)`, and `addSigner(.device)` or `recover()` throw `WalletError.deviceSignerBiometrics(error)`. A dismissed prompt is the exception: wallet transactions and signatures throw `.userCancelled`.

| Error | Meaning | Fallback |
| --- | --- | --- |
| `DeviceSignerError.biometricCancelled` | The user dismissed the prompt. | Offer to try again. |
| `DeviceSignerError.biometricFailed` | Not recognised, or biometrics are locked. | Try again, or sign with the wallet's recovery signer. |
| `DeviceSignerError.biometricUnavailable` | No Face ID or Touch ID hardware, or no passcode. Creating a protected key throws this too. | Use `.none` for this device, or another signer. |
| `DeviceSignerError.biometricNotEnrolled` | No face or finger enrolled. Creating a protected key throws this too. | Ask the user to set up Face ID or Touch ID, or use `.none`. |
| `DeviceSignerError.biometricKeyInvalidated` | A face or finger was added or removed after the key was created; the key can never sign again. | Recover the wallet to register a new device signer. |

Common mistakes:
- Missing `NSFaceIDUsageDescription`.
- Expecting a new policy to apply to existing keys. Generate a new device signer to change it.
- Enrolling a new face or finger permanently invalidates protected keys (`DeviceSignerError.biometricKeyInvalidated`), so keep a recovery signer on the wallet.

### How to Run Tests
Run the unit suite with `make test`. It builds for the iOS simulator through `xcodebuild`, which is what CI runs.

`swift test` does not work on a Mac host: the package declares only iOS, so a host build takes SwiftPM's default macOS 10.13 minimum, below the macOS 12 that `SwiftLintBuildToolPlugin` requires. `PasskeyDelegate` also uses `UIApplication` without a platform guard (the other UIKit uses are already behind `#if canImport(UIKit)`). Both need changes before `swift test` could run (tracked as QA-112).

Other targets: `make integration-test` runs the real-API flows (needs `TEST_RUNNER_PREVIEW_CK_KEY`), `make lint` runs SwiftLint.
