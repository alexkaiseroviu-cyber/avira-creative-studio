import React
import React_RCTAppDelegate
import ReactAppDependencyProvider
import SwiftUI
import UIKit

class SceneDelegate: RCTDefaultReactNativeFactoryDelegate, UIWindowSceneDelegate {
  var window: UIWindow?
  var reactNativeFactory: RCTReactNativeFactory?

  /// Native SwiftUI shell is the default shipped entry point (issue #64).
  /// Pass "-AVIRALegacyReactNative" or set AVIRALegacyReactNativeEnabled in
  /// UserDefaults only when explicitly testing the legacy React Native shell.
  static var nativeShellEnabled: Bool {
    let legacyRequested =
      ProcessInfo.processInfo.arguments.contains("-AVIRALegacyReactNative")
      || UserDefaults.standard.bool(forKey: "AVIRALegacyReactNativeEnabled")
    return !legacyRequested
  }

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else {
      return
    }

    if Self.nativeShellEnabled {
      window = UIWindow(windowScene: windowScene)
      window?.rootViewController = UIHostingController(rootView: AVIRAShellView())
      window?.makeKeyAndVisible()
      // Cold start: a terminated app launched by a deep link receives its URL
      // through connection options instead of openURLContexts (issue #64
      // slice 7). The router buffers shell links until the view attaches and
      // forwards OAuth callbacks to the auth service immediately.
      for context in connectionOptions.urlContexts {
        Task { @MainActor in
          AVIRANativeURLRouter.shared.handle(context.url)
        }
      }
      return
    }

    dependencyProvider = RCTAppDependencyProvider()
    reactNativeFactory = RCTReactNativeFactory(delegate: self)
    window = UIWindow(windowScene: windowScene)

    #if DEBUG
    let devMenuConfiguration = RCTDevMenuConfiguration(
      devMenuEnabled: true,
      shakeGestureEnabled: true,
      keyboardShortcutsEnabled: true
    )
    reactNativeFactory?.devMenuConfiguration = devMenuConfiguration
    #endif

    reactNativeFactory?.startReactNative(
      withModuleName: "AVIRA",
      in: window,
      connectionOptions: connectionOptions
    )
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    if Self.nativeShellEnabled {
      for context in URLContexts {
        Task { @MainActor in
          AVIRANativeURLRouter.shared.handle(context.url)
        }
      }
      return
    }
    RCTLinkingManager.scene(scene, openURLContexts: URLContexts)
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if Self.nativeShellEnabled { return }
    RCTLinkingManager.scene(scene, continue: userActivity)
  }

  override func bundleURL() -> URL? {
    #if DEBUG
    RCTBundleURLProvider.sharedSettings().jsBundleURL(forBundleRoot: "index")
    #else
    Bundle.main.url(forResource: "main", withExtension: "jsbundle")
    #endif
  }
}
