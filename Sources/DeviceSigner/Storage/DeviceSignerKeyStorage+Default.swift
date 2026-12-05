extension DeviceSignerKeyStorage where Self == SecureEnclaveKeyStorage {
    /// The key storage backend for the current device: Secure Enclave-backed storage
    /// when the hardware is available, otherwise Keychain-backed storage.
    public static var `default`: DeviceSignerKeyStorage {
        .default(biometricPolicy: .none)
    }

    /// The Secure Enclave storage when the device has one, otherwise the Keychain storage,
    /// creating keys that use `biometricPolicy`.
    ///
    /// ```swift
    /// CrossmintSDK.configure(
    ///     apiKey: apiKey,
    ///     deviceSignerKeyStorage: .default(biometricPolicy: .session(duration: 60))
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
