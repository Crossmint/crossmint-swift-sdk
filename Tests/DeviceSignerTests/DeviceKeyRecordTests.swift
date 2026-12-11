//
//  DeviceKeyRecordTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 10/12/26.
//

import Foundation
import Testing
@testable import DeviceSigner

private let PROTECTED_RECORDS: [DeviceKeyRecord] = [
    DeviceKeyRecord(
        algorithm: .p256,
        biometrics: .init(publicKey: "BAAA", sessionDuration: nil, enrollment: Data("enrollment".utf8))
    ),
    DeviceKeyRecord(
        algorithm: .mlDSA87,
        biometrics: .init(publicKey: "AQID", sessionDuration: 3600, enrollment: nil)
    )
]

@Suite("Device key record in the Keychain item")
struct DeviceKeyRecordTests {
    @Test func readsAnItemWithoutARecordAsAP256KeyWithoutBiometrics() {
        #expect(DeviceKeyRecord(genericAttribute: nil) == DeviceKeyRecord(algorithm: .p256))
    }

    @Test(arguments: DeviceKeyAlgorithm.allCases)
    func readsTheAlgorithmMarkerOfVersion170(algorithm: DeviceKeyAlgorithm) {
        let marker = Data(algorithm.rawValue.utf8)

        #expect(DeviceKeyRecord(genericAttribute: marker) == DeviceKeyRecord(algorithm: algorithm))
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
        let json = #"{"algorithm":"mlDSA65","publicKey":"BAAA","sessionDuration":60,"enrollment":"ZW5yb2xsbWVudA=="}"#

        let record = DeviceKeyRecord(genericAttribute: Data(json.utf8))

        #expect(record == DeviceKeyRecord(
            algorithm: .mlDSA65,
            biometrics: .init(publicKey: "BAAA", sessionDuration: 60, enrollment: Data("enrollment".utf8))
        ))
    }

    @Test(arguments: PROTECTED_RECORDS)
    func readsBackTheRecordItWritesForAProtectedKey(record: DeviceKeyRecord) throws {
        let genericAttribute = try record.genericAttribute

        #expect(DeviceKeyRecord(genericAttribute: genericAttribute) == record)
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
