import DeviceSigner
import Foundation
import Testing

@testable import Wallet

@Suite("Device Public Key", .tags(.unit))
struct DevicePublicKeyTests {
    @Test
    func splitsUncompressedKeyIntoHexCoordinates() throws {
        let rawKey = Data([0x04]) + Data((0..<64).map { UInt8($0) })

        let publicKey = try #require(DevicePublicKey(publicKeyBase64: rawKey.base64EncodedString()))

        #expect(publicKey.x == "0x000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
        #expect(publicKey.y == "0x202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f")
    }

    @Test
    func rejectsKeyWithoutUncompressedPrefix() {
        let rawKey = Data([0x02]) + Data(repeating: 0xab, count: 64)

        #expect(DevicePublicKey(publicKeyBase64: rawKey.base64EncodedString()) == nil)
    }

    @Test
    func rejectsKeyWithWrongLength() {
        let rawKey = Data([0x04]) + Data(repeating: 0xab, count: 32)

        #expect(DevicePublicKey(publicKeyBase64: rawKey.base64EncodedString()) == nil)
    }

    @Test
    func rejectsInvalidBase64() {
        #expect(DevicePublicKey(publicKeyBase64: "not base64!") == nil)
    }

    @Test(arguments: [DeviceKeyAlgorithm.mlDSA65, .mlDSA87])
    func sendsAnMLDSAKeyAsHexUnderPublicKey(algorithm: DeviceKeyAlgorithm) throws {
        let rawKey = Data((0..<algorithm.publicKeyByteCount).map { UInt8($0 % 251) })
        let publicKey = try #require(DevicePublicKey(publicKeyBase64: rawKey.base64EncodedString()))
        let entry = DelegatedSignerEntry(signer: .device(publicKey: publicKey, name: "Test Device"))

        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any]

        let signer = try #require(body?["signer"] as? [String: Any])
        #expect(signer["type"] as? String == "device")
        #expect(signer["name"] as? String == "Test Device")
        #expect(signer["publicKey"] as? String == "0x" + rawKey.map { String(format: "%02x", $0) }.joined())
    }
}
