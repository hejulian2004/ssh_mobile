import Flutter
import UIKit

#if compiler(>=6.2)
@available(iOS 26.0, *)
final class AppleGlassNavigationFactory: NSObject, FlutterPlatformViewFactory {
  static let name = "ssh_mobile/apple_glass_navigation"
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
    FlutterMethodChannel(name: Self.name, binaryMessenger: messenger)
      .setMethodCallHandler { call, reply in
        reply(call.method == "isAvailable" ? true : FlutterMethodNotImplemented)
      }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let channel = FlutterMethodChannel(name: "\(Self.name)/\(viewId)", binaryMessenger: messenger)
    return AppleGlassNavigationView(frame: frame, arguments: args, channel: channel)
  }
}

@available(iOS 26.0, *)
private final class AppleGlassNavigationView: NSObject, FlutterPlatformView {
  private static let symbols = ["server.rack", "folder", "sparkles", "waveform.path.ecg", "antenna.radiowaves.left.and.right"]
  private let glass: UIVisualEffectView
  private let stack = UIStackView()
  private let channel: FlutterMethodChannel
  private let vertical: Bool
  private var tabs: [UIButton] = []
  private var settings: UIButton?

  init(frame: CGRect, arguments: Any?, channel: FlutterMethodChannel) {
    let config = arguments as? [String: Any] ?? [:]
    self.channel = channel
    vertical = config["vertical"] as? Bool ?? false
    let effect = UIGlassEffect(style: .regular)
    effect.isInteractive = true
    glass = UIVisualEffectView(effect: effect)
    super.init()

    glass.frame = frame
    glass.cornerConfiguration = .corners(radius: .fixed(vertical ? 20 : 29))
    stack.axis = vertical ? .vertical : .horizontal
    stack.distribution = vertical ? .fill : .fillEqually
    stack.spacing = vertical ? 4 : 0
    stack.translatesAutoresizingMaskIntoConstraints = false
    glass.contentView.addSubview(stack)

    let guide = glass.contentView.layoutMarginsGuide
    glass.contentView.layoutMargins = UIEdgeInsets(top: 6, left: 5, bottom: 6, right: 5)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      stack.topAnchor.constraint(equalTo: guide.topAnchor),
      stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
    ])

    for index in Self.symbols.indices {
      let button = UIButton(type: .system)
      button.addAction(UIAction { [weak self] _ in
        self?.channel.invokeMethod("select", arguments: index)
      }, for: .primaryActionTriggered)
      if vertical {
        button.heightAnchor.constraint(equalToConstant: 46).isActive = true
      }
      stack.addArrangedSubview(button)
      tabs.append(button)
    }

    if vertical {
      stack.addArrangedSubview(UIView())
      let button = UIButton(type: .system)
      button.heightAnchor.constraint(equalToConstant: 44).isActive = true
      button.addAction(UIAction { [weak self] _ in
        self?.channel.invokeMethod("settings", arguments: nil)
      }, for: .primaryActionTriggered)
      stack.addArrangedSubview(button)
      settings = button
    }

    update(config)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "update", let self, let config = call.arguments as? [String: Any] else {
        reply(FlutterMethodNotImplemented)
        return
      }
      self.update(config)
      reply(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { glass }

  private func update(_ config: [String: Any]) {
    guard let labels = config["labels"] as? [String], labels.count == tabs.count,
          let selected = config["selected"] as? Int else { return }
    let showLabels = config["showLabels"] as? Bool ?? false
    glass.overrideUserInterfaceStyle = config["dark"] as? Bool == true ? .dark : .light
    for (index, button) in tabs.enumerated() {
      configure(button, label: labels[index], symbol: Self.symbols[index],
                showLabel: showLabels, selected: index == selected)
    }
    if let settings, let label = config["settingsLabel"] as? String {
      configure(settings, label: label, symbol: "gearshape", showLabel: showLabels)
    }
  }

  private func configure(
    _ button: UIButton, label: String, symbol: String, showLabel: Bool, selected: Bool = false
  ) {
    var style: UIButton.Configuration = selected ? .tinted() : .plain()
    style.baseForegroundColor = selected ? .tintColor : .label
    style.image = UIImage(systemName: symbol)
    style.title = showLabel ? label : nil
    style.titleLineBreakMode = .byTruncatingTail
    style.imagePlacement = vertical ? .leading : .top
    style.imagePadding = vertical ? 6 : 2
    style.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 3, bottom: 2, trailing: 3)
    style.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .callout)
    style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
      var result = attributes
      result.font = UIFont.preferredFont(forTextStyle: .caption2)
      return result
    }
    button.configuration = style
    button.accessibilityLabel = label
    button.accessibilityTraits = selected ? [.button, .selected] : .button
  }
}
#endif
