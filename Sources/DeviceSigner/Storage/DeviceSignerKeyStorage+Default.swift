extension DeviceSignerKeyStorage where Self == SecureEnclaveKeyStorage {
    /// The key storage for this device.
    ///
    /// It uses the Secure Enclave when the device has one, and the Keychain if not.
    public static var `default`: DeviceSignerKeyStorage {
        .default(biometricPolicy: .none)
    }

    /// Creates the key storage for this device.
    ///
    /// It uses the Secure Enclave when the device has one, and the Keychain if not.
    ///
    /// New keys get `biometricPolicy`. Keys that already exist keep their own policy.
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
