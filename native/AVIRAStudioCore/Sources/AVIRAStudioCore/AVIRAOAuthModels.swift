import Foundation

/// OAuth contract preserved from the React Native workspace
/// (constants/oauth.ts, lib/_core/auth.ts, lib/_core/api.ts). The deep link
/// scheme, redirect URI, secure-storage keys, and Keychain service match the
/// shipped app exactly so sessions issued to the React Native app remain
/// valid in the native SwiftUI shell (issue #64 rule 4).
public enum AVIRAOAuthContract {
    public static let urlScheme = "manus109812631863021"
    public static let callbackHost = "oauth"
    public static let callbackPath = "/callback"
    public static let redirectURI = "\(urlScheme)://oauth/callback"
    public static let sessionTokenKey = "app_session_token"
    public static let userInfoKey = "manus-runtime-user-info"
    public static let keychainService = "space.manus.avira.t109812631863021.secure-storage"
    public static let mobileExchangePath = "/api/oauth/mobile"
}

/// Native counterpart of the React Native `Auth.User` model. The server
/// (server/_core/oauth.ts buildUserResponse) can return null for id/openId,
/// so every profile field is decoded tolerantly and lastSignedIn accepts both
/// the ISO-8601 strings the server sends and the epoch numbers JavaScript
/// produced when JSON.stringify serialized a Date.
public struct AVIRAOAuthUser: Codable, Equatable, Sendable {
    public var id: Int64?
    public var openId: String?
    public var name: String?
    public var email: String?
    public var loginMethod: String?
    public var lastSignedIn: Date

    public init(
        id: Int64? = nil,
        openId: String? = nil,
        name: String? = nil,
        email: String? = nil,
        loginMethod: String? = nil,
        lastSignedIn: Date = Date()
    ) {
        self.id = id
        self.openId = openId
        self.name = name
        self.email = email
        self.loginMethod = loginMethod
        self.lastSignedIn = lastSignedIn
    }

    enum CodingKeys: String, CodingKey {
        case id, openId, name, email, loginMethod, lastSignedIn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let int = try? container.decode(Int64.self, forKey: .id) {
            id = int
        } else if let string = try? container.decode(String.self, forKey: .id) {
            id = Int64(string)
        } else {
            id = nil
        }
        openId = try container.decodeIfPresent(String.self, forKey: .openId)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        email = try container.decodeIfPresent(String.self, forKey: .email)
        loginMethod = try container.decodeIfPresent(String.self, forKey: .loginMethod)
        lastSignedIn = (try? Self.decodeDate(from: container)) ?? Date()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(openId, forKey: .openId)
        try container.encode(name, forKey: .name)
        try container.encode(email, forKey: .email)
        try container.encode(loginMethod, forKey: .loginMethod)
        try container.encode(Self.iso8601(lastSignedIn), forKey: .lastSignedIn)
    }

    private static func decodeDate(from container: KeyedDecodingContainer<CodingKeys>) throws -> Date {
        if let string = try? container.decode(String.self, forKey: .lastSignedIn) {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) { return date }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: string) { return date }
        }
        if let epoch = try? container.decode(Double.self, forKey: .lastSignedIn) {
            // JavaScript Date.now() milliseconds vs Unix epoch seconds.
            let seconds = epoch > 1_000_000_000_000 ? epoch / 1000 : epoch
            return Date(timeIntervalSince1970: seconds)
        }
        throw DecodingError.dataCorruptedError(
            forKey: .lastSignedIn,
            in: container,
            debugDescription: "lastSignedIn is not a date string or epoch number"
        )
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

/// Login and backend configuration. Values are injected at build time through
/// the Info.plist keys AVIRAOAuthPortalURL, AVIRAOAuthAppID, and
/// AVIRAAPIBaseURL, mirroring how the React Native app reads EXPO_PUBLIC_*
/// environment variables. Empty values keep the React Native behavior: login
/// reports "Manus login configuration is unavailable" instead of guessing.
public struct AVIRAOAuthConfiguration: Equatable, Sendable {
    public var portalURL: String
    public var appID: String
    public var apiBaseURL: String

    public init(portalURL: String = "", appID: String = "", apiBaseURL: String = "") {
        self.portalURL = portalURL
        self.appID = appID
        self.apiBaseURL = apiBaseURL
    }

    public var isLoginConfigured: Bool {
        !portalURL.isEmpty && !appID.isEmpty
    }

    /// Matches the React Native getLoginUrl(): the state parameter is the
    /// base64 encoding of the deep link redirect URI and the provider returns
    /// it unchanged to the mobile exchange endpoint.
    public var loginURL: URL? {
        guard isLoginConfigured else { return nil }
        guard var components = URLComponents(string: portalURL + "/app-auth") else { return nil }
        let state = Data(AVIRAOAuthContract.redirectURI.utf8).base64EncodedString()
        components.queryItems = [
            URLQueryItem(name: "appId", value: appID),
            URLQueryItem(name: "redirectUri", value: AVIRAOAuthContract.redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "type", value: "signIn"),
        ]
        return components.url
    }

    public var apiBase: String? {
        guard !apiBaseURL.isEmpty else { return nil }
        return apiBaseURL.hasSuffix("/") ? String(apiBaseURL.dropLast()) : apiBaseURL
    }
}

/// Tokens produced by a successful code exchange or callback delivery.
public struct AVIRAOAuthTokens: Equatable, Sendable {
    public var sessionToken: String
    public var user: AVIRAOAuthUser?

    public init(sessionToken: String, user: AVIRAOAuthUser? = nil) {
        self.sessionToken = sessionToken
        self.user = user
    }
}

/// Shape of the GET /api/oauth/mobile response (server/_core/oauth.ts).
public struct AVIRAOAuthExchangeResponse: Decodable, Equatable {
    public var appSessionId: String?
    public var user: AVIRAOAuthUser?

    enum CodingKeys: String, CodingKey {
        case appSessionId = "app_session_id"
        case user
    }
}

public enum AVIRAOAuthError: Error, Equatable {
    case configurationMissing
    case exchangeFailed(message: String)
    case invalidResponse
    case secureStorage(message: String)

    public var message: String {
        switch self {
        case .configurationMissing:
            return "Manus login configuration is unavailable"
        case .exchangeFailed(let message):
            return message
        case .invalidResponse:
            return "No session token received"
        case .secureStorage(let message):
            return message
        }
    }
}

extension AVIRAOAuthError: LocalizedError {
    public var errorDescription: String? { message }
}

/// Abstraction over the iOS Keychain so the session manager can be tested
/// without the Security framework. The production implementation is
/// AVIRAKeychainSecureStorage in the AVIRA app target; it uses the same
/// service, keys, and accessibility as the React Native native module.
public protocol AVIRASecureStorage: AnyObject {
    func get(_ key: String) -> String?
    func set(_ key: String, value: String) throws
    func delete(_ key: String) throws
}

/// Performs the authorization-code exchange against the existing backend.
/// The production implementation uses URLSession; tests inject a fake.
public protocol AVIRAOAuthExchanging: AnyObject {
    func exchangeOAuthCode(code: String, state: String) async throws -> AVIRAOAuthTokens
}
