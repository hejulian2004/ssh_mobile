import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleDocuments") {
      AppleDocuments.register(messenger: registrar.messenger())
    }
#if compiler(>=6.2)
    if #available(iOS 26.0, *),
       let registrar = engineBridge.pluginRegistry.registrar(forPlugin: AppleGlassNavigationFactory.name) {
      let factory = AppleGlassNavigationFactory(messenger: registrar.messenger())
      registrar.register(factory, withId: AppleGlassNavigationFactory.name)
    }
#endif
  }
}
