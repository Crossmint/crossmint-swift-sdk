extension DeviceSignerKeyStorage where Self == SecureEnclaveKeyStorage {
    public static var `default`: DeviceSignerKeyStorage {
        .default(biometricPolicy: .none)
    }

    /// The Secure Enclave storage when the device has one, otherwise the Keychain storage,
    /// creating keys that use `biometricPolicy`.
    ///
    /// ```swift
    /// CrossmintSDK.configure(
    ///     apiKey: apiKey,
    ///     deviceSignerKeyStorage: .default(biometricPolicy: .always)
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
