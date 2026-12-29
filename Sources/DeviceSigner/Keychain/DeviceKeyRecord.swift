//
//  DeviceKeyRecord.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation

package struct DeviceKeyRecord: Sendable, Equatable {
    package struct Biometrics: Sendable, Equatable {
        package let publicKey: String
        package let sessionDuration: TimeInterval?
        package let enrollment: Data?

        package init(publicKey: String, sessionDuration: TimeInterval?, enrollment: Data?) {
            self.publicKey = publicKey
            self.sessionDuration = sessionDuration
            self.enrollment = enrollment
        }
    }

    package let algorithm: DeviceKeyAlgorithm
    package let biometrics: Biometrics?

    package init(algorithm: DeviceKeyAlgorithm, biometrics: Biometrics? = nil) {
        self.algorithm = algorithm
        self.biometrics = biometrics
    }

    package var policy: BiometricPolicy {
        guard let biometrics else { return .none }
        return biometrics.sessionDuration.map { .session(biometricExpirationTime: $0) } ?? .always
    }
}

extension DeviceKeyRecord {
    private struct StoredBiometricRecord: Codable {
        let algorithm: String
        let publicKey: String
        let sessionDuration: TimeInterval?
        let enrollment: Data?
    }

    package init?(genericAttribute: Data?) {
        guard let genericAttribute else {
            self.init(algorithm: .p256)
            return
        }
        let marker = String(bytes: genericAttribute, encoding: .utf8)
        if let algorithm = marker.flatMap(DeviceKeyAlgorithm.init(rawValue:)) {
            self.init(algorithm: algorithm)
            return
        }
        guard let stored = try? JSONDecoder().decode(StoredBiometricRecord.self, from: genericAttribute),
              let algorithm = DeviceKeyAlgorithm(rawValue: stored.algorithm) else {
            return nil
        }
        self.init(
            algorithm: algorithm,
            biometrics: Biometrics(
                publicKey: stored.publicKey,
                sessionDuration: stored.sessionDuration,
                enrollment: stored.enrollment
            )
        )
    }

    package var genericAttribute: Data? {
        get throws(DeviceSignerError) {
            guard let biometrics else {
                return algorithm == .p256 ? nil : Data(algorithm.rawValue.utf8)
            }
            let stored = StoredBiometricRecord(
                algorithm: algorithm.rawValue,
                publicKey: biometrics.publicKey,
                sessionDuration: biometrics.sessionDuration,
                enrollment: biometrics.enrollment
            )
            do {
                return try JSONEncoder().encode(stored)
            } catch {
                throw .keyGenerationFailed
            }
        }
    }
}
