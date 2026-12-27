import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAOAuthCallbackTests: XCTestCase {

    private func callbackURL(_ query: String) -> URL {
        URL(string: "manus109812631863021://oauth/callback?\(query)")!
    }

    // MARK: - Callback recognition

    func testOAuthCallbackURLIsRecognized() {
        let url = callbackURL("code=abc&state=xyz")
        XCTAssertTrue(AVIRAOAuthCallbackParser.isOAuthCallback(url))
    }

    func testOAuthCallbackAcceptsEmptyAndTrailingSlashPaths() {
        XCTAssertTrue(AVIRAOAuthCallbackParser.isOAuthCallback(
            URL(string: "manus109812631863021://oauth")!
        ))
        XCTAssertTrue(AVIRAOAuthCallbackParser.isOAuthCallback(
            URL(string: "manus109812631863021://oauth/callback/")!
        ))
    }

    func testOtherDeepLinksAreNotOAuthCallbacks() {
        for target in ["home", "projects", "create", "photo-edit", "wallpaper", "vectra"] {
            let url = URL(string: "manus109812631863021://\(target)")!
            XCTAssertFalse(AVIRAOAuthCallbackParser.isOAuthCallback(url), target)
            XCTAssertEqual(AVIRAOAuthCallbackParser.parse(url), .notOAuthCallback, target)
        }
    }

    func testForeignSchemeIsNotOAuthCallback() {
        let url = URL(string: "https://example.com/oauth/callback?code=abc&state=xyz")!
        XCTAssertFalse(AVIRAOAuthCallbackParser.isOAuthCallback(url))
        XCTAssertEqual(AVIRAOAuthCallbackParser.parse(url), .notOAuthCallback)
    }

    // MARK: - Valid callbacks

    func testValidCodeAndStateCallbackRequestsExchange() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("code=auth-code&state=auth-state"))
        XCTAssertEqual(
            result,
            .request(.exchangeCode(code: "auth-code", state: "auth-state"))
        )
    }

    func testSessionTokenCallbackStoresTokenWithoutUser() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("sessionToken=token-123"))
        XCTAssertEqual(
            result,
            .request(.storeSessionToken(token: "token-123", user: nil))
        )
    }

    func testSessionTokenCallbackDecodesBase64User() {
        let userJSON = #"{"id":7,"openId":"open-1","name":"Ada","email":"ada@example.com","loginMethod":"google","lastSignedIn":"2026-12-21T05:55:35.123Z"}"#
        let encoded = Data(userJSON.utf8).base64EncodedString()
        let result = AVIRAOAuthCallbackParser.parse(
            callbackURL("sessionToken=token-123&user=\(encoded)")
        )
        guard case .request(.storeSessionToken(let token, let user)) = result else {
            return XCTFail("Expected storeSessionToken, got \(result)")
        }
        XCTAssertEqual(token, "token-123")
        XCTAssertEqual(user?.id, 7)
        XCTAssertEqual(user?.openId, "open-1")
        XCTAssertEqual(user?.name, "Ada")
    }

    func testMalformedUserParameterKeepsSessionToken() {
        let result = AVIRAOAuthCallbackParser.parse(
            callbackURL("sessionToken=token-123&user=not-base64!!")
        )
        XCTAssertEqual(
            result,
            .request(.storeSessionToken(token: "token-123", user: nil))
        )
    }

    func testSessionTokenTakesPrecedenceOverErrorLikeReactNative() {
        let result = AVIRAOAuthCallbackParser.parse(
            callbackURL("error=access_denied&sessionToken=token-123")
        )
        XCTAssertEqual(
            result,
            .request(.storeSessionToken(token: "token-123", user: nil))
        )
    }

    // MARK: - Provider errors and cancellation

    func testProviderErrorCallbackSurfacesErrorCode() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("error=server_error"))
        XCTAssertEqual(result, .request(.providerError(message: "server_error")))
    }

    func testProviderErrorPrefersHumanReadableDescription() {
        let result = AVIRAOAuthCallbackParser.parse(
            callbackURL("error=server_error&error_description=Provider%20unavailable")
        )
        XCTAssertEqual(result, .request(.providerError(message: "Provider unavailable")))
    }

    func testAccessDeniedIsCancellation() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("error=access_denied"))
        XCTAssertEqual(result, .request(.cancelled))
    }

    // MARK: - Malformed callbacks

    func testMissingStateIsMalformed() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("code=auth-code"))
        XCTAssertEqual(
            result,
            .request(.malformed(reason: "Missing code or state parameter"))
        )
    }

    func testMissingCodeIsMalformed() {
        let result = AVIRAOAuthCallbackParser.parse(callbackURL("state=auth-state"))
        XCTAssertEqual(
            result,
            .request(.malformed(reason: "Missing code or state parameter"))
        )
    }

    func testCallbackWithoutParametersIsMalformed() {
        let result = AVIRAOAuthCallbackParser.parse(
            URL(string: "manus109812631863021://oauth/callback")!
        )
        XCTAssertEqual(
            result,
            .request(.malformed(reason: "Missing code or state parameter"))
        )
    }

    // MARK: - Login URL contract

    func testLoginURLMatchesReactNativeContract() {
        let configuration = AVIRAOAuthConfiguration(
            portalURL: "https://portal.example.com",
            appID: "avira-app",
            apiBaseURL: "https://api.example.com"
        )
        guard let loginURL = configuration.loginURL else {
            return XCTFail("Expected a login URL")
        }
        XCTAssertEqual(loginURL.scheme, "https")
        XCTAssertEqual(loginURL.host, "portal.example.com")
        XCTAssertEqual(loginURL.path, "/app-auth")
        let items = Dictionary(
            uniqueKeysWithValues: (URLComponents(url: loginURL, resolvingAgainstBaseURL: false)?
                .queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(items["appId"], "avira-app")
        XCTAssertEqual(items["redirectUri"], "manus109812631863021://oauth/callback")
        XCTAssertEqual(items["type"], "signIn")
        let expectedState = Data("manus109812631863021://oauth/callback".utf8).base64EncodedString()
        XCTAssertEqual(items["state"], expectedState)
    }

    func testLoginURLIsNilWhenConfigurationIsMissing() {
        XCTAssertNil(AVIRAOAuthConfiguration().loginURL)
        XCTAssertNil(AVIRAOAuthConfiguration(portalURL: "https://portal.example.com").loginURL)
        XCTAssertNil(AVIRAOAuthConfiguration(appID: "avira-app").loginURL)
    }

    func testAPIBaseStripsTrailingSlash() {
        XCTAssertEqual(
            AVIRAOAuthConfiguration(apiBaseURL: "https://api.example.com/").apiBase,
            "https://api.example.com"
        )
        XCTAssertNil(AVIRAOAuthConfiguration().apiBase)
    }

    // MARK: - User model compatibility

    func testUserDecodesServerResponseShape() {
        let json = #"{"id":null,"openId":"open-1","name":null,"email":"a@b.c","loginMethod":"google","lastSignedIn":"2026-12-21T05:55:35.123Z"}"#
        let user = try! JSONDecoder().decode(AVIRAOAuthUser.self, from: Data(json.utf8))
        XCTAssertNil(user.id)
        XCTAssertEqual(user.openId, "open-1")
        XCTAssertNil(user.name)
        XCTAssertEqual(user.loginMethod, "google")
        XCTAssertEqual(
            user.lastSignedIn.timeIntervalSince1970,
            Date(timeIntervalSince1970: 1_797_832_535.123).timeIntervalSince1970,
            accuracy: 0.001
        )
    }

    func testUserDecodesEpochDates() {
        let millis = try! JSONDecoder().decode(
            AVIRAOAuthUser.self,
            from: Data(#"{"lastSignedIn":1797832535123}"#.utf8)
        )
        XCTAssertEqual(millis.lastSignedIn.timeIntervalSince1970, 1_797_832_535.123, accuracy: 0.001)
        let seconds = try! JSONDecoder().decode(
            AVIRAOAuthUser.self,
            from: Data(#"{"lastSignedIn":1797832535}"#.utf8)
        )
        XCTAssertEqual(seconds.lastSignedIn.timeIntervalSince1970, 1_797_832_535, accuracy: 0.001)
    }

    func testUserDecodesStringID() {
        let user = try! JSONDecoder().decode(
            AVIRAOAuthUser.self,
            from: Data(#"{"id":"42"}"#.utf8)
        )
        XCTAssertEqual(user.id, 42)
    }

    func testUserRoundTripUsesISOStringLikeJavaScript() {
        let user = AVIRAOAuthUser(
            id: 7,
            openId: "open-1",
            name: "Ada",
            lastSignedIn: Date(timeIntervalSince1970: 1_797_832_535.5)
        )
        let data = try! JSONEncoder().encode(user)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("2026-12-21T05:55:35.500Z"), json)
        let decoded = try! JSONDecoder().decode(AVIRAOAuthUser.self, from: data)
        XCTAssertEqual(decoded.id, user.id)
        XCTAssertEqual(decoded.openId, user.openId)
        XCTAssertEqual(decoded.name, user.name)
        XCTAssertEqual(
            decoded.lastSignedIn.timeIntervalSince1970,
            user.lastSignedIn.timeIntervalSince1970,
            accuracy: 0.001
        )
    }
}
