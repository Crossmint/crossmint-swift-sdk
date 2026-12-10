import DeviceSigner
import Foundation
import Testing

@testable import Wallet

@Suite("Device Public Key", .tags(.unit))
struct DevicePublicKeyTests {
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
