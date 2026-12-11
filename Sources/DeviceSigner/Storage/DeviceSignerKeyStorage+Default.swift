extension DeviceSignerKeyStorage where Self == SecureEnclaveKeyStorage {
    /// The key storage backend for the current device: Secure Enclave-backed storage
    /// when the hardware is available, otherwise Keychain-backed storage.
    public static var `default`: DeviceSignerKeyStorage {
        .default(biometricPolicy: .none)
    }

    /// The key storage backend for the current device, which creates keys with `biometricPolicy`.
    ///
    /// The storage is Secure Enclave-backed when the hardware is available, otherwise Keychain-backed.
    /// Keys that already exist keep the policy they were created with.
    ///
    /// ```swift
    /// CrossmintSDK.configure(
    ///     apiKey: apiKey,
    ///     deviceSignerKeyStorage: .default(biometricPolicy: .session(biometricExpirationTime: 300))
    /// )
    /// ```
    public static func `default`(biometricPolicy: BiometricPolicy) -> DeviceSignerKeyStorage {
        let secureEnclaveStorage = SecureEnclaveKeyStorage(biometricPolicy: biometricPolicy)
        if secureEnclaveStorage.isAvailable() {
            return secureEnclaveStorage
        }
        return KeychainKeyStorage(biometricPolicy: biometricPolicy)
    }
}
