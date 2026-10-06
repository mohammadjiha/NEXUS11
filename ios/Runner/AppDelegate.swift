import CoreMotion
import Flutter
import UIKit
import UserNotifications
import flutter_foreground_task

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "NexusStepsPlugin") {
      NexusStepsPlugin.register(with: registrar)
    }

    // The background step counter runs its Dart code in a second Flutter
    // engine. That engine needs the plugins too — the notifications plugin,
    // shared preferences, and the steps channel below.
    SwiftFlutterForegroundTaskPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      if let registrar = registry.registrar(forPlugin: "NexusStepsPlugin") {
        NexusStepsPlugin.register(with: registrar)
      }
    }

    // Makes the app the notification-centre delegate, so a local notification
    // that fires while the app is open is shown as a banner (with sound)
    // instead of being swallowed, and a tap on one is routed back to Flutter.
    // FlutterAppDelegate forwards these callbacks to every plugin, so
    // firebase_messaging keeps receiving its own.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// Today's steps from the motion chip, counted from MIDNIGHT.
///
/// The pedometer package counts from the last restart and only reports when
/// the player takes a step, so the app showed 0 until they walked and could
/// not see the hours it was closed. Core Motion keeps a week of step history
/// on the chip itself, so "since midnight" is both exact and immediate.
///
///   nexus/steps        (method)  todaySteps → {day, steps}
///   nexus/steps_today  (events)  {day, steps} now, then on every change
///
/// Every value carries the calendar day it belongs to, so the Dart side can
/// ignore a figure from yesterday that arrives after midnight.
class NexusStepsPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let liveMeter = CMPedometer()
  private let queryMeter = CMPedometer()
  private var sink: FlutterEventSink?
  private var dayStart: Date?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NexusStepsPlugin()
    let method = FlutterMethodChannel(
      name: "nexus/steps",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: method)
    let events = FlutterEventChannel(
      name: "nexus/steps_today",
      binaryMessenger: registrar.messenger()
    )
    events.setStreamHandler(instance)
  }

  private static func dayKey(_ date: Date) -> String {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone.current
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "todaySteps":
      guard CMPedometer.isStepCountingAvailable() else {
        result(nil)
        return
      }
      let start = Calendar.current.startOfDay(for: Date())
      let day = NexusStepsPlugin.dayKey(start)
      queryMeter.queryPedometerData(from: start, to: Date()) { data, error in
        DispatchQueue.main.async {
          if let data = data, error == nil {
            result(["day": day, "steps": data.numberOfSteps.intValue])
          } else {
            result(nil)
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    guard CMPedometer.isStepCountingAvailable() else {
      return FlutterError(code: "unavailable", message: "Step counting is not available", details: nil)
    }
    startLive()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    liveMeter.stopUpdates()
    sink = nil
    dayStart = nil
    return nil
  }

  private func startLive() {
    liveMeter.stopUpdates()
    let start = Calendar.current.startOfDay(for: Date())
    dayStart = start
    let day = NexusStepsPlugin.dayKey(start)

    // The figure so far, at once — live updates only arrive on the next step.
    queryMeter.queryPedometerData(from: start, to: Date()) { [weak self] data, error in
      guard let data = data, error == nil else { return }
      DispatchQueue.main.async {
        self?.sink?(["day": day, "steps": data.numberOfSteps.intValue])
      }
    }

    liveMeter.startUpdates(from: start) { [weak self] data, error in
      guard let data = data, error == nil else { return }
      DispatchQueue.main.async {
        guard let self = self else { return }
        // Past midnight these updates still count from yesterday's start:
        // restart from today's instead of sending them.
        if let s = self.dayStart, !Calendar.current.isDate(s, inSameDayAs: Date()) {
          self.startLive()
          return
        }
        self.sink?(["day": day, "steps": data.numberOfSteps.intValue])
      }
    }
  }
}
