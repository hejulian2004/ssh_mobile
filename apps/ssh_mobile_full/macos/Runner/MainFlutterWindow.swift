import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var inputSharing: MacInputSharingBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let inputRegistrar = flutterViewController.registrar(forPlugin: "InputSharing")
    inputSharing = MacInputSharingBridge(messenger: inputRegistrar.messenger, window: self)
    let documentsRegistrar = flutterViewController.registrar(forPlugin: "AppleDocuments")
    AppleDocuments.register(messenger: documentsRegistrar.messenger, window: self)
    let finderRegistrar = flutterViewController.registrar(forPlugin: "MacosFinderBridge")
    MacosFinderBridge.register(messenger: finderRegistrar.messenger)
    let directSocketRegistrar = flutterViewController.registrar(forPlugin: "MacosDirectSocketBridge")
    MacosDirectSocketBridge.register(messenger: directSocketRegistrar.messenger)
    let vaultKeyRegistrar = flutterViewController.registrar(forPlugin: "MacosVaultKey")
    MacosVaultKey.register(messenger: vaultKeyRegistrar.messenger)
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      let registrar = flutterViewController.registrar(forPlugin: AppleGlassNavigationFactory.name)
      let factory = AppleGlassNavigationFactory(messenger: registrar.messenger)
      registrar.register(factory, withId: AppleGlassNavigationFactory.name)
    }
#endif

    super.awakeFromNib()
  }

  override func close() {
    if inputSharing?.retainsWindow == true {
      orderOut(nil)
      return
    }
    super.close()
  }
}
