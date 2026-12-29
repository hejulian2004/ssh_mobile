// Hosts the Flow Link Flutter view and hides the window on close instead of
// destroying the active menu-bar sharing session.

import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.minSize = NSSize(width: 680, height: 480)
    self.setContentSize(NSSize(width: 900, height: 600))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    let vaultKeyRegistrar = flutterViewController.registrar(
      forPlugin: "MacosVaultKey"
    )
    MacosVaultKey.register(messenger: vaultKeyRegistrar.messenger)

    super.awakeFromNib()
  }

  /// Hides the window to the menu bar so active sessions keep running.
  override func close() {
    orderOut(nil)
  }
}
