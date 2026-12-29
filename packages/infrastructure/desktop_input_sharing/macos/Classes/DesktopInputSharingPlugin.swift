// Registers the macOS desktop input sharing plugin and retains its bridge for
// the lifetime of the Flutter engine.

import Cocoa
import FlutterMacOS

/// Flutter macOS plugin binding `ssh_mobile/input_sharing` to [MacInputSharingBridge].
public final class DesktopInputSharingPlugin: NSObject, FlutterPlugin {
  private let bridge: MacInputSharingBridge

  /// Creates a plugin instance attached to [registrar]'s messenger and view.
  init(registrar: FlutterPluginRegistrar) {
    bridge = MacInputSharingBridge(
      messenger: registrar.messenger,
      view: registrar.view
    )
    super.init()
  }

  /// Registers the plugin with Flutter's generated macOS plugin registry.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = DesktopInputSharingPlugin(registrar: registrar)
    // Retain the bridge via the registrar so tray observers and channel
    // handlers stay alive for the process lifetime without host boilerplate.
    registrar.addMethodCallDelegate(instance, channel: instance.bridge.channel)
  }

  /// Delegates method calls through [MacInputSharingBridge].
  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    bridge.handleMethodCall(call, result)
  }
}
