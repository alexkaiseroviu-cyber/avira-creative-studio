import AuthenticationServices
import Foundation
import AVIRAStudioCore

/// Exchanges authorization codes through the existing backend endpoint
/// GET /api/oauth/mobile, preserving the React Native request and error
/// contract (lib/_core/api.ts exchangeOAuthCode).
final class AVIRAURLSessionOAuthExchanger: AVIRAOAuthExchanging {
  private let configuration: AVIRAOAuthConfiguration
  private let session: URLSession

  init(configuration: AVIRAOAuthConfiguration, session: URLSession = .shared) {
    self.configuration = configuration
    self.session = session
  }

  func exchangeOAuthCode(code: String, state: String) async throws -> AVIRAOAuthTokens {
    guard let base = configuration.apiBase else { throw AVIRAOAuthError.configurationMissing }
    guard var components = URLComponents(string: base + AVIRAOAuthContract.mobileExchangePath) else {
      throw AVIRAOAuthError.invalidResponse
    }
    components.queryItems = [
      URLQueryItem(name: "code", value: code),
      URLQueryItem(name: "state", value: state)
    ]
    guard let url = components.url else { throw AVIRAOAuthError.invalidResponse }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw AVIRAOAuthError.invalidResponse }
    guard (200..<300).contains(http.statusCode) else {
      throw AVIRAOAuthError.exchangeFailed(message: Self.errorMessage(from: data, status: http.statusCode))
    }
    let decoded = try JSONDecoder().decode(AVIRAOAuthExchangeResponse.self, from: data)
    guard let token = decoded.appSessionId, !token.isEmpty else { throw AVIRAOAuthError.invalidResponse }
    return AVIRAOAuthTokens(sessionToken: token, user: decoded.user)
  }

  /// Matches the React Native apiCall error extraction: JSON {error} or
  /// {message}, falling back to the raw body text.
  private static func errorMessage(from data: Data, status: Int) -> String {
    if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
      if let message = object["error"] as? String { return message }
      if let message = object["message"] as? String { return message }
    }
    if let text = String(data: data, encoding: .utf8), !text.isEmpty { return text }
    return "OAuth exchange failed (HTTP \(status))"
  }
}

/// Main-actor facade between the SwiftUI shell and the OAuth session manager.
/// Starts logins with ASWebAuthenticationSession (the native replacement for
/// the React Native Linking.openURL flow) and feeds every delivered callback
/// URL — from the AS session, from SceneDelegate while running or
/// backgrounded, or from a cold start — through one deduplicating manager.
@MainActor
final class AVIRAOAuthService: ObservableObject {
  static let shared = AVIRAOAuthService()

  @Published private(set) var state: AVIRAOAuthState = .signedOut
  @Published private(set) var isSigningIn = false
  @Published private(set) var lastErrorMessage: String?

  let configuration: AVIRAOAuthConfiguration
  private let manager: AVIRAOAuthSessionManager

  private init() {
    let info = Bundle.main.infoDictionary ?? [:]
    configuration = AVIRAOAuthConfiguration(
      portalURL: info["AVIRAOAuthPortalURL"] as? String ?? "",
      appID: info["AVIRAOAuthAppID"] as? String ?? "",
      apiBaseURL: info["AVIRAAPIBaseURL"] as? String ?? ""
    )
    manager = AVIRAOAuthSessionManager(
      storage: AVIRAKeychainSecureStorage(),
      exchanger: AVIRAURLSessionOAuthExchanger(configuration: configuration)
    )
    Task { [weak self] in
      guard let self else { return }
      state = await manager.currentState
    }
  }

  var isSignedIn: Bool {
    if case .signedIn = state { return true }
    return false
  }

  var currentUser: AVIRAOAuthUser? {
    if case .signedIn(let user) = state { return user }
    return nil
  }

  /// Starts the provider login in an ASWebAuthenticationSession. The session
  /// intercepts the custom-scheme redirect itself, so the callback reaches
  /// the completion handler directly instead of relying on openURL delivery.
  func startSignIn() {
    guard let loginURL = configuration.loginURL else {
      let message = AVIRAOAuthError.configurationMissing.message
      lastErrorMessage = message
      state = .failed(message: message)
      return
    }
    lastErrorMessage = nil
    isSigningIn = true
    let session = ASWebAuthenticationSession(
      url: loginURL,
      callbackURLScheme: AVIRAOAuthContract.urlScheme
    ) { [weak self] callbackURL, error in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.isSigningIn = false
        if let error {
          if Self.isCancellation(error) {
            // The user dismissed the provider page; session state is unchanged.
            self.state = await self.manager.currentState
          } else {
            let message = error.localizedDescription
            self.lastErrorMessage = message
            self.state = .failed(message: message)
          }
          return
        }
        if let callbackURL {
          await self.processCallback(callbackURL)
        }
      }
    }
    session.start()
  }

  /// Entry point for URLs delivered outside the AS session (SceneDelegate
  /// while running, backgrounded, or at cold start).
  func handleIncomingURL(_ url: URL) {
    Task { [weak self] in
      await self?.processCallback(url)
    }
  }

  func signOut() {
    Task { [weak self] in
      guard let self else { return }
      await manager.signOut()
      state = await manager.currentState
      lastErrorMessage = nil
    }
  }

  /// Whether the shell should navigate home after authentication. Consumed
  /// once so a cold-start callback navigates even if it finished before the
  /// interface appeared.
  func consumeNavigationRequest() async -> Bool {
    await manager.consumeNavigationRequest()
  }

  private func processCallback(_ url: URL) async {
    let outcome = await manager.handleCallback(url: url)
    state = await manager.currentState
    switch outcome {
    case .authenticated:
      lastErrorMessage = nil
    case .failed(let message):
      lastErrorMessage = message
    case .cancelled:
      lastErrorMessage = nil
    default:
      break
    }
  }

  private static func isCancellation(_ error: Error) -> Bool {
    let nsError = error as NSError
    return nsError.domain == ASWebAuthenticationSessionErrorDomain
      && nsError.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
  }
}
