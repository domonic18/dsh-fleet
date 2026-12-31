import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let targetFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
    self.contentViewController = flutterViewController
    self.setFrame(targetFrame, display: true)
    self.contentMinSize = NSSize(width: 960, height: 600)
    self.title = "dsh-fleet"
    self.center()

    DesktopNativePlugin.register(with: flutterViewController.registrar(forPlugin: "DesktopNativePlugin"))
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
