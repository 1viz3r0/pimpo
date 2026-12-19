import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    BackgroundSyncManager.shared.registerTasks()
    if let controller = window?.rootViewController as? FlutterViewController {
      BackgroundSyncManager.shared.attach(messenger: controller.binaryMessenger)
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    BackgroundSyncManager.shared.onDidEnterBackground()
    super.applicationDidEnterBackground(application)
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    BackgroundSyncManager.shared.onWillEnterForeground()
    super.applicationWillEnterForeground(application)
  }
}
