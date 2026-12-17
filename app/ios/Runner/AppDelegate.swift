import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var icloudChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "MasarStorage") {
      let storage = FlutterMethodChannel(
        name: "app.masar.talib/storage", binaryMessenger: registrar.messenger())
      storage.setMethodCallHandler(Self.handleStorage)
    }
    if let registrar = self.registrar(forPlugin: "MasarICloud") {
      let channel = FlutterMethodChannel(
        name: "app.masar.talib/icloud", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler(Self.handleICloud)
      icloudChannel = channel
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(icloudChangedExternally(_:)),
        name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
        object: NSUbiquitousKeyValueStore.default)
      // Pulls whatever another device wrote while this one was not running.
      NSUbiquitousKeyValueStore.default.synchronize()
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Downloaded lessons live in Application Support, which iOS backs up.
  /// Re-downloadable audio must not fill the user's iCloud backup, so the
  /// folder is flagged excluded; the flag covers everything inside it.
  private static func handleStorage(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "excludeFromBackup":
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "path missing", details: nil))
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(
          FlutterError(code: "io", message: error.localizedDescription, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Progress sync through the iCloud key-value store: a few hundred KB at
  /// most, under the reader's own Apple ID, with no sign-in in the app. It
  /// reaches a new iPhone even when it was set up as new, not from a backup.
  private static func handleICloud(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let store = NSUbiquitousKeyValueStore.default
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "isAvailable":
      // Nil when no Apple ID is signed in to iCloud on this device.
      result(FileManager.default.ubiquityIdentityToken != nil)
    case "read":
      guard let key = args?["key"] as? String else {
        result(FlutterError(code: "bad_args", message: "key missing", details: nil))
        return
      }
      result(store.string(forKey: key))
    case "write":
      guard let key = args?["key"] as? String, let value = args?["value"] as? String else {
        result(FlutterError(code: "bad_args", message: "key/value missing", details: nil))
        return
      }
      store.set(value, forKey: key)
      result(store.synchronize())
    case "remove":
      guard let key = args?["key"] as? String else {
        result(FlutterError(code: "bad_args", message: "key missing", details: nil))
        return
      }
      store.removeObject(forKey: key)
      result(store.synchronize())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @objc private func icloudChangedExternally(_ note: Notification) {
    let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
    DispatchQueue.main.async { [weak self] in
      self?.icloudChannel?.invokeMethod("onRemoteChange", arguments: reason)
    }
  }
}
