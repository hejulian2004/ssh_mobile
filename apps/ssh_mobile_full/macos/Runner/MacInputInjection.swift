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
  var timing = MacMotionTiming()
  var sent = MacMotionTiming()

  func motionStats() -> [Int] { sent.takeWindow() + timing.takeWindow() }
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
      timing.move(at: DispatchTime.now().uptimeNanoseconds)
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

  /// Map both sides of each physical modifier to its shared macOS flag.
  static func modifierMask(_ usage: Int32) -> CGEventFlags {
    switch usage {
    case 0xe0, 0xe4: .maskControl
    case 0xe1, 0xe5: .maskShift
    case 0xe2, 0xe6: .maskAlternate
    case 0xe3, 0xe7: .maskCommand
    case 0x39: .maskAlphaShift
    default: []
    }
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
    if event.type == .mouseMoved { flags.insert(.maskNonCoalesced) }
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

  /// Resolve the native icon and promise type using only the offered name.
  var contentType: UTType {
    let ext = (name as NSString).pathExtension.lowercased()
    return ext.isEmpty ? .data : UTType(filenameExtension: ext) ?? .data
  }
}

/// Hosts a floating non-activating panel at the pointer so the user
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

  /// Show the system file icon at the pointer without fetching a file body.
  func present(offerId: String, files: [MacDragPromiseFile]) {
    guard !files.isEmpty, panel == nil || activeView?.hasStartedDrag != true else { return }
    dismiss()
    let point = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
    let frame = Self.previewFrame(at: point, visible: screen.visibleFrame)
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
      frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height),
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
    if activeView?.hasStartedDrag != true { activeView = nil }
  }

  /// Keep the preview close to the pointer on any display, including negative origins.
  static func previewFrame(at point: CGPoint, visible: CGRect) -> CGRect {
    let width = min(152, visible.width)
    let height = min(100, visible.height)
    return CGRect(
      x: min(max(point.x - width / 2, visible.minX), visible.maxX - width),
      y: min(max(point.y - height * 0.6, visible.minY), visible.maxY - height),
      width: width, height: height)
  }
}

/// The user chooses the destination by dragging this native file promise.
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

  /// The label and icon must hand the drag gesture to the promise source.
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let hit = super.hitTest(point) else { return nil }
    return hit is NSButton ? hit : self
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func setupUI(isChinese: Bool) {
    let first = files[0]
    let icon = NSImageView(frame: NSRect(x: 46, y: 36, width: 60, height: 60))
    icon.image = NSWorkspace.shared.icon(for: first.contentType)
    icon.imageScaling = .scaleProportionallyUpOrDown
    addSubview(icon)

    let title = NSTextField(labelWithString: first.name)
    title.frame = NSRect(x: 3, y: 5, width: 146, height: 22)
    title.alignment = .center
    title.lineBreakMode = .byTruncatingMiddle
    title.font = .systemFont(ofSize: 13, weight: .medium)
    title.textColor = .alternateSelectedControlTextColor
    title.drawsBackground = true
    title.backgroundColor = .selectedContentBackgroundColor
    addSubview(title)
    if files.count > 1 {
      let count = NSTextField(labelWithString: String(files.count))
      count.frame = NSRect(x: 88, y: 33, width: 36, height: 20)
      count.alignment = .center
      count.drawsBackground = true
      count.backgroundColor = .controlAccentColor
      count.textColor = .alternateSelectedControlTextColor
      addSubview(count)
    }
    toolTip = isChinese ? "拖到目标文件夹后接收" : "Drag to a folder to receive"
    let closeBtn = NSButton(frame: NSRect(x: 120, y: 74, width: 24, height: 24))
    closeBtn.isBordered = false
    closeBtn.title = "✕"
    closeBtn.font = .systemFont(ofSize: 11, weight: .medium)
    closeBtn.target = self
    closeBtn.action = #selector(handleClose)
    addSubview(closeBtn)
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
      let fileType = file.contentType.identifier
      let provider = NSFilePromiseProvider(fileType: fileType, delegate: self)
      provider.userInfo = file
      let item = NSDraggingItem(pasteboardWriter: provider)
      let icon = NSWorkspace.shared.icon(for: file.contentType)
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
}


/// Aggregate motion cadence on the input thread. No positions or key data.
struct MacMotionTiming {
  private var previousMove: UInt64?
  private var previousPump: UInt64?
  private var moves = 0
  private var longest = 0
  private var pauses = 0
  private var pumpDelay = 0
  private var duration: UInt64 = 0

  mutating func endBurst() {
    previousMove = nil
    previousPump = nil
  }

  mutating func takeWindow() -> [Int] {
    defer { duration = 0 }
    return take() + [Int(duration / 1_000_000)]
  }

  mutating func move(at now: UInt64) {
    moves += 1
    defer { previousMove = now }
    guard let previousMove, now >= previousMove else { return }
    let ms = Int((now - previousMove) / 1_000_000)
    guard ms < 150 else { return }
    longest = max(longest, ms)
    if ms >= 20 { pauses += 1 }
  }

  mutating func pump(at now: UInt64) {
    defer { previousPump = now }
    guard let previousPump, now >= previousPump else { return }
    duration += now - previousPump
    pumpDelay = max(pumpDelay, Int((now - previousPump) / 1_000_000))
  }

  mutating func take() -> [Int] {
    defer { moves = 0; longest = 0; pauses = 0; pumpDelay = 0 }
    return [moves, longest, pauses, pumpDelay]
  }
}
