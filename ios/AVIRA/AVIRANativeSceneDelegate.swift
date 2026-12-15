import AVIRAStudioCore
import UIKit

/// Scene delegate for the native SwiftUI shell.
///
/// Only installed when the shell resolves to `.native`; the legacy React Native
/// scene delegate remains registered and untouched, so switching back is a
/// launch-flag change rather than a revert.
class AVIRANativeSceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else { return }

    let rootView = AVIRANativeShellRootView()
    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = UIHostingController(rootView: rootView)
    self.window = window
    window.makeKeyAndVisible()
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    // Deep links are routed through the shell's own resolver. An unrecognized
    // path is ignored rather than resetting navigation to Home.
    guard let url = URLContexts.first?.url else { return }
    AVIRANativeShellDeepLinkBus.shared.enqueue(url)
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    guard let url = userActivity.webpageURL else { return }
    AVIRANativeShellDeepLinkBus.shared.enqueue(url)
  }
}

/// Hands inbound deep links to the live shell view model.
///
/// A scene delegate has no reference to the SwiftUI view model, so the link is
/// held here until the shell subscribes. Bounded to the most recent link: a
/// stale navigation request is worse than a dropped one.
@MainActor
final class AVIRANativeShellDeepLinkBus {
  static let shared = AVIRANativeShellDeepLinkBus()

  private var pending: URL?
  private weak var model: AVIRAShellViewModel?

  func enqueue(_ url: URL) {
    if let model {
      model.openDeepLink(url)
    } else {
      pending = url
    }
  }

  func attach(_ model: AVIRAShellViewModel) {
    self.model = model
    if let pending {
      model.openDeepLink(pending)
      self.pending = nil
    }
  }
}

/// Root view for the native shell, including its own resilience path.
struct AVIRANativeShellRootView: View {
  @StateObject private var holder = ShellModelHolder()

  var body: some View {
    Group {
      if let model = holder.model {
        AVIRANativeShellView(model: model)
          .onAppear { AVIRANativeShellDeepLinkBus.shared.attach(model) }
      } else {
        AVIRANativeShellUnavailableView(
          message: "AVIRA could not open its local project storage. Restart the app, or start the legacy shell to reach your existing projects."
        )
      }
    }
  }
}

/// Builds the shell view model once and keeps it alive for the scene.
@MainActor
final class ShellModelHolder: ObservableObject {
  private(set) var model: AVIRAShellViewModel?

  init() {
    self.model = AVIRAShellViewModel.live()
  }
}
