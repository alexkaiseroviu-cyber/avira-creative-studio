import Foundation
import AVIRAStudioCore

/// Single entry point for URLs delivered by UIKit in native shell mode.
/// OAuth callbacks go straight to the auth service (its manager is available
/// at launch, so cold-start callbacks are never lost); every other deep link
/// goes to the shell model, buffered until the SwiftUI shell attaches.
///
/// SceneDelegate and SwiftUI's onOpenURL can both observe one URL delivery;
/// the OAuth manager deduplicates exact redeliveries and the shell deep link
/// handling is idempotent, so double delivery is safe.
@MainActor
final class AVIRANativeURLRouter {
  static let shared = AVIRANativeURLRouter()

  private weak var shell: AVIRAShellModel?
  private var pendingURLs: [URL] = []

  private init() {}

  func handle(_ url: URL) {
    if AVIRAOAuthCallbackParser.isOAuthCallback(url) {
      AVIRAOAuthService.shared.handleIncomingURL(url)
      return
    }
    guard let shell else {
      // Cold start: the shell view has not attached yet.
      pendingURLs.append(url)
      return
    }
    shell.handleDeepLink(url)
  }

  func attachShell(_ shell: AVIRAShellModel) {
    self.shell = shell
    let pending = pendingURLs
    pendingURLs.removeAll()
    for url in pending {
      shell.handleDeepLink(url)
    }
  }
}
