import Cocoa
import FlutterMacOS
import UserNotifications

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // 单实例：同一 bundleId 已有其它实例在跑时激活它并退出自己，避免两个后端写同一数据目录
    let bundleId = Bundle.main.bundleIdentifier
    if let bundleId = bundleId {
      let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
      if let existing = others.first {
        existing.activate(options: [.activateAllWindows])
        NSApp.terminate(nil)
        return
      }
    }
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // 关窗即退出桌面壳；后端随服务退出按不变量杀 Agent 子进程
    return true
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      for window in sender.windows {
        window.makeKeyAndOrderFront(self)
      }
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

// 与 app/lib/client/native_platform_bridge.dart 的 channel / method / 参数名一一对应
class DesktopNativePlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "fleet.desktop/native", binaryMessenger: registrar.messenger)
    let instance = DesktopNativePlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFiles":
      let panel = NSOpenPanel()
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.allowsMultipleSelection = true
      panel.begin { response in
        guard response == .OK else {
          result([])
          return
        }
        result(panel.urls.map { $0.path })
      }
    case "saveFile":
      guard let args = call.arguments as? [String: Any],
            let name = args["name"] as? String,
            let text = args["text"] as? String else {
        result(FlutterError(code: "bad_args", message: "saveFile 参数缺失", details: nil))
        return
      }
      let panel = NSSavePanel()
      panel.nameFieldStringValue = name
      panel.canCreateDirectories = true
      panel.begin { response in
        guard response == .OK, let url = panel.url else {
          result(nil)
          return
        }
        do {
          try text.write(to: url, atomically: true, encoding: .utf8)
          result(url.path)
        } catch {
          result(FlutterError(code: "save_failed", message: error.localizedDescription, details: nil))
        }
      }
    case "notificationPermission":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let mapped: String
        switch settings.authorizationStatus {
        case .authorized, .provisional:
          mapped = "granted"
        case .denied:
          mapped = "denied"
        case .notDetermined:
          mapped = "default"
        @unknown default:
          mapped = "unsupported"
        }
        DispatchQueue.main.async { result(mapped) }
      }
    case "requestNotificationPermission":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
        DispatchQueue.main.async { result(granted ? "granted" : "denied") }
      }
    case "showNotification":
      let args = call.arguments as? [String: Any] ?? [:]
      let content = UNMutableNotificationContent()
      content.title = (args["title"] as? String) ?? "dsh-fleet"
      content.body = (args["body"] as? String) ?? ""
      let request = UNNotificationRequest(identifier: "dsh-fleet-turn", content: content, trigger: nil)
      UNUserNotificationCenter.current().add(request) { _ in
        DispatchQueue.main.async { result(nil) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
