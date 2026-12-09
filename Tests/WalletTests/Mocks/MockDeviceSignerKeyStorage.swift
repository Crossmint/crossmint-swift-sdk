import DeviceSigner
import Foundation

final class MockDeviceSignerKeyStorage: DeviceKeyListing, @unchecked Sendable {
    static let ML_DSA_87_PUBLIC_KEY = Data((0..<2592).map { UInt8($0 % 251) })
    static let ML_DSA_87_SIGNATURE = Data((0..<4627).map { UInt8($0 % 241) })

    let deviceName = "Test Device"
    private(set) var keysByAddress: [String: String] = [:]
    private(set) var pendingKeys: Set<String> = []
    private(set) var deleteKeyCallCount = 0
    private(set) var deletePendingKeyCallCount = 0
    var generateKeyError: DeviceSignerError?
    var mapAddressToKeyError: DeviceSignerError?
    var signMessageError: DeviceSignerError?
    var supportsMLDSA87 = false
    private(set) var lastAllowedAlgorithms: [DeviceKeyAlgorithm]?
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
        lastAllowedAlgorithms = algorithms
        guard supportsMLDSA87, algorithms.contains(.mlDSA87) else {
            return DeviceKey(publicKeyBase64: try await generateKey(address: address), algorithm: .p256)
        }
        if let generateKeyError {
            throw generateKeyError
        }
        let publicKeyBase64 = Self.ML_DSA_87_PUBLIC_KEY.base64EncodedString()
        if let address {
            keysByAddress[address] = publicKeyBase64
        } else {
            pendingKeys.insert(publicKeyBase64)
        }
        return DeviceKey(publicKeyBase64: publicKeyBase64, algorithm: .mlDSA87)
    }

    func sign(message: String, address: String) async throws(DeviceSignerError) -> DeviceKeySignature {
        lastSignedMessage = message
        if let signMessageError {
            throw signMessageError
        }
        guard keysByAddress[address] == Self.ML_DSA_87_PUBLIC_KEY.base64EncodedString() else {
            return DeviceKeySignature(base64: Data(repeating: 1, count: 64).base64EncodedString(), algorithm: .p256)
        }
        return DeviceKeySignature(base64: Self.ML_DSA_87_SIGNATURE.base64EncodedString(), algorithm: .mlDSA87)
    }

    func publicKeys() -> [String] {
        Array(pendingKeys) + Array(keysByAddress.values)
    }
}
