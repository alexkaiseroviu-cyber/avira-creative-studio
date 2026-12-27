import React
import React_RCTAppDelegate
import ReactAppDependencyProvider
import SwiftUI
import UIKit

class SceneDelegate: RCTDefaultReactNativeFactoryDelegate, UIWindowSceneDelegate {
  var window: UIWindow?
  var reactNativeFactory: RCTReactNativeFactory?

  /// Opt-in native SwiftUI shell (issue #64 slice 1). Launch with
  /// "-AVIRANativeShell" or set the AVIRANativeShellEnabled user default to
  /// boot the SwiftUI shell. React Native remains the shipped default until
  /// every call site has a native replacement (issue rule 8).
  static var nativeShellEnabled: Bool {
    ProcessInfo.processInfo.arguments.contains("-AVIRANativeShell")
      || UserDefaults.standard.bool(forKey: "AVIRANativeShellEnabled")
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
    // In the native shell, URLs go to the native router: OAuth callbacks to
    // the auth service, other deep links to the SwiftUI shell. Forwarding
    // into React Native would touch an unstarted bridge.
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
