//
//  DeviceKeyRecordTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import Testing
@testable import DeviceSigner

private let PROTECTED_RECORD_JSON =
    #"{"algorithm":"mlDSA65","publicKey":"BAAA","sessionDuration":60,"enrollment":"ZW5yb2xsbWVudA=="}"#

private let PROTECTED_RECORD = DeviceKeyRecord(
    algorithm: .mlDSA65,
    biometrics: .init(publicKey: "BAAA", sessionDuration: 60, enrollment: Data("enrollment".utf8))
)

@Suite("Device key record in the Keychain item")
struct DeviceKeyRecordTests {
    @Test func readsAnItemWithoutARecordAsAP256KeyWithoutBiometrics() {
        #expect(DeviceKeyRecord(genericAttribute: nil) == DeviceKeyRecord(algorithm: .p256))
    }

    @Test(arguments: [
        ("mlDSA65", DeviceKeyAlgorithm.mlDSA65),
        ("mlDSA87", .mlDSA87)
    ])
    func readsTheAlgorithmMarkerOfVersion170(marker: String, algorithm: DeviceKeyAlgorithm) {
        #expect(DeviceKeyRecord(genericAttribute: Data(marker.utf8)) == DeviceKeyRecord(algorithm: algorithm))
    }

    @Test(arguments: [
        (DeviceKeyAlgorithm.p256, nil),
        (.mlDSA65, "mlDSA65"),
        (.mlDSA87, "mlDSA87")
    ] as [(DeviceKeyAlgorithm, String?)])
    func writesAKeyWithoutBiometricsInTheFormatOfVersion170(algorithm: DeviceKeyAlgorithm, marker: String?) throws {
        let genericAttribute = try DeviceKeyRecord(algorithm: algorithm).genericAttribute

        #expect(genericAttribute == marker.map { Data($0.utf8) })
    }

    @Test func readsTheRecordOfAProtectedKey() {
        let record = DeviceKeyRecord(genericAttribute: Data(PROTECTED_RECORD_JSON.utf8))

        #expect(record == PROTECTED_RECORD)
    }

    @Test func writesTheRecordOfAProtectedKeyInTheStoredFormat() throws {
        let genericAttribute = try #require(try PROTECTED_RECORD.genericAttribute)

        let written = try #require(try JSONSerialization.jsonObject(with: genericAttribute) as? NSDictionary)
        let stored = try #require(
            try JSONSerialization.jsonObject(with: Data(PROTECTED_RECORD_JSON.utf8)) as? NSDictionary
        )
        #expect(written == stored)
    }

    @Test(arguments: [
        "{",
        "{}",
        "mlDSA44",
        #"{"algorithm":"rsa","publicKey":"BAAA"}"#
    ])
    func readsNothingFromAnUnreadableRecord(genericAttribute: String) {
        #expect(DeviceKeyRecord(genericAttribute: Data(genericAttribute.utf8)) == nil)
    }
}
