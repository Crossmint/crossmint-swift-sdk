import CryptoKit
import DeviceSigner
import Foundation

final class MockDeviceSignerKeyStorage: DeviceKeyListing, @unchecked Sendable {
    static let ML_DSA_ALGORITHMS: [DeviceKeyAlgorithm] = [.mlDSA65, .mlDSA87]

    static func mlDSAPublicKey(_ algorithm: DeviceKeyAlgorithm) -> Data {
        Data((0..<algorithm.publicKeyByteCount).map { UInt8($0 % 251) })
    }

    static func mlDSASignature(_ algorithm: DeviceKeyAlgorithm) -> Data {
        let byteCount = algorithm == .mlDSA65 ? 3309 : 4627
        return Data((0..<byteCount).map { UInt8($0 % 241) })
    }

    static func mlDSALocator(_ algorithm: DeviceKeyAlgorithm) -> String {
        "device:" + Data(SHA256.hash(data: mlDSAPublicKey(algorithm))).base64EncodedString()
    }

    let deviceName = "Test Device"
    private(set) var keysByAddress: [String: String] = [:]
    private(set) var pendingKeys: Set<String> = []
    var savedLocatorsByAddress: [String: String] = [:]
    var saveSignerLocatorError: DeviceSignerError?
    private(set) var deleteKeyCallCount = 0
    private(set) var deletePendingKeyCallCount = 0
    var generateKeyError: DeviceSignerError?
    var mapAddressToKeyError: DeviceSignerError?
    var signMessageError: DeviceSignerError?
    var supportedMLDSAAlgorithms: Set<DeviceKeyAlgorithm> = []
    private(set) var lastSignedMessage: String?

    func isAvailable() -> Bool { true }

    func generateKey(address: String?) async throws(DeviceSignerError) -> String {
        if let generateKeyError {
            throw generateKeyError
        }
        var rawKey = Data([0x04])
        rawKey.append(Data((0..<64).map { UInt8($0) }))
        let publicKeyBase64 = rawKey.base64EncodedString()
        if let address {
            keysByAddress[address] = publicKeyBase64
        } else {
            pendingKeys.insert(publicKeyBase64)
        }
        return publicKeyBase64
    }

    func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError) {
        if let mapAddressToKeyError {
            throw mapAddressToKeyError
        }
        pendingKeys.remove(publicKeyBase64)
        keysByAddress[address] = publicKeyBase64
    }

    func getKey(address: String) async -> String? {
        keysByAddress[address]
    }

    func signMessage(
        address: String,
        message: String
    ) async throws(DeviceSignerError) -> (r: String, s: String) {
        if let signMessageError {
            throw signMessageError
        }
        return ("0xr", "0xs")
    }

    func deleteKey(address: String) async throws(DeviceSignerError) {
        deleteKeyCallCount += 1
        keysByAddress[address] = nil
    }

    func saveSignerLocator(_ locator: String, address: String) async throws(DeviceSignerError) {
        if let saveSignerLocatorError {
            throw saveSignerLocatorError
        }
        savedLocatorsByAddress[address] = locator
    }

    func savedSignerLocator(address: String) async -> String? {
        savedLocatorsByAddress[address]
    }

    func deletePendingKey(publicKeyBase64: String) async throws(DeviceSignerError) {
        deletePendingKeyCallCount += 1
        pendingKeys.remove(publicKeyBase64)
    }

    func hasKey(publicKeyBase64: String) -> Bool {
        pendingKeys.contains(publicKeyBase64) || keysByAddress.values.contains(publicKeyBase64)
    }

    func generateKey(
        address: String?,
        allowing algorithms: [DeviceKeyAlgorithm]
    ) async throws(DeviceSignerError) -> DeviceKey {
        guard let algorithm = algorithms.first(where: { $0 == .p256 || supportedMLDSAAlgorithms.contains($0) }) else {
            throw .keyGenerationFailed
        }
        guard algorithm != .p256 else {
            return DeviceKey(publicKeyBase64: try await generateKey(address: address), algorithm: .p256)
        }
        if let generateKeyError {
            throw generateKeyError
        }
        let publicKeyBase64 = Self.mlDSAPublicKey(algorithm).base64EncodedString()
        if let address {
            keysByAddress[address] = publicKeyBase64
        } else {
            pendingKeys.insert(publicKeyBase64)
        }
        return DeviceKey(publicKeyBase64: publicKeyBase64, algorithm: algorithm)
    }

    func sign(message: String, address: String) async throws(DeviceSignerError) -> DeviceKeySignature {
        lastSignedMessage = message
        if let signMessageError {
            throw signMessageError
        }
        guard let algorithm = Self.ML_DSA_ALGORITHMS.first(where: {
            keysByAddress[address] == Self.mlDSAPublicKey($0).base64EncodedString()
        }) else {
            return DeviceKeySignature(base64: Data(repeating: 1, count: 64).base64EncodedString(), algorithm: .p256)
        }
        return DeviceKeySignature(base64: Self.mlDSASignature(algorithm).base64EncodedString(), algorithm: algorithm)
    }

    func publicKeys() -> [String] {
        Array(pendingKeys) + Array(keysByAddress.values)
    }
}
