import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Makes the app the notification-centre delegate, so a local notification
    // that fires while the app is open is shown as a banner (with sound)
    // instead of being swallowed, and a tap on one is routed back to Flutter.
    // FlutterAppDelegate forwards these callbacks to every plugin, so
    // firebase_messaging keeps receiving its own.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
