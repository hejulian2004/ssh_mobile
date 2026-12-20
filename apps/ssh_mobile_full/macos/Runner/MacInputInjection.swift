import AppKit
import CoreGraphics
import UniformTypeIdentifiers

/// Tracks only the input injected by this session. Local physical key state
/// never participates in the release list.
final class MacInputInjection {
  static let marker: Int64 = 0x53534d494e50
  private let nativeKeys: [Int32: Int32]
  private var keys: Set<Int32> = []
  private var buttons: Set<Int32> = []
  private var position = CGPoint.zero
  private var click = (time: -100.0, position: CGPoint.zero, button: Int32(0), count: Int64(0))
  private var cursorHidden = false
  private var mouseDisassociated = false

  init(nativeKeys: [Int32: Int32]) { self.nativeKeys = nativeKeys }

  func action(_ event: [Int32]) -> Bool {
    let a = event[1]
    let b = event[2]
    switch event[0] {
    case 6:
      release()
    case 7:
      let next = CGPoint(x: Int(a), y: Int(b))
      let dragging = buttons.min()
      let type: CGEventType = switch dragging {
      case 1: .leftMouseDragged
      case 2: .rightMouseDragged
      case .some: .otherMouseDragged
      case nil: .mouseMoved
      }
      position = next
      guard let move = CGEvent(mouseEventSource: nil, mouseType: type,
        mouseCursorPosition: next, mouseButton: mouseButton(dragging ?? 1)) else { return false }
      post(move)
    case 8:
      guard button(a, down: b == 1) else { return false }
    case 9:
      guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
        wheel1: b, wheel2: a, wheel3: 0) else { return false }
      post(event)
    case 10:
      guard key(a, down: b == 1) else { return false }
    default: return false
    }
    return true
  }

  /// Freezes and hides/parks the local macOS cursor while controlling a remote
  /// machine, and restores mouse association and visibility upon returning.
  func capture(_ active: Bool, parkAt: CGPoint? = nil) {
    if active {
      if CGAssociateMouseAndMouseCursorPosition(0) == .success { mouseDisassociated = true }
      if let parkAt { CGWarpMouseCursorPosition(parkAt) }
      if !cursorHidden { cursorHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success }
    } else {
      if cursorHidden { CGDisplayShowCursor(CGMainDisplayID()); cursorHidden = false }
      if mouseDisassociated { CGAssociateMouseAndMouseCursorPosition(1); mouseDisassociated = false }
    }
  }

  /// Parks and hides the local macOS cursor while the shared pointer is on the
  /// peer (Standby), keeping local mouse association active so touching the Mac
  /// trackpad/mouse wakes the cursor immediately.
  func parkAway(at parkAt: CGPoint?) {
    if let parkAt {
      CGWarpMouseCursorPosition(parkAt)
    }
    if !cursorHidden {
      cursorHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
    }
  }

  /// Restores cursor visibility when local physical input occurs during Standby.
  func unhideCursor() {
    if cursorHidden {
      CGDisplayShowCursor(CGMainDisplayID())
      cursorHidden = false
    }
  }

  func anchor(_ point: CGPoint) {
    CGWarpMouseCursorPosition(point)
  }

  func release() {
    for usage in keys.sorted() { _ = key(usage, down: false) }
    for index in buttons.sorted() { _ = button(index, down: false) }
    keys.removeAll()
    buttons.removeAll()
    click.time = -100
  }

  private func key(_ usage: Int32, down: Bool) -> Bool {
    // A key unsupported by the target layout has no platform equivalent.
    guard let code = nativeKeys[usage] else { return true }
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down) else {
      return false
    }
    if down {
      let inserted = keys.insert(usage).inserted
      if !inserted { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
    } else if keys.remove(usage) == nil { return true }
    if (0xe0...0xe7).contains(usage) { event.type = .flagsChanged }
    post(event, keyCode: CGKeyCode(code))
    return true
  }

  private func mouseButton(_ index: Int32) -> CGMouseButton {
    CGMouseButton(rawValue: UInt32(clamping: index - 1)) ?? .center
  }

  private func button(_ index: Int32, down: Bool) -> Bool {
    if !down && !buttons.contains(index) { return true }
    let type: CGEventType = switch (index, down) {
    case (1, true): .leftMouseDown
    case (1, false): .leftMouseUp
    case (2, true): .rightMouseDown
    case (2, false): .rightMouseUp
    case (_, true): .otherMouseDown
    default: .otherMouseUp
    }
    guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
      mouseCursorPosition: position, mouseButton: mouseButton(index)) else { return false }
    if down {
      buttons.insert(index)
      let now = ProcessInfo.processInfo.systemUptime
      let repeatClick = click.button == index && now - click.time <= NSEvent.doubleClickInterval
        && abs(position.x - click.position.x) < 5 && abs(position.y - click.position.y) < 5
      click = (now, position, index, repeatClick ? min(click.count + 1, 3) : 1)
    } else { buttons.remove(index) }
    event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(index - 1))
    event.setIntegerValueField(.mouseEventClickState, value: click.count)
    post(event)
    return true
  }

  /// Rebuild only the shared modifiers and the intrinsic macOS arrow flags.
  /// Copying all source flags would mix in keys pressed on the receiving Mac.
  static func keyboardFlags(code: CGKeyCode?, keys: Set<Int32>) -> CGEventFlags {
    var flags: CGEventFlags = []
    if keys.contains(0xe0) || keys.contains(0xe4) { flags.insert(.maskControl) }
    if keys.contains(0xe1) || keys.contains(0xe5) { flags.insert(.maskShift) }
    if keys.contains(0xe2) || keys.contains(0xe6) { flags.insert(.maskAlternate) }
    if keys.contains(0xe3) || keys.contains(0xe7) { flags.insert(.maskCommand) }
    if let code, (123...126).contains(code) {
      flags.formUnion([.maskNumericPad, .maskSecondaryFn])
    }
    return flags
  }

  private func post(_ event: CGEvent, keyCode: CGKeyCode? = nil) {
    var flags = Self.keyboardFlags(code: keyCode, keys: keys)
    if CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) { flags.insert(.maskAlphaShift) }
    event.flags = flags
    event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
    event.post(tap: .cghidEventTap)
  }
}

/// Metadata for one file offered in a cross-screen drag promise.
struct MacDragPromiseFile {
  let index: Int
  let name: String
  let size: Int64
}

/// Hosts a floating non-activating panel at the shared screen edge so the user
/// can drag native macOS file icons (`NSFilePromiseProvider`) directly onto
/// Desktop, Finder folders, or any app; transfer starts only upon drop.
final class MacDragPromiseHost: NSObject {
  typealias FulfillHandler = (
    _ offerId: String,
    _ fileIndex: Int,
    _ targetPath: String,
    _ completion: @escaping (Bool) -> Void
  ) -> Void

  private var panel: NSPanel?
  private var dismissTimer: Timer?
  private var activeView: DragPromiseCardView?
  private let isChinese: Bool
  private let onFulfill: FulfillHandler

  init(isChinese: Bool, onFulfill: @escaping FulfillHandler) {
    self.isChinese = isChinese
    self.onFulfill = onFulfill
    super.init()
  }

  /// Displays the floating drag card near the cursor so the user can grab it
  /// with a real mouseDown + drag onto Desktop or any Finder folder without
  /// risking an AppKit modal drag deadlock.
  func present(
    offerId: String,
    files: [MacDragPromiseFile],
    displayRect: CGRect?,
    edge: Int32
  ) {
    guard !files.isEmpty else { return }
    dismiss()

    let width: CGFloat = 286
    let height: CGFloat = 76
    let frame = panelFrame(
      width: width,
      height: height,
      displayRect: displayRect,
      edge: edge
    )

    let panel = NSPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.isMovable = false

    let card = DragPromiseCardView(
      frame: NSRect(x: 0, y: 0, width: width, height: height),
      offerId: offerId,
      files: files,
      isChinese: isChinese,
      onDragBegan: { [weak self] in self?.fadePanelForDrag() },
      onDragEnded: { [weak self] in self?.dismiss() },
      onClose: { [weak self] in self?.dismiss() },
      onFulfill: onFulfill
    )
    panel.contentView = card
    panel.alphaValue = 1.0
    panel.orderFrontRegardless()
    self.panel = panel
    self.activeView = card

    dismissTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
      self?.dismiss()
    }
  }

  /// Keeps the host panel ordered in (transparent) while `NSDraggingSession`
  /// is active; ordering out before drag ends aborts the AppKit drag session.
  private func fadePanelForDrag() {
    dismissTimer?.invalidate()
    dismissTimer = nil
    panel?.alphaValue = 0.0
  }

  /// Closes the floating panel and cancels the auto-dismiss timer.
  func dismiss() {
    dismissTimer?.invalidate()
    dismissTimer = nil
    panel?.orderOut(nil)
    panel = nil
  }

  /// Computes a Cocoa-coordinate frame tucked just inside the crossing edge.
  private func panelFrame(
    width: CGFloat,
    height: CGFloat,
    displayRect: CGRect?,
    edge: Int32
  ) -> NSRect {
    let mouse = NSEvent.mouseLocation
    let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame
      ?? NSScreen.main?.visibleFrame
      ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let margin: CGFloat = 20
    var x = mouse.x - width / 2
    var y = mouse.y - height / 2
    switch edge {
    case 0: x = screenFrame.minX + margin
    case 1: x = screenFrame.maxX - width - margin
    case 2: y = screenFrame.maxY - height - margin
    case 3: y = screenFrame.minY + margin
    default: break
    }
    x = min(max(x, screenFrame.minX + margin), screenFrame.maxX - width - margin)
    y = min(max(y, screenFrame.minY + margin), screenFrame.maxY - height - margin)
    return NSRect(x: x, y: y, width: width, height: height)
  }
}

/// Interactive frosted-glass card that begins an AppKit `NSDraggingSession`
/// backed by `NSFilePromiseProvider` when the user drags it.
private final class DragPromiseCardView: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
  private let offerId: String
  private let files: [MacDragPromiseFile]
  private let onDragBegan: () -> Void
  private let onDragEnded: () -> Void
  private let onClose: () -> Void
  private let onFulfill: MacDragPromiseHost.FulfillHandler
  private let promiseQueue = OperationQueue()
  private var mouseDownPoint: NSPoint?
  private var dragStarted = false

  /// Whether `beginDraggingSession` has already started for this card.
  var hasStartedDrag: Bool { dragStarted }

  init(
    frame: NSRect,
    offerId: String,
    files: [MacDragPromiseFile],
    isChinese: Bool,
    onDragBegan: @escaping () -> Void,
    onDragEnded: @escaping () -> Void,
    onClose: @escaping () -> Void,
    onFulfill: @escaping MacDragPromiseHost.FulfillHandler
  ) {
    self.offerId = offerId
    self.files = files
    self.onDragBegan = onDragBegan
    self.onDragEnded = onDragEnded
    self.onClose = onClose
    self.onFulfill = onFulfill
    super.init(frame: frame)
    setupUI(isChinese: isChinese)
  }

  required init?(coder: NSCoder) { nil }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func setupUI(isChinese: Bool) {
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.masksToBounds = true

    let effect = NSVisualEffectView(frame: bounds)
    effect.material = .hudWindow
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 14
    effect.layer?.borderWidth = 1
    effect.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
    addSubview(effect)

    let first = files[0]
    let ext = URL(fileURLWithPath: first.name).pathExtension
    let icon = Self.fileIcon(forExtension: ext)
    let iconView = NSImageView(frame: NSRect(x: 14, y: 18, width: 40, height: 40))
    iconView.image = icon
    effect.addSubview(iconView)

    let titleText: String
    if files.count == 1 {
      titleText = first.name
    } else {
      titleText = isChinese
        ? "\(first.name) 等 \(files.count) 个文件"
        : "\(first.name) +\(files.count - 1) more"
    }
    let totalBytes = files.reduce(Int64(0)) { $0 + $1.size }
    let sizeText = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)

    let titleLabel = NSTextField(labelWithString: titleText)
    titleLabel.frame = NSRect(x: 62, y: 40, width: 188, height: 20)
    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingMiddle
    effect.addSubview(titleLabel)

    let hint = isChinese
      ? "\(sizeText) · 按住拖到桌面或文件夹"
      : "\(sizeText) · Drag to Desktop or Finder"
    let subLabel = NSTextField(labelWithString: hint)
    subLabel.frame = NSRect(x: 62, y: 18, width: 196, height: 18)
    subLabel.font = .systemFont(ofSize: 11)
    subLabel.textColor = .secondaryLabelColor
    subLabel.lineBreakMode = .byTruncatingTail
    effect.addSubview(subLabel)

    let closeBtn = NSButton(frame: NSRect(x: bounds.width - 28, y: bounds.height - 28, width: 20, height: 20))
    closeBtn.isBordered = false
    closeBtn.title = "✕"
    closeBtn.font = .systemFont(ofSize: 11, weight: .medium)
    closeBtn.target = self
    closeBtn.action = #selector(handleClose)
    effect.addSubview(closeBtn)
  }

  @objc private func handleClose() { onClose() }

  override func mouseDown(with event: NSEvent) {
    mouseDownPoint = convert(event.locationInWindow, from: nil)
    dragStarted = false
  }

  override func mouseDragged(with event: NSEvent) {
    guard !dragStarted, let origin = mouseDownPoint else { return }
    let current = convert(event.locationInWindow, from: nil)
    if hypot(current.x - origin.x, current.y - origin.y) < 3 { return }
    beginDrag(at: current, event: event)
  }

  /// Starts the AppKit `NSDraggingSession` for all offered files at [point].
  func beginDrag(at point: NSPoint, event: NSEvent) {
    guard !dragStarted else { return }
    dragStarted = true
    var items: [NSDraggingItem] = []
    for (offset, file) in files.enumerated() {
      let ext = URL(fileURLWithPath: file.name).pathExtension
      let fileType = Self.utiString(forExtension: ext)
      let provider = NSFilePromiseProvider(fileType: fileType, delegate: self)
      provider.userInfo = file
      let item = NSDraggingItem(pasteboardWriter: provider)
      let icon = Self.fileIcon(forExtension: ext)
      let iconRect = NSRect(
        x: point.x - 24 + CGFloat(offset * 4),
        y: point.y - 24 - CGFloat(offset * 4),
        width: 48,
        height: 48
      )
      item.setDraggingFrame(iconRect, contents: icon)
      items.append(item)
    }
    beginDraggingSession(with: items, event: event, source: self)
    onDragBegan()
  }

  func draggingSession(
    _ session: NSDraggingSession,
    endedAt screenPoint: NSPoint,
    operation: NSDragOperation
  ) {
    onDragEnded()
  }

  func draggingSession(
    _ session: NSDraggingSession,
    sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    .copy
  }

  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    fileNameForType fileType: String
  ) -> String {
    (filePromiseProvider.userInfo as? MacDragPromiseFile)?.name ?? "shared_file"
  }

  func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
    promiseQueue
  }

  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    writePromiseTo url: URL,
    completionHandler: @escaping (Error?) -> Void
  ) {
    guard let file = filePromiseProvider.userInfo as? MacDragPromiseFile else {
      completionHandler(NSError(domain: "ssh_mobile.drag", code: 1))
      return
    }
    // Stream directly into Finder's promised destination URL so Finder can
    // atomically finalize the file on Desktop or in any target folder.
    DispatchQueue.main.async { [offerId, onFulfill] in
      onFulfill(offerId, file.index, url.path) { ok in
        let exists = FileManager.default.fileExists(atPath: url.path)
        if ok && exists {
          completionHandler(nil)
        } else {
          completionHandler(NSError(domain: "ssh_mobile.drag", code: 2))
        }
      }
    }
  }

  private static func utiString(forExtension ext: String) -> String {
    if #available(macOS 11.0, *) {
      if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
        return type.identifier
      }
      return UTType.data.identifier
    }
    return "public.data"
  }

  private static func fileIcon(forExtension ext: String) -> NSImage {
    let type = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? UTType.data)
    return NSWorkspace.shared.icon(for: type)
  }
}
