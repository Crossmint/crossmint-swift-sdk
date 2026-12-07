//
//  MultiAlgorithmDeviceKeyStorage.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

package protocol MultiAlgorithmDeviceKeyStorage: DeviceSignerKeyStorage {
    func generateKey(address: String?, algorithms: [DeviceKeyAlgorithm]) async throws(DeviceSignerError) -> String
    func signature(for message: String, address: String) async throws(DeviceSignerError) -> String
    func publicKeys() async -> [String]
}
