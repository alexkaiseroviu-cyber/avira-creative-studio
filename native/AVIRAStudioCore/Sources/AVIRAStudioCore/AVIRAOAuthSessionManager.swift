import Foundation

public enum AVIRAOAuthState: Equatable, Sendable {
    case signedOut
    case signedIn(user: AVIRAOAuthUser?)
    case failed(message: String)
}

public enum AVIRAOAuthCallbackOutcome: Equatable, Sendable {
    case authenticated(user: AVIRAOAuthUser?)
    case cancelled
    case failed(message: String)
    case ignoredDuplicate
    case ignoredNotOAuthCallback
}

/// Owns native OAuth session state for the SwiftUI shell. An actor so
/// callback deliveries are serialized: when UIKit and SwiftUI both deliver
/// the same URL (or a callback arrives while an exchange is in flight), the
/// second delivery is recognized as a duplicate instead of running the code
/// exchange twice.
///
/// The manager restores the session from secure storage at launch, so
/// authentication state survives termination and relaunch exactly like the
/// React Native app, which reads the same Keychain keys.
public actor AVIRAOAuthSessionManager {
    private let storage: any AVIRASecureStorage
    private let exchanger: any AVIRAOAuthExchanging
    private var lastHandledCallback: String?
    private var navigationRequested = false
    private var state: AVIRAOAuthState

    public init(storage: any AVIRASecureStorage, exchanger: any AVIRAOAuthExchanging) {
        self.storage = storage
        self.exchanger = exchanger
        if storage.get(AVIRAOAuthContract.sessionTokenKey) != nil {
            state = .signedIn(user: Self.storedUser(in: storage))
        } else {
            state = .signedOut
        }
    }

    public var currentState: AVIRAOAuthState { state }

    public var currentUser: AVIRAOAuthUser? {
        if case .signedIn(let user) = state { return user }
        return nil
    }

    public var sessionToken: String? {
        storage.get(AVIRAOAuthContract.sessionTokenKey)
    }

    /// Processes one delivered callback URL. Exact redeliveries of the same
    /// URL are ignored so a cold-start URL plus a lifecycle redelivery cannot
    /// exchange the same authorization code twice.
    @discardableResult
    public func handleCallback(url: URL) async -> AVIRAOAuthCallbackOutcome {
        guard AVIRAOAuthCallbackParser.isOAuthCallback(url) else {
            return .ignoredNotOAuthCallback
        }
        let deliveryID = url.absoluteString
        if deliveryID == lastHandledCallback { return .ignoredDuplicate }
        lastHandledCallback = deliveryID

        switch AVIRAOAuthCallbackParser.parse(url) {
        case .notOAuthCallback:
            return .ignoredNotOAuthCallback
        case .request(.cancelled):
            // Cancellation leaves an existing session untouched.
            return .cancelled
        case .request(.providerError(let message)):
            state = .failed(message: message)
            return .failed(message: message)
        case .request(.malformed(let reason)):
            state = .failed(message: reason)
            return .failed(message: reason)
        case .request(.storeSessionToken(let token, let user)):
            return persist(token: token, user: user)
        case .request(.exchangeCode(let code, let state)):
            do {
                let tokens = try await exchanger.exchangeOAuthCode(code: code, state: state)
                return persist(token: tokens.sessionToken, user: tokens.user)
            } catch {
                let message = (error as? AVIRAOAuthError)?.message ?? error.localizedDescription
                self.state = .failed(message: message)
                return .failed(message: message)
            }
        }
    }

    /// Clears the session from secure storage (native sign-out).
    public func signOut() {
        try? storage.delete(AVIRAOAuthContract.sessionTokenKey)
        try? storage.delete(AVIRAOAuthContract.userInfoKey)
        state = .signedOut
        navigationRequested = false
    }

    /// True once after each successful authentication. The shell consumes
    /// this to navigate home, which also covers callbacks that arrive before
    /// the SwiftUI interface is ready (cold start via deep link).
    @discardableResult
    public func consumeNavigationRequest() -> Bool {
        defer { navigationRequested = false }
        return navigationRequested
    }

    @discardableResult
    private func persist(token: String, user: AVIRAOAuthUser?) -> AVIRAOAuthCallbackOutcome {
        do {
            try storage.set(AVIRAOAuthContract.sessionTokenKey, value: token)
            if let user {
                let data = try JSONEncoder().encode(user)
                try storage.set(
                    AVIRAOAuthContract.userInfoKey,
                    value: String(decoding: data, as: UTF8.self)
                )
            }
            state = .signedIn(user: user)
            navigationRequested = true
            return .authenticated(user: user)
        } catch {
            let message = AVIRAOAuthError.secureStorage(message: error.localizedDescription).message
            state = .failed(message: message)
            return .failed(message: message)
        }
    }

    private static func storedUser(in storage: any AVIRASecureStorage) -> AVIRAOAuthUser? {
        guard let json = storage.get(AVIRAOAuthContract.userInfoKey),
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AVIRAOAuthUser.self, from: data)
    }
}
