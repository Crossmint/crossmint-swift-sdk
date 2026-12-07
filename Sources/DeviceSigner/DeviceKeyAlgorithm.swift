//
//  DeviceKeyAlgorithm.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 07/12/26.
//

package enum DeviceKeyAlgorithm: String, Sendable, Hashable, CaseIterable {
    case p256
    case mlDSA65

    package var publicKeyByteCount: Int {
        switch self {
        case .p256: 65
        case .mlDSA65: 1952
        }
    }

    package init?(publicKeyByteCount: Int) {
        guard let algorithm = Self.allCases.first(where: { $0.publicKeyByteCount == publicKeyByteCount }) else {
            return nil
        }
        self = algorithm
    }
}
