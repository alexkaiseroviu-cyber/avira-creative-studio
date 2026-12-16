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
    // In the native shell, SwiftUI delivers URLs to onOpenURL directly;
    // forwarding into React Native would touch an unstarted bridge.
    if Self.nativeShellEnabled { return }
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
