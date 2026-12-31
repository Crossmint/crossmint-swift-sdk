//
//  ApiTimestamp.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 30/12/26.
//

import Foundation

struct ApiTimestamp: Decodable {
    let date: Date

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let milliseconds = try? container.decode(Double.self) {
            date = Date(timeIntervalSince1970: milliseconds / 1000)
        } else {
            date = try container.decode(Date.self)
        }
    }
}
