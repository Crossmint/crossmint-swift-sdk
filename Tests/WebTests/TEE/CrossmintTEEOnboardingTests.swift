//
//  CrossmintTEEOnboardingTests.swift
//  CrossmintSDK
//
//  Created by Tomas Martins on 25/09/26.
//

import CrossmintAuth
import CrossmintCommonTypes
import Foundation
import Testing
import TestsUtils
@testable import Web

@Suite("CrossmintTEE Onboarding", .tags(.unit))
@MainActor
struct CrossmintTEEOnboardingTests {
    @Test(arguments: [
        (SignerIdentity.email("test@example.com"), "email:test@example.com", nil),
        (SignerIdentity.phone("+15551234567", channel: .whatsapp), "phone:+15551234567", OTPDeliveryChannel.whatsapp)
    ])
    func onboardsNewDeviceThenSigns(
        identity: SignerIdentity,
        expectedAuthId: String,
        expectedChannel: OTPDeliveryChannel?
    ) async throws {
        let fixture = TEETestFixture(identity: identity)
        await fixture.setupAuthentication()
        try await fixture.setupHandshake()

        fixture.configureNewDevice()
        fixture.configureOnboardingFlow()
        fixture.configureSignResponse(signature: "0xsignature456")

        let transaction = SignerFrameMessages.createTestTransaction()
        let signTask = Task {
            try await fixture.signTransaction(transaction: transaction)
        }

        await fixture.waitForOTPRequired()
        fixture.tee.provideOTP("123456")

        let signature = try await signTask.value
        #expect(signature == "0xsignature456")
        #expect(fixture.tee.isOTPRequired == false)

        try fixture.verifyOnboardingRequests(authId: expectedAuthId, channel: expectedChannel, otp: "123456")
        try fixture.verifySignRequest(expectedTransaction: transaction)
    }

    @Test func signsWithoutWaitingForAnOTPWhenStartReturnsReady() async throws {
        let fixture = TEETestFixture()
        await fixture.setupAuthentication()
        try await fixture.setupHandshake()
        fixture.configureNewDevice()
        let ready = StartOnboardingResponse(
            event: StartOnboardingResponse.messageType,
            data: .init(status: .success, signerStatus: .ready, error: nil)
        )
        fixture.webProxy.configureResponse(for: StartOnboardingResponse.self, response: ready)
        fixture.configureSignResponse(signature: "0x1234")

        let cancelPrompt = cancelUnexpectedPrompt(in: fixture)
        defer { cancelPrompt.cancel() }
        let transaction = SignerFrameMessages.createTestTransaction()
        let signature = try await fixture.signTransaction(transaction: transaction)

        #expect(signature == "0x1234")
        #expect(fixture.webProxy.completeOnboardingRequestCount == 0)
        try fixture.verifySignRequest(expectedTransaction: transaction)
    }

    @Test func stopsBeforeSigningWhenTheFrameRejectsCompletion() async throws {
        let fixture = TEETestFixture()
        await fixture.setupAuthentication()
        try await fixture.setupHandshake()
        fixture.configureNewDevice()
        fixture.configureOnboardingFlow()
        fixture.configureSignResponse(signature: "unexpected")
        let rejection = SignerFrameMessages.createCompleteOnboardingResponse(status: .error)
        fixture.webProxy.configureResponse(for: CompleteOnboardingResponse.self, response: rejection)

        let signTask = Task {
            try await fixture.signTransaction(transaction: SignerFrameMessages.createTestTransaction())
        }
        await fixture.waitForOTPRequired()
        fixture.tee.provideOTP("123456")

        let cancelPrompt = cancelUnexpectedPrompt(in: fixture)
        defer { cancelPrompt.cancel() }
        await #expect(throws: CrossmintTEE.Error.generic("Failed to complete onboarding")) {
            _ = try await signTask.value
        }
        #expect(fixture.webProxy.lastSentMessage(ofType: NonCustodialSignRequest.self) == nil)
        #expect(fixture.webProxy.completeOnboardingRequestCount == 1)
    }

    @Test func failsWithUserCancelledWhenOTPIsCancelled() async throws {
        let fixture = TEETestFixture()
        await fixture.setupAuthentication()
        try await fixture.setupHandshake()

        fixture.configureNewDevice()
        fixture.configureOnboardingFlow()

        let signTask = Task {
            try await fixture.signTransaction(transaction: SignerFrameMessages.createTestTransaction())
        }

        await fixture.waitForOTPRequired()
        fixture.tee.cancelOTP()

        await #expect(throws: CrossmintTEE.Error.userCancelled) {
            _ = try await signTask.value
        }
        #expect(fixture.tee.isOTPRequired == false)
    }

    @Test func reonboardsWithFreshOTPWhenFrameReloadsMidOnboarding() async throws {
        let fixture = TEETestFixture()
        await fixture.setupAuthentication()
        try await fixture.setupHandshake()

        fixture.configureNewDevice()
        let startOnboardingResponse = SignerFrameMessages.createStartOnboardingResponse()
        fixture.webProxy.configureResponse(for: StartOnboardingResponse.self, response: startOnboardingResponse)
        fixture.configureSignResponse(signature: "0xsignature_reonboard")

        let signTask = Task {
            try await fixture.signTransaction(transaction: SignerFrameMessages.createTestTransaction())
        }

        await fixture.waitForOTPRequired()
        fixture.tee.provideOTP("stale-otp")

        await fixture.waitForOTPRequired()
        let completeOnboardingResponse = SignerFrameMessages.createCompleteOnboardingResponse()
        fixture.webProxy.configureResponse(
            for: CompleteOnboardingResponse.self,
            response: completeOnboardingResponse
        )
        fixture.tee.provideOTP("fresh-otp")

        let signature = try await signTask.value
        #expect(signature == "0xsignature_reonboard")
        #expect(fixture.tee.isOTPRequired == false)
        #expect(fixture.webProxy.completeOnboardingRequestCount == 2)
    }

    @Test func onboardsQueuedRequestWithItsOwnIdentity() async throws {
        let fixture = TEETestFixture(identity: .phone("+15551234567", channel: .whatsapp))
        await fixture.setupAuthentication()

        let handshakeResponse = SignerFrameMessages.createHandshakeResponse(verificationId: "test123")
        fixture.webProxy.configureResponse(for: HandshakeResponse.self, response: handshakeResponse)
        fixture.configureNewDevice()
        fixture.configureOnboardingFlow()
        fixture.configureSignResponse(signature: "0xsignature456")

        let signTask = Task {
            try await fixture.signTransaction(transaction: SignerFrameMessages.createTestTransaction())
        }

        await fixture.waitForOTPRequired()
        fixture.tee.provideOTP("123456")
        _ = try await signTask.value

        try fixture.verifyOnboardingRequests(authId: "phone:+15551234567", channel: .whatsapp, otp: "123456")
    }

    // A regression that waits for an unsent code must fail without hanging the test.
    private func cancelUnexpectedPrompt(in fixture: TEETestFixture) -> Task<Void, Never> {
        Task {
            await fixture.waitForOTPRequired()
            if !Task.isCancelled {
                fixture.tee.cancelOTP()
            }
        }
    }
}
