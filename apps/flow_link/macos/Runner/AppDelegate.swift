// Keeps Flow Link resident in the macOS menu bar after closing its window and
// restores the main window when reopened from the Dock.

import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Returns `false` so closing the window leaves the menu-bar session active.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  /// Brings the hidden main window forward when the user clicks the Dock icon.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      mainFlutterWindow?.deminiaturize(nil)
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
      sender.activate(ignoringOtherApps: true)
    }
    return true
  }

  /// Opts into secure state restoration.
  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
