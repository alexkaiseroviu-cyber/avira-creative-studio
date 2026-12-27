import Foundation
import XCTest
@testable import AVIRAStudioCore

private final class FakeSecureStorage: AVIRASecureStorage {
    var values: [String: String] = [:]
    var failWrites = false

    func get(_ key: String) -> String? { values[key] }

    func set(_ key: String, value: String) throws {
        if failWrites {
            throw NSError(domain: "AVIRAOAuthTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "write failed"])
        }
        values[key] = value
    }

    func delete(_ key: String) throws { values.removeValue(forKey: key) }
}

private final class FakeExchanger: AVIRAOAuthExchanging {
    var tokens: AVIRAOAuthTokens?
    var error: (any Error)?
    private(set) var callCount = 0
    private(set) var lastCode: String?
    private(set) var lastState: String?

    func exchangeOAuthCode(code: String, state: String) async throws -> AVIRAOAuthTokens {
        callCount += 1
        lastCode = code
        lastState = state
        if let error { throw error }
        guard let tokens else { throw AVIRAOAuthError.invalidResponse }
        return tokens
    }
}

final class AVIRAOAuthSessionManagerTests: XCTestCase {

    private func callbackURL(_ query: String) -> URL {
        URL(string: "manus109812631863021://oauth/callback?\(query)")!
    }

    private func makeManager(
        storage: FakeSecureStorage,
        exchanger: FakeExchanger
    ) -> AVIRAOAuthSessionManager {
        AVIRAOAuthSessionManager(storage: storage, exchanger: exchanger)
    }

    private let sampleUser = AVIRAOAuthUser(
        id: 7,
        openId: "open-1",
        name: "Ada",
        email: "ada@example.com",
        loginMethod: "google",
        lastSignedIn: Date(timeIntervalSince1970: 1_797_832_535)
    )

    // MARK: - Successful exchange

    func testCodeExchangeStoresTokenAndUser() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        exchanger.tokens = AVIRAOAuthTokens(sessionToken: "session-abc", user: sampleUser)
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("code=auth-code&state=auth-state"))

        XCTAssertEqual(outcome, .authenticated(user: sampleUser))
        XCTAssertEqual(exchanger.callCount, 1)
        XCTAssertEqual(exchanger.lastCode, "auth-code")
        XCTAssertEqual(exchanger.lastState, "auth-state")
        XCTAssertEqual(storage.values[AVIRAOAuthContract.sessionTokenKey], "session-abc")
        let storedUserJSON = storage.values[AVIRAOAuthContract.userInfoKey]
        XCTAssertNotNil(storedUserJSON)
        let decoded = try? JSONDecoder().decode(
            AVIRAOAuthUser.self,
            from: Data(storedUserJSON!.utf8)
        )
        XCTAssertEqual(decoded?.openId, "open-1")
        let state = await manager.currentState
        guard case .signedIn(let user) = state else {
            return XCTFail("Expected signedIn state")
        }
        XCTAssertEqual(user?.openId, "open-1")
    }

    func testDirectSessionTokenCallbackSkipsExchange() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("sessionToken=direct-token"))

        XCTAssertEqual(outcome, .authenticated(user: nil))
        XCTAssertEqual(exchanger.callCount, 0)
        XCTAssertEqual(storage.values[AVIRAOAuthContract.sessionTokenKey], "direct-token")
    }

    // MARK: - Duplicate delivery

    func testDuplicateCallbackDeliveryIsIgnored() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        exchanger.tokens = AVIRAOAuthTokens(sessionToken: "session-abc")
        let manager = makeManager(storage: storage, exchanger: exchanger)
        let url = callbackURL("code=auth-code&state=auth-state")

        let first = await manager.handleCallback(url: url)
        let second = await manager.handleCallback(url: url)

        XCTAssertEqual(first, .authenticated(user: nil))
        XCTAssertEqual(second, .ignoredDuplicate)
        XCTAssertEqual(exchanger.callCount, 1)
    }

    func testNewCallbackAfterSuccessIsProcessed() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        exchanger.tokens = AVIRAOAuthTokens(sessionToken: "session-abc")
        let manager = makeManager(storage: storage, exchanger: exchanger)

        _ = await manager.handleCallback(url: callbackURL("code=first&state=one"))
        let outcome = await manager.handleCallback(url: callbackURL("code=second&state=two"))

        XCTAssertEqual(outcome, .authenticated(user: nil))
        XCTAssertEqual(exchanger.callCount, 2)
        XCTAssertEqual(exchanger.lastCode, "second")
    }

    func testNonOAuthDeepLinkIsIgnored() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(
            url: URL(string: "manus109812631863021://photo-edit")!
        )

        XCTAssertEqual(outcome, .ignoredNotOAuthCallback)
        XCTAssertEqual(exchanger.callCount, 0)
        XCTAssertEqual(storage.values, [:])
    }

    // MARK: - Failures and cancellation

    func testProviderErrorDoesNotStoreToken() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("error=server_error"))

        XCTAssertEqual(outcome, .failed(message: "server_error"))
        XCTAssertEqual(storage.values, [:])
        XCTAssertEqual(exchanger.callCount, 0)
        let state = await manager.currentState
        XCTAssertEqual(state, .failed(message: "server_error"))
    }

    func testMalformedCallbackDoesNotExchange() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("code=only-code"))

        XCTAssertEqual(outcome, .failed(message: "Missing code or state parameter"))
        XCTAssertEqual(exchanger.callCount, 0)
        XCTAssertEqual(storage.values, [:])
    }

    func testExchangeFailureSurfacesBackendMessage() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        exchanger.error = AVIRAOAuthError.exchangeFailed(message: "OAuth mobile exchange failed")
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("code=auth-code&state=auth-state"))

        XCTAssertEqual(outcome, .failed(message: "OAuth mobile exchange failed"))
        XCTAssertEqual(storage.values, [:])
    }

    func testSecureStorageFailureSurfacesError() async {
        let storage = FakeSecureStorage()
        storage.failWrites = true
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("sessionToken=direct-token"))

        guard case .failed = outcome else {
            return XCTFail("Expected failed outcome, got \(outcome)")
        }
        let state = await manager.currentState
        guard case .failed = state else {
            return XCTFail("Expected failed state, got \(state)")
        }
    }

    func testCancellationLeavesExistingSessionUntouched() async {
        let storage = FakeSecureStorage()
        storage.values[AVIRAOAuthContract.sessionTokenKey] = "existing-token"
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("error=access_denied"))

        XCTAssertEqual(outcome, .cancelled)
        XCTAssertEqual(storage.values[AVIRAOAuthContract.sessionTokenKey], "existing-token")
        let state = await manager.currentState
        guard case .signedIn = state else {
            return XCTFail("Expected the existing session to remain signed in")
        }
    }

    func testFailedCallbackPreservesStoredSession() async {
        let storage = FakeSecureStorage()
        storage.values[AVIRAOAuthContract.sessionTokenKey] = "existing-token"
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let outcome = await manager.handleCallback(url: callbackURL("error=server_error"))

        XCTAssertEqual(outcome, .failed(message: "server_error"))
        XCTAssertEqual(storage.values[AVIRAOAuthContract.sessionTokenKey], "existing-token")
        // A relaunched app restores the still-valid stored session.
        let relaunched = makeManager(storage: storage, exchanger: exchanger)
        let restoredState = await relaunched.currentState
        guard case .signedIn = restoredState else {
            return XCTFail("Expected stored session to survive a failed callback")
        }
    }

    // MARK: - Lifecycle restoration

    func testColdStartRestoresSessionFromSecureStorage() async {
        let storage = FakeSecureStorage()
        storage.values[AVIRAOAuthContract.sessionTokenKey] = "persisted-token"
        storage.values[AVIRAOAuthContract.userInfoKey] = String(
            decoding: try! JSONEncoder().encode(sampleUser),
            as: UTF8.self
        )
        let exchanger = FakeExchanger()

        let manager = makeManager(storage: storage, exchanger: exchanger)

        let state = await manager.currentState
        guard case .signedIn(let user) = state else {
            return XCTFail("Expected signedIn state after restore")
        }
        XCTAssertEqual(user?.openId, "open-1")
        let token = await manager.sessionToken
        XCTAssertEqual(token, "persisted-token")
        let currentUser = await manager.currentUser
        XCTAssertEqual(currentUser?.openId, "open-1")
    }

    func testColdStartWithoutSessionIsSignedOut() async {
        let manager = makeManager(storage: FakeSecureStorage(), exchanger: FakeExchanger())
        let state = await manager.currentState
        XCTAssertEqual(state, .signedOut)
        let token = await manager.sessionToken
        XCTAssertNil(token)
    }

    func testSignOutClearsSecureStorage() async {
        let storage = FakeSecureStorage()
        storage.values[AVIRAOAuthContract.sessionTokenKey] = "persisted-token"
        storage.values[AVIRAOAuthContract.userInfoKey] = "{}"
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        await manager.signOut()

        XCTAssertEqual(storage.values, [:])
        let state = await manager.currentState
        XCTAssertEqual(state, .signedOut)
        let relaunched = makeManager(storage: storage, exchanger: exchanger)
        let restoredState = await relaunched.currentState
        XCTAssertEqual(restoredState, .signedOut)
    }

    // MARK: - Navigation after authentication

    func testNavigationRequestIsConsumedOnceAfterSuccess() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        exchanger.tokens = AVIRAOAuthTokens(sessionToken: "session-abc")
        let manager = makeManager(storage: storage, exchanger: exchanger)

        let initial = await manager.consumeNavigationRequest()
        XCTAssertFalse(initial)
        _ = await manager.handleCallback(url: callbackURL("code=auth-code&state=auth-state"))
        let first = await manager.consumeNavigationRequest()
        XCTAssertTrue(first)
        let second = await manager.consumeNavigationRequest()
        XCTAssertFalse(second)
    }

    func testNoNavigationRequestAfterFailure() async {
        let storage = FakeSecureStorage()
        let exchanger = FakeExchanger()
        let manager = makeManager(storage: storage, exchanger: exchanger)

        _ = await manager.handleCallback(url: callbackURL("error=server_error"))

        let requested = await manager.consumeNavigationRequest()
        XCTAssertFalse(requested)
    }
}
