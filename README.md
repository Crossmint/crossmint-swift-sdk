## Crossmint Swift SDK

### First Steps
Once the project is cloned, it's ready to be opened with Xcode. To do this, simply double-click the `Crossmint SDK.xcworkspace` file. This will open the SDK along with a small companion demo app that can be used as a test bed.
The app will start out of the box, but it will start showing error dialogs as soon as the API is used. To fix that, we need to add a couple of environment variables: `CROSSMINT_API_KEY` and `CROSSMINT_WHITELISTED_DOMAIN`. 

Take a look at the following screenshot to see a valid configuration. (As you can see, there is another environment variable that it's used to show all the network logs in Xcode)

[![Xcode screenshot showing the scheme configuration](/images/crossmint-demo-environment-setup.png)

### Device Signer Biometrics
A device signer key can require Face ID or Touch ID before it signs. By default, a device signer key signs without a prompt.

To set the policy for new keys, give a `BiometricPolicy` to the key storage when you configure the SDK:

```swift
CrossmintSDK.configure(
    apiKey: apiKey,
    deviceSignerKeyStorage: .default(biometricPolicy: .session(biometricExpirationTime: 300))
)
```

Add the `NSFaceIDUsageDescription` key to the `Info.plist` file of your app. iOS needs this key before the app can use Face ID.

| Policy | Prompt |
| --- | --- |
| `.none` | No prompt. This is the default policy. |
| `.always` | One prompt for each signature. |
| `.session(biometricExpirationTime:)` | One prompt. Then the key signs without a prompt for `biometricExpirationTime` seconds. |

The `biometricExpirationTime` must be more than 0 and at most 300 seconds. If it is not, key creation throws `DeviceSignerError.invalidBiometricPolicy`.

A session stops at each of these events:
- The app quits.
- A signature fails.
- The app deletes or replaces the key.

The policy applies only to keys that the storage creates. A key keeps the policy that it got at creation.

The policy applies to every key type: P-256 keys, and on iOS 26 or later the ML-DSA-65 and ML-DSA-87 keys in the Secure Enclave. New Stellar wallets use ML-DSA-87 keys. If the device has no Secure Enclave, the SDK keeps P-256 keys in the Keychain under the same policy.

Only Face ID or Touch ID can unlock a protected key. The device passcode cannot unlock it.

If the user adds or removes a face or finger, the protected key cannot sign again. The SDK throws `DeviceSignerError.biometricKeyInvalidated`.

Key creation, `getKey(address:)` and `hasKey(publicKeyBase64:)` never show a prompt, for every key type.

#### Biometric Errors
Each error has a fallback for the user:

| Error | Cause | Fallback |
| --- | --- | --- |
| `DeviceSignerError.biometricCancelled` | The user closed the prompt. | Let the user try again. |
| `DeviceSignerError.biometricFailed` | Face ID or Touch ID did not recognize the user, or it is locked. | Let the user try again, or use another signer of the wallet. |
| `DeviceSignerError.biometricUnavailable` | The device has no Face ID or Touch ID, or the app cannot use it. | Use the `.none` policy on this device, or use another signer. |
| `DeviceSignerError.biometricNotEnrolled` | The device has no enrolled face or finger. | Ask the user to set up Face ID or Touch ID, or use the `.none` policy. |
| `DeviceSignerError.biometricKeyInvalidated` | The user added or removed a face or finger after the SDK created the key. The key cannot sign again. | Call `recover()` on the wallet. It registers a new device signer key. |
| `DeviceSignerError.invalidBiometricPolicy` | `biometricExpirationTime` is not more than 0 and at most 300 seconds. | Use a `biometricExpirationTime` of more than 0 and at most 300 seconds, or the `.always` policy. |

Wallet calls wrap these errors:
- A transaction throws `TransactionError.transactionSigningFailed`. If the user closed the prompt, it throws `TransactionError.userCancelled`.
- A signature throws `SignatureError.signingFailed(underlyingError:)`. If the user closed the prompt, it throws `SignatureError.userCancelled`.
- `recover()` and `addSigner(.device)` throw `WalletError.deviceSignerBiometrics` if Face ID or Touch ID stops a new key.

Common mistakes:
- The app has no `NSFaceIDUsageDescription` key.
- The app expects a new policy to change the keys that exist. Only new keys get the new policy.
- The app treats `biometricKeyInvalidated` as a temporary error. The key cannot sign again, so call `recover()`.

### How to Run Tests
Run the unit suite with `make test`. It builds for the iOS simulator through `xcodebuild`, which is what CI runs.

`swift test` does not work on a Mac host: the package declares only iOS, so a host build takes SwiftPM's default macOS 10.13 minimum, below the macOS 12 that `SwiftLintBuildToolPlugin` requires. `PasskeyDelegate` also uses `UIApplication` without a platform guard (the other UIKit uses are already behind `#if canImport(UIKit)`). Both need changes before `swift test` could run (tracked as QA-112).

Other targets: `make integration-test` runs the real-API flows (needs `TEST_RUNNER_PREVIEW_CK_KEY`), `make lint` runs SwiftLint.
