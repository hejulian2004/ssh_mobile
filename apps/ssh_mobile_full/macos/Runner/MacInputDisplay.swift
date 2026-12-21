// Enumerates macOS screens and chooses the local keyboard and mouse sharing target.
import AppKit
import CoreGraphics

struct MacInputDisplay: Equatable {
  let id: String
  let rect: CGRect
  let label: String
  let widthMm: Int
  let heightMm: Int
  let builtIn: Bool

  /// Snapshot AppKit on the main thread, ignoring transient invalid geometry.
  static func list() -> [MacInputDisplay] {
    NSScreen.screens.compactMap { screen in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
        let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
      else { return nil }
      let displayId = number.uint32Value
      let rect = CGDisplayBounds(displayId)
      guard rect.width > 0, rect.height > 0 else { return nil }
      let mm = CGDisplayScreenSize(displayId)
      return MacInputDisplay(
        id: CFUUIDCreateString(nil, uuid) as String,
        rect: rect,
        label: screen.localizedName,
        widthMm: mm.width.isFinite && mm.width > 0 ? Int(mm.width.rounded()) : 0,
        heightMm: mm.height.isFinite && mm.height > 0 ? Int(mm.height.rounded()) : 0,
        builtIn: CGDisplayIsBuiltin(displayId) != 0
      )
    }
  }

  /// Parks the local pointer in a corner away from the configured crossing edge.
  static func parkPoint(for rect: CGRect, edge: Int32) -> CGPoint {
    CGPoint(x: edge == 1 ? rect.minX : rect.maxX - 1, y: edge == 3 ? rect.minY : rect.maxY - 1)
  }

  /// Returns `true` when `point` touches the configured crossing edge within 2px.
  static func isAtEdge(_ point: CGPoint, rect: CGRect, edge: Int32) -> Bool {
    let (x, y) = (point.x.rounded(), point.y.rounded())
    let (inY, inX) = (y >= rect.minY - 2 && y <= rect.maxY + 2, x >= rect.minX - 2 && x <= rect.maxX + 2)
    switch edge {
    case 0: return inY && x <= rect.minX + 2
    case 1: return inY && x >= rect.maxX - 3
    case 2: return inX && y <= rect.minY + 2
    case 3: return inX && y >= rect.maxY - 3
    default: return false
    }
  }
}

extension MacInputDisplay {
  /// Only promote the preferred external display. Preserve system order for the others.
  static func ordered(_ screens: [Self], preferred: String?) -> [Self] {
    let external = screens.firstIndex { !$0.builtIn && $0.id == preferred }
      ?? screens.firstIndex { !$0.builtIn }
    guard let index = external, index != 0 else { return screens }
    var ordered = screens
    let target = ordered.remove(at: index)
    ordered.insert(target, at: 0)
    return ordered
  }

  /// Put the automatic target first without changing the native geometry indices.
  static func channelDisplays(preferred: String?) -> [[String: Any]] {
    ordered(list(), preferred: preferred).map { display in
      ["id": display.id, "label": display.label, "x": Int(display.rect.minX),
        "y": Int(display.rect.minY), "width": Int(display.rect.width),
        "height": Int(display.rect.height), "widthMm": display.widthMm, "heightMm": display.heightMm]
    }
  }
}
