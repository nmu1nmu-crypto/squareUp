import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let launched = super.application(
      application, didFinishLaunchingWithOptions: launchOptions)
    // Set before launch finishes, so a tap that opened the app is not lost.
    UNUserNotificationCenter.current().delegate = PushPlugin.shared
    return launched
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SquareUpPush") {
      PushPlugin.register(with: registrar)
    }
  }
}

/// Push notifications straight from Apple (APNs), with no Firebase.
///
/// Dart side: lib/src/push/push_service.dart, channel "squareup/push".
///   requestPermission -> Bool   asks once; registers with APNs if allowed
///   status            -> String authorized / denied / notDetermined / provisional
///   register          -> nil    refreshes the token if already allowed
///   setBadge(Int)     -> nil    the number on the app icon
///   takeTap           -> Map?   the notification that opened the app, once
/// Calls into Dart: onToken(String), onMessage(Map), onTap(Map).
final class PushPlugin: NSObject, FlutterPlugin, UNUserNotificationCenterDelegate {
  static let shared = PushPlugin()

  private var channel: FlutterMethodChannel?
  private var pendingTap: [String: Any]?
  private var dartReady = false

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "squareup/push", binaryMessenger: registrar.messenger())
    shared.channel = channel
    registrar.addMethodCallDelegate(shared, channel: channel)
    registrar.addApplicationDelegate(shared)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    switch call.method {
    case "requestPermission":
      center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
        DispatchQueue.main.async {
          if granted { UIApplication.shared.registerForRemoteNotifications() }
          result(granted)
        }
      }
    case "status":
      center.getNotificationSettings { settings in
        let s: String
        switch settings.authorizationStatus {
        case .authorized: s = "authorized"
        case .denied: s = "denied"
        case .provisional, .ephemeral: s = "provisional"
        default: s = "notDetermined"
        }
        DispatchQueue.main.async { result(s) }
      }
    case "register":
      center.getNotificationSettings { settings in
        DispatchQueue.main.async {
          let allowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
          if allowed { UIApplication.shared.registerForRemoteNotifications() }
          result(nil)
        }
      }
    case "setBadge":
      let count = (call.arguments as? Int) ?? 0
      if #available(iOS 16.0, *) {
        center.setBadgeCount(count) { _ in }
      } else {
        UIApplication.shared.applicationIconBadgeNumber = count
      }
      result(nil)
    case "takeTap":
      dartReady = true
      result(pendingTap)
      pendingTap = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // APNs handed us this phone's address.
  func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    channel?.invokeMethod("onToken", arguments: hex)
  }

  // A notification arrived while the app is open: still show the banner,
  // and let the app reload.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    channel?.invokeMethod("onMessage", arguments: data(notification))
    completionHandler([.banner, .list, .sound, .badge])
  }

  // The person tapped a notification.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let tap = data(response.notification)
    if dartReady, let channel = channel {
      channel.invokeMethod("onTap", arguments: tap)
    } else {
      pendingTap = tap
    }
    completionHandler()
  }

  /// Our own keys from the push (group_id, kind), as plain strings.
  private func data(_ notification: UNNotification) -> [String: Any] {
    var out: [String: Any] = [:]
    for (key, value) in notification.request.content.userInfo {
      if let k = key as? String, k != "aps" { out[k] = "\(value)" }
    }
    return out
  }
}
