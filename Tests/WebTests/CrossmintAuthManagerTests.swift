import Foundation
import Testing
@testable import CrossmintAuth

@Suite("AuthManager", .tags(.unit))
struct CrossmintAuthManagerTests {
    private let authManager = CrossmintAuthManager(
        authService: MockAuthService(),
        secureStorage: MockSecureStorage()
    )

    @Test func rejectsEmptyOtpCode() async {
        await #expect(throws: AuthManagerError.invalidInput("OTP code cannot be empty")) {
            _ = try await authManager.confirmEmailOtp(email: "user@example.com", code: "")
        }
    }

    @Test func rejectsWhitespaceOtpCode() async {
        await #expect(throws: AuthManagerError.invalidInput("OTP code cannot be empty")) {
            _ = try await authManager.confirmEmailOtp(email: "user@example.com", code: "   ")
        }
    }

    @Test(arguments: ["not-an-email", "", "user@", "@example.com"])
    func rejectsAnInvalidEmailBeforeCallingTheService(email: String) async {
        let authService = MockAuthService()
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: MockSecureStorage())

        await #expect(throws: AuthManagerError.invalidEmail) {
            try await authManager.sendEmailOtp(email: email)
        }
        #expect(authService.validateEmailCallCount == 0)
    }

    @Test func sendsOtpToValidEmail() async throws {
        try await authManager.sendEmailOtp(email: "user@example.com")
    }

    @Test func authenticatesWithValidOtpCode() async throws {
        try await signIn(authManager)

        #expect(await authManager.jwt == "test-jwt")
        #expect(await authManager.email == "user@example.com")
    }

    @Test func logoutSignsOutLocallyWhenTheServerLogoutFails() async throws {
        let authService = MockAuthService()
        authService.logoutError = .generic("offline")
        let storage = MockSecureStorage()
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)
        try await signIn(authManager)

        await #expect(throws: AuthManagerError.self) {
            _ = try await authManager.logout()
        }

        #expect(await authManager.jwt == nil)
        #expect(try await relaunchStatus(authService: authService, storage: storage) == .nonAuthenticated)
    }

    @Test func logoutRevokesAndClearsAStoredSessionThatWasNotRestored() async throws {
        let authService = MockAuthService()
        let storage = MockSecureStorage(oneTimeSecret: "stored-secret")
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)

        _ = try await authManager.logout()

        #expect(authService.logoutLastRequest?.refresh == "stored-secret")
        #expect(try await relaunchStatus(authService: authService, storage: storage) == .nonAuthenticated)
    }

    @Test func resetSignsOutAndClearsTheSavedSession() async throws {
        let authService = MockAuthService()
        let storage = MockSecureStorage()
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)
        try await signIn(authManager)

        _ = await authManager.reset()

        #expect(await authManager.jwt == nil)
        #expect(try await relaunchStatus(authService: authService, storage: storage) == .nonAuthenticated)
    }

    @Test func logoutDuringSessionRestoreKeepsTheUserSignedOut() async throws {
        let gate = SuspensionGate()
        let authService = MockAuthService()
        authService.refreshJWTGate = gate
        let storage = MockSecureStorage(oneTimeSecret: "stored-secret")
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)
        let restore = Task { try? await authManager.authenticationStatus }
        await gate.waitUntilArrived()

        _ = try await authManager.logout()
        gate.release()
        _ = await restore.value

        #expect(await authManager.jwt == nil)
        #expect(try await authManager.authenticationStatus == .nonAuthenticated)
        #expect(try await relaunchStatus(authService: authService, storage: storage) == .nonAuthenticated)
    }

    @Test func logoutWhileASessionIsBeingSavedLeavesNothingToRestore() async throws {
        let gate = SuspensionGate()
        let authService = MockAuthService()
        let storage = MockSecureStorage()
        storage.storeJWTGate = gate
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)
        let pendingSignIn = Task { try? await signIn(authManager) }
        await gate.waitUntilArrived()

        _ = try await authManager.logout()
        gate.release()
        _ = await pendingSignIn.value

        #expect(await authManager.jwt == nil)
        #expect(try await relaunchStatus(authService: authService, storage: storage) == .nonAuthenticated)
    }

    @Test func newSignInDuringAnOldSessionSaveKeepsTheNewSession() async throws {
        let gate = SuspensionGate()
        let authService = MockAuthService()
        let storage = MockSecureStorage()
        storage.storeJWTGate = gate
        let authManager = CrossmintAuthManager(authService: authService, secureStorage: storage)
        let oldSignIn = Task { try? await signIn(authManager) }
        await gate.waitUntilArrived()
        _ = try await authManager.logout()

        authService.refreshJWTResponse = RefreshJWTResponse(
            jwt: "new-jwt",
            refresh: .init(secret: "new-secret", expiresAt: Date().addingTimeInterval(3600)),
            user: .init(id: "new-id", email: "new@example.com")
        )
        try await authManager.sendEmailOtp(email: "new@example.com")
        _ = try await authManager.confirmEmailOtp(email: "new@example.com", code: "123456")
        gate.release()
        _ = await oldSignIn.value

        #expect(await authManager.jwt == "new-jwt")
        #expect(try await storage.getOneTimeSecret() == "new-secret")
    }

    private func signIn(_ authManager: CrossmintAuthManager) async throws {
        try await authManager.sendEmailOtp(email: "user@example.com")
        _ = try await authManager.confirmEmailOtp(email: "user@example.com", code: "123456")
    }

    private func relaunchStatus(
        authService: MockAuthService,
        storage: MockSecureStorage
    ) async throws -> AuthenticationStatus {
        try await CrossmintAuthManager(authService: authService, secureStorage: storage).authenticationStatus
    }
}
