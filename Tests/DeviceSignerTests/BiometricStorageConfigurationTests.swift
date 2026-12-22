//
//  BiometricStorageConfigurationTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import DeviceSigner
import Foundation
import Testing

@Suite("Biometric policy of the public storages")
struct BiometricStorageConfigurationTests {
    @Test func refusesAnInvalidSessionInEachPublicStorage() async {
        let policy = BiometricPolicy.session(biometricExpirationTime: 301)
        let defaultStorage: any DeviceSignerKeyStorage = .default(biometricPolicy: policy)
        let storages: [any DeviceSignerKeyStorage] = [
            defaultStorage,
            SecureEnclaveKeyStorage(biometricPolicy: policy),
            KeychainKeyStorage(biometricPolicy: policy)
        ]

        for storage in storages {
            await #expect(throws: DeviceSignerError.invalidBiometricPolicy) {
                try await storage.generateKey(address: nil)
            }
            await #expect(throws: DeviceSignerError.invalidBiometricPolicy) {
                try await storage.generateKey(address: nil, allowing: [.p256])
            }
        }
    }
}
