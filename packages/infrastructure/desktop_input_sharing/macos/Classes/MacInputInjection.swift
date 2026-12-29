import AppKit
import CoreGraphics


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
  private static var backgroundCursorConfigured = false

  /// Allows `CGDisplayHideCursor` to hide the cursor even when this app is not
  /// the active foreground process (standard macOS mechanism used by KVM tools).
  private static func ensureBackgroundCursorHiding() {
    guard !backgroundCursorConfigured else { return }
    backgroundCursorConfigured = true
    typealias MainConnFn = @convention(c) () -> UInt32
    typealias SetPropFn = @convention(c) (UInt32, UInt32, CFString, CFTypeRef) -> Int32
    guard let handle = dlopen(nil, RTLD_NOW),
      let connSym = dlsym(handle, "CGSMainConnectionID"),
      let setSym = dlsym(handle, "CGSSetConnectionProperty")
    else { return }
    let mainConn = unsafeBitCast(connSym, to: MainConnFn.self)
    let setProp = unsafeBitCast(setSym, to: SetPropFn.self)
    let cid = mainConn()
    _ = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
  }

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
  func capture(_ active: Bool, parkAt: CGPoint? = nil, force: Bool = false) {
    if active {
      Self.ensureBackgroundCursorHiding()
      if CGAssociateMouseAndMouseCursorPosition(0) == .success { mouseDisassociated = true }
      if let parkAt { CGWarpMouseCursorPosition(parkAt) }
      if !cursorHidden { cursorHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success }
    } else {
      if cursorHidden { CGDisplayShowCursor(CGMainDisplayID()); cursorHidden = false }
      if mouseDisassociated || force {
        CGAssociateMouseAndMouseCursorPosition(1)
        mouseDisassociated = false
      }
    }
  }

  /// Parks and hides the local macOS cursor while the shared pointer is on the
  /// peer (Standby), keeping local mouse association active so touching the Mac
  /// trackpad/mouse wakes the cursor immediately.
  func parkAway(at parkAt: CGPoint?) {
    Self.ensureBackgroundCursorHiding()
    if let parkAt {
      CGWarpMouseCursorPosition(parkAt)
      // Cancel macOS's 250ms post-warp suppression so touching the trackpad
      // immediately after the peer leaves responds without lag.
      CGAssociateMouseAndMouseCursorPosition(1)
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
    position = point
    CGWarpMouseCursorPosition(point)
    // Re-associating immediately after CGWarpMouseCursorPosition cancels
    // macOS's default 250ms post-warp local input suppression interval so the
    // trackpad/mouse responds with zero edge stickiness on return.
    CGAssociateMouseAndMouseCursorPosition(1)
    mouseDisassociated = false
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

  /// Recreate a suppressed physical press. Its real up will bypass suppression.
  func pressHeldPhysicalLeft() -> Bool {
    guard let point = CGEvent(source: nil)?.location,
      let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
        mouseCursorPosition: point, mouseButton: .left) else { return false }
    event.setIntegerValueField(.mouseEventClickState, value: 1)
    post(event)
    return true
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
