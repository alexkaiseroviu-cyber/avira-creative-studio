import Foundation

/// What the native app should do with a delivered OAuth callback URL.
public enum AVIRAOAuthCallbackRequest: Equatable, Sendable {
    /// Exchange the authorization code at GET /api/oauth/mobile.
    case exchangeCode(code: String, state: String)
    /// The provider already issued a session token (web-style callback).
    case storeSessionToken(token: String, user: AVIRAOAuthUser?)
    /// The provider returned an error (for example a failed login).
    case providerError(message: String)
    /// The user denied or cancelled the provider flow.
    case cancelled
    /// The callback URL is ours but missing required parameters.
    case malformed(reason: String)
}

public enum AVIRAOAuthCallbackParseResult: Equatable, Sendable {
    /// Not an OAuth callback at all (another deep link of the app).
    case notOAuthCallback
    case request(AVIRAOAuthCallbackRequest)
}

/// Parses OAuth callback URLs using the same contract as the React Native
/// /oauth/callback screen: sessionToken first (web callback), then provider
/// errors, then code+state exchange, matching parameter names and error
/// messages so backend integration is unchanged.
public enum AVIRAOAuthCallbackParser {
    /// True only for the app's OAuth callback deep link
    /// (manus109812631863021://oauth/callback). Other deep links of the same
    /// scheme (home, projects, photo-edit, ...) must stay with the shell.
    public static func isOAuthCallback(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == AVIRAOAuthContract.urlScheme else { return false }
        guard (url.host ?? "").lowercased() == AVIRAOAuthContract.callbackHost else { return false }
        let path = url.path
        return path.isEmpty || path == "/" || path == AVIRAOAuthContract.callbackPath
            || path == AVIRAOAuthContract.callbackPath + "/"
    }

    public static func parse(_ url: URL) -> AVIRAOAuthCallbackParseResult {
        guard isOAuthCallback(url) else { return .notOAuthCallback }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .request(.malformed(reason: "Malformed callback URL"))
        }
        var parameters: [String: String] = [:]
        for item in components.queryItems ?? [] {
            parameters[item.name] = item.value ?? ""
        }

        // Same precedence as the React Native callback screen: a directly
        // issued session token wins over every other parameter.
        if let token = parameters["sessionToken"], !token.isEmpty {
            let user = parameters["user"].flatMap { decodeUserParameter($0) }
            return .request(.storeSessionToken(token: token, user: user))
        }

        if let error = parameters["error"], !error.isEmpty {
            if error == "access_denied" { return .request(.cancelled) }
            let description = parameters["error_description"].flatMap {
                $0.isEmpty ? nil : $0
            }
            return .request(.providerError(message: description ?? error))
        }

        let code = parameters["code"]
        let state = parameters["state"]
        if let code, let state, !code.isEmpty, !state.isEmpty {
            return .request(.exchangeCode(code: code, state: state))
        }

        return .request(.malformed(reason: "Missing code or state parameter"))
    }

    /// Decodes the base64 JSON `user` parameter the web callback appends.
    /// A malformed user payload never invalidates an otherwise valid session
    /// token, matching the React Native try/catch around user parsing.
    private static func decodeUserParameter(_ value: String) -> AVIRAOAuthUser? {
        guard let data = Data(base64Encoded: value),
              let user = try? JSONDecoder().decode(AVIRAOAuthUser.self, from: data) else {
            return nil
        }
        return user
    }
}
