//
//  DeviceSignerKeyStorageDefaultsTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 08/12/26.
//

import CryptoKit
import DeviceSigner
import Foundation
import Testing
import TestsUtils

private struct ThirdPartyKeyStorage: DeviceSignerKeyStorage {
    let key = P256.Signing.PrivateKey()
    var fixedComponents: (r: String, s: String)?

    var publicKeyBase64: String { key.publicKey.x963Representation.base64EncodedString() }

    func isAvailable() -> Bool { true }

    func generateKey(address: String?) async throws(DeviceSignerError) -> String { publicKeyBase64 }

    func mapAddressToKey(address: String, publicKeyBase64: String) async throws(DeviceSignerError) {}

    func getKey(address: String) async -> String? { publicKeyBase64 }

    func signMessage(address: String, message: String) async throws(DeviceSignerError) -> (r: String, s: String) {
        if let fixedComponents { return fixedComponents }
        guard let messageData = Data(base64Encoded: message),
              let signature = try? key.signature(for: messageData) else {
            throw DeviceSignerError.invalidMessage
        }
        let hex = signature.rawRepresentation.map { String(format: "%02x", $0) }.joined()
        return (r: "0x" + hex.prefix(64), s: "0x" + hex.suffix(64))
    }

    func deleteKey(address: String) async throws(DeviceSignerError) {}

    func deletePendingKey(publicKeyBase64: String) async throws(DeviceSignerError) {}

    func hasKey(publicKeyBase64: String) -> Bool { publicKeyBase64 == self.publicKeyBase64 }
}

@Suite("DeviceSignerKeyStorage defaults for a storage that implements only the P-256 methods")
struct DeviceSignerKeyStorageDefaultsTests {
    private let storage = ThirdPartyKeyStorage()
    private let address = UUID().uuidString

    @Test(arguments: [[DeviceKeyAlgorithm.p256], [.mlDSA65, .p256]])
    func createsAP256KeyWhenTheListAllowsP256(algorithms: [DeviceKeyAlgorithm]) async throws {
        let key = try await storage.generateKey(address: address, allowing: algorithms)

        #expect(key.algorithm == .p256)
        #expect(key.publicKeyBase64 == storage.publicKeyBase64)
    }

    @Test(arguments: [[DeviceKeyAlgorithm.mlDSA65], []])
    func reportsKeyGenerationFailedWhenTheListDoesNotAllowP256(algorithms: [DeviceKeyAlgorithm]) async {
        await #expect(throws: DeviceSignerError.keyGenerationFailed) {
            try await storage.generateKey(address: address, allowing: algorithms)
        }
    }

    @Test func savesNoSignerLocator() async throws {
        try await storage.saveSignerLocator("device:key", address: address)

        #expect(await storage.savedSignerLocator(address: address) == nil)
    }

    @Test func signsWithARawP256SignatureThatVerifies() async throws {
        let message = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()

        let signature = try await storage.sign(message: message, address: address)

        #expect(signature.algorithm == .p256)
        #expect(P256SignatureCheck.verifies(
            signatureBase64: signature.base64, publicKeyBase64: storage.publicKeyBase64, messageBase64: message
        ))
    }

    @Test(arguments: [
        ("0x01", "0x" + String(repeating: "ab", count: 32)),
        ("0x" + String(repeating: "zz", count: 32), "0x" + String(repeating: "ab", count: 32))
    ])
    func reportsSigningFailedWhenRAndSAreNot32BytesOfHex(r: String, s: String) async {
        var storage = ThirdPartyKeyStorage()
        storage.fixedComponents = (r: r, s: s)

        await #expect {
            try await storage.sign(message: Data("m".utf8).base64EncodedString(), address: address)
        } throws: { error in
            guard case .signingFailed(let operation, _) = error as? DeviceSignerError else { return false }
            return operation == "Signature encoding"
        }
    }
}
