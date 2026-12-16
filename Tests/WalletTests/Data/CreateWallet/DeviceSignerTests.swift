//
//  DeviceSignerTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 04/09/26.
//

import DeviceSigner
import Foundation
import Testing

@testable import Wallet

@Suite("Device Signer", .tags(.unit))
struct WalletDeviceSignerTests {
    private let address = "7ZN9rAofFVVP1WKqfKozsVWQYcDj2u9juYyRkrKUVR8Y"
    private let storage = MockDeviceSignerKeyStorage()
    private var signer: DeviceSigner { DeviceSigner(storage: storage, address: address) }

    @Test func returnsNilLocatorWithoutAKey() async {
        #expect(await signer.locator == nil)
    }

    @Test func returnsNilLocatorWhenTheStoredKeyIsNotUncompressedP256() async throws {
        try await storage.mapAddressToKey(
            address: address,
            publicKeyBase64: Data([0x02] + [UInt8](repeating: 1, count: 32)).base64EncodedString()
        )

        #expect(await signer.locator == nil)
    }

    @Test func throwsKeyNotFoundWithoutAKey() async {
        await #expect(throws: SignerError.device(.keyNotFound)) {
            try await signer.approvals(for: "bWVzc2FnZQ==")
        }
    }

    @Test(arguments: MockDeviceSignerKeyStorage.ML_DSA_ALGORITHMS, [
        Data(repeating: 0xab, count: 32).base64EncodedString(),
        "0x" + String(repeating: "ab", count: 32)
    ])
    func signsTheMLDSAPayloadAsIsAndSendsTheSignatureAsHex(
        algorithm: DeviceKeyAlgorithm,
        message: String
    ) async throws {
        storage.supportedMLDSAAlgorithms = [algorithm]
        _ = try await storage.generateKey(address: address, allowing: [algorithm])

        let approvals = try await signer.approvals(for: message)

        let signatureBytes = MockDeviceSignerKeyStorage.mlDSASignature(algorithm)
        let signature = "0x" + signatureBytes.map { String(format: "%02x", $0) }.joined()
        guard case let .keypair(locator, sentSignature)? = approvals.first else {
            Issue.record("expected a raw signature approval")
            return
        }
        #expect(approvals.count == 1)
        #expect(locator == MockDeviceSignerKeyStorage.mlDSALocator(algorithm))
        #expect(sentSignature == signature)
        #expect(storage.lastSignedMessage == Data(repeating: 0xab, count: 32).base64EncodedString())
    }

    @Test func signsABase64MLDSAMessageThatStartsWith0xAsBase64() async throws {
        storage.supportedMLDSAAlgorithms = [.mlDSA87]
        _ = try await storage.generateKey(address: address, allowing: [.mlDSA87])
        let message = "0x" + String(repeating: "A", count: 41) + "="

        _ = try await signer.approvals(for: message)

        #expect(storage.lastSignedMessage == message)
    }

    @Test(arguments: MockDeviceSignerKeyStorage.ML_DSA_ALGORITHMS)
    func rejectsAnMLDSAMessageThatIsNot32Bytes(algorithm: DeviceKeyAlgorithm) async throws {
        storage.supportedMLDSAAlgorithms = [algorithm]
        _ = try await storage.generateKey(address: address, allowing: [algorithm])

        await #expect(throws: SignerError.invalidMessage) {
            try await signer.approvals(for: Data(repeating: 0xab, count: 33).base64EncodedString())
        }
        #expect(storage.lastSignedMessage == nil)
    }
}
