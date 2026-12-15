import AppKit
import CoreGraphics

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

  func capture(_ active: Bool) {
    if active && !cursorHidden {
      cursorHidden = CGDisplayHideCursor(CGMainDisplayID()) == .success
    } else if !active && cursorHidden {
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
    post(event)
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

  private func post(_ event: CGEvent) {
    var flags: CGEventFlags = []
    if keys.contains(0xe0) || keys.contains(0xe4) { flags.insert(.maskControl) }
    if keys.contains(0xe1) || keys.contains(0xe5) { flags.insert(.maskShift) }
    if keys.contains(0xe2) || keys.contains(0xe6) { flags.insert(.maskAlternate) }
    if keys.contains(0xe3) || keys.contains(0xe7) { flags.insert(.maskCommand) }
    if CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) { flags.insert(.maskAlphaShift) }
    event.flags = flags
    event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
    event.post(tap: .cghidEventTap)
  }
}
