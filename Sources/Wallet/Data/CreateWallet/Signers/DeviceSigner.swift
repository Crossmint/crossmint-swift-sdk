//
//  DeviceSigner.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 04/09/26.
//

import DeviceSigner
import Foundation
import Utils

struct DeviceSigner: ApprovalSigner {
    let storage: any DeviceSignerKeyStorage
    let address: String

    var locator: SignerLocator? {
        get async { await validatedPublicKey()?.locator }
    }

    func initialize(_ service: SmartWalletService?) async throws(SignerError) {}

    func approvals(for message: String) async throws(SignerError) -> [SignRequestApi.Approval] {
        guard let publicKey = await validatedPublicKey() else { throw .device(.keyNotFound) }
        switch publicKey.algorithm {
        case .p256:
            return [try await p256Approval(signer: publicKey.locator.value, message: message)]
        case .mlDSA65, .mlDSA87:
            return [try await mlDSAApproval(for: publicKey, message: message)]
        }
    }

    private func p256Approval(signer: String, message: String) async throws(SignerError) -> SignRequestApi.Approval {
        do {
            let (r, s) = try await storage.signMessage(address: address, message: message)
            return .device(signer: signer, signature: .init(r: r, s: s))
        } catch {
            throw .device(error)
        }
    }

    private func mlDSAApproval(
        for publicKey: DevicePublicKey,
        message: String
    ) async throws(SignerError) -> SignRequestApi.Approval {
        let payload = try mlDSAPayload(from: message)
        let signature: DeviceKeySignature
        do {
            signature = try await storage.sign(message: payload.base64EncodedString(), address: address)
        } catch {
            throw .device(error)
        }
        guard signature.algorithm == publicKey.algorithm, let bytes = Data(base64Encoded: signature.base64) else {
            throw .signingFailed
        }
        return .keypair(signer: publicKey.locator.value, signature: bytes.toHexString(withPrefix: true))
    }

    private func mlDSAPayload(from message: String) throws(SignerError) -> Data {
        let hexDigits = message.dropFirst(2)
        let isHex = message.hasPrefix("0x") && !hexDigits.isEmpty && hexDigits.count.isMultiple(of: 2)
            && hexDigits.allSatisfy { $0.isASCII && $0.isHexDigit }
        let payload = isHex ? Data(hex: message) : Data(base64Encoded: message)
        guard let payload, payload.count == 32 else { throw .invalidMessage }
        return payload
    }

    private func validatedPublicKey() async -> DevicePublicKey? {
        guard let publicKeyBase64 = await storage.getKey(address: address) else { return nil }
        return DevicePublicKey(publicKeyBase64: publicKeyBase64)
    }
}

extension DeviceSignerKeyStorage {
    func heldKey(listedIn locators: [SignerLocator]) -> (publicKeyBase64: String, locator: SignerLocator)? {
        var storedKeys: [SignerLocator: String]?
        for locator in locators {
            guard case .device(let identifier) = locator else { continue }
            if DevicePublicKey(publicKeyBase64: identifier) != nil {
                if hasKey(publicKeyBase64: identifier) { return (identifier, locator) }
                continue
            }
            let keys = storedKeys ?? storedKeysByLocator()
            storedKeys = keys
            if let publicKeyBase64 = keys[locator] { return (publicKeyBase64, locator) }
        }
        return nil
    }

    private func storedKeysByLocator() -> [SignerLocator: String] {
        let storedKeys = (self as? any DeviceKeyListing)?.publicKeys() ?? []
        var keysByLocator: [SignerLocator: String] = [:]
        for publicKeyBase64 in storedKeys {
            guard let locator = DevicePublicKey(publicKeyBase64: publicKeyBase64)?.locator else { continue }
            keysByLocator[locator] = keysByLocator[locator] ?? publicKeyBase64
        }
        return keysByLocator
    }
}
