import AVIRAStudioCore
import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
  /// Resolved once at launch. The shell decision is made in the Swift package
  /// (`AVIRAAppShellResolver`) so it is covered by package tests rather than
  /// being inferred from platform code.
  static let shellDescriptor = AVIRAAppShellResolver.resolveFromProcess()

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    true
  }

  func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    // The native shell owns its own scene; the legacy React Native host keeps
    // using the configuration its storyboard already declares. Neither path is
    // removed while issue #64 remains open.
    let configuration = UISceneConfiguration(
      name: AppDelegate.shellDescriptor.isNative ? "AVIRANativeScene" : "Default Configuration",
      sessionRole: connectingSceneSession.role
    )
    configuration.delegateClass = AppDelegate.shellDescriptor.isNative
      ? AVIRANativeSceneDelegate.self
      : SceneDelegate.self
    return configuration
  }
}
