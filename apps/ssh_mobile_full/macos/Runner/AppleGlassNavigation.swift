import AppKit
import FlutterMacOS

#if compiler(>=6.2)
@available(macOS 26.0, *)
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

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let channel = FlutterMethodChannel(name: "\(Self.name)/\(viewId)", binaryMessenger: messenger)
    return AppleGlassNavigationView(arguments: args, channel: channel)
  }
}

@available(macOS 26.0, *)
private final class AppleGlassNavigationView: NSGlassEffectView {
  private static let symbols = ["server.rack", "folder", "sparkles", "waveform.path.ecg", "antenna.radiowaves.left.and.right"]
  private let channel: FlutterMethodChannel
  private let stack = NSStackView()
  private var tabs: [NSButton] = []
  private let settings = NSButton()

  init(arguments: Any?, channel: FlutterMethodChannel) {
    self.channel = channel
    super.init(frame: .zero)
    cornerRadius = 20
#if compiler(>=6.4)
    if #available(macOS 27.0, *) {
      effectIsInteractive = true
    }
#endif

    let content = NSView()
    contentView = content
    content.translatesAutoresizingMaskIntoConstraints = false
    stack.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(stack)
    stack.orientation = .vertical
    stack.distribution = .fill
    stack.spacing = 4

    for index in Self.symbols.indices {
      let button = NSButton()
      button.target = self
      button.action = #selector(selectTab(_:))
      button.tag = index
      button.setButtonType(.momentaryPushIn)
      button.heightAnchor.constraint(equalToConstant: 36).isActive = true
      stack.addArrangedSubview(button)
      button.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
      tabs.append(button)
    }

    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .vertical)
    stack.addArrangedSubview(spacer)
    settings.target = self
    settings.action = #selector(openSettings)
    settings.heightAnchor.constraint(equalToConstant: 36).isActive = true
    stack.addArrangedSubview(settings)
    settings.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: leadingAnchor),
      content.trailingAnchor.constraint(equalTo: trailingAnchor),
      content.topAnchor.constraint(equalTo: topAnchor),
      content.bottomAnchor.constraint(equalTo: bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 6),
      stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -6),
      stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
      stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
    ])

    update(arguments as? [String: Any] ?? [:])
    channel.setMethodCallHandler { [weak self] call, reply in
      guard call.method == "update", let self, let config = call.arguments as? [String: Any] else {
        reply(FlutterMethodNotImplemented)
        return
      }
      self.update(config)
      reply(nil)
    }
  }

  required init?(coder: NSCoder) { nil }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  @objc private func selectTab(_ sender: NSButton) {
    channel.invokeMethod("select", arguments: sender.tag)
  }

  @objc private func openSettings() {
    channel.invokeMethod("settings", arguments: nil)
  }

  private func update(_ config: [String: Any]) {
    guard let labels = config["labels"] as? [String], labels.count == tabs.count,
          let selected = config["selected"] as? Int else { return }
    appearance = NSAppearance(named: config["dark"] as? Bool == true ? .darkAqua : .aqua)
    let showLabels = config["showLabels"] as? Bool ?? false
    for (index, button) in tabs.enumerated() {
      configure(button, label: labels[index], symbol: Self.symbols[index],
                showLabel: showLabels, selected: index == selected)
    }
    if let label = config["settingsLabel"] as? String {
      configure(settings, label: label, symbol: "gearshape", showLabel: showLabels)
    }
  }

  private func configure(
    _ button: NSButton, label: String, symbol: String, showLabel: Bool, selected: Bool = false
  ) {
    button.bezelStyle = .inline
    button.isBordered = selected
    button.contentTintColor = selected ? .controlAccentColor : .labelColor
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    button.imagePosition = showLabel ? .imageLeading : .imageOnly
    button.title = showLabel ? label : ""
    button.toolTip = label
    button.setAccessibilityLabel(label)
    button.setAccessibilitySelected(selected)
  }
}
#endif
