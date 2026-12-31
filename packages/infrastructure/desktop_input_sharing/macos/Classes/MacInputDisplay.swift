// Enumerates macOS screens, chooses the sharing target, and applies safe
// validated OS display origin transactions with rollback support.
import AppKit
import CoreGraphics
import ImageIO

/// Snapshot of one connected macOS monitor and its CoreGraphics geometry.
struct MacInputDisplay: Equatable {
  let cgDisplayId: CGDirectDisplayID
  let id: String
  let rect: CGRect
  let label: String
  let widthMm: Int
  let heightMm: Int
  let builtIn: Bool
  let primary: Bool

  /// Target origin requested for a single connected display.
  struct OriginTarget: Equatable {
    let id: String
    let x: Int32
    let y: Int32
  }

  /// Immutable rollback entry binding a CoreGraphics display ID to its origin.
  struct OriginSnapshot: Equatable {
    let cgDisplayId: CGDirectDisplayID
    let x: Int32
    let y: Int32
  }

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
        cgDisplayId: displayId,
        id: CFUUIDCreateString(nil, uuid) as String,
        rect: rect,
        label: screen.localizedName,
        widthMm: mm.width.isFinite && mm.width > 0 ? Int(mm.width.rounded()) : 0,
        heightMm: mm.height.isFinite && mm.height > 0 ? Int(mm.height.rounded()) : 0,
        builtIn: CGDisplayIsBuiltin(displayId) != 0,
        primary: CGDisplayIsMain(displayId) != 0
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

  /// Encodes downscaled JPEG wallpaper thumbnails (`<= 64 KB`) per connected
  /// display ID, omitting monitors whose wallpaper is unavailable or dynamic.
  static func wallpaperThumbnails() -> [String: Data] {
    var result: [String: Data] = [:]
    let workspace = NSWorkspace.shared
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: 280,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    for screen in NSScreen.screens {
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
        let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
        let url = workspace.desktopImageURL(for: screen),
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      else { continue }
      let rep = NSBitmapImageRep(cgImage: cgImage)
      guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72]),
        !jpeg.isEmpty, jpeg.count <= 65_536
      else { continue }
      result[CFUUIDCreateString(nil, uuid) as String] = jpeg
    }
    return result
  }

  /// Put the automatic target first without changing the native geometry indices.
  static func channelDisplays(preferred: String?) -> [[String: Any]] {
    ordered(list(), preferred: preferred).map { display in
      [
        "id": display.id,
        "label": display.label,
        "x": Int(display.rect.minX.rounded()),
        "y": Int(display.rect.minY.rounded()),
        "width": Int(display.rect.width.rounded()),
        "height": Int(display.rect.height.rounded()),
        "widthMm": display.widthMm,
        "heightMm": display.heightMm,
        "isPrimary": display.primary,
      ]
    }
  }

  /// Parses MethodChannel display target maps strictly, rejecting malformed input.
  static func parseTargets(_ raw: Any?) -> [OriginTarget]? {
    guard let list = raw as? [[String: Any]], !list.isEmpty, list.count <= 16 else {
      return nil
    }
    var targets: [OriginTarget] = []
    targets.reserveCapacity(list.count)
    for item in list {
      guard let id = item["id"] as? String, !id.isEmpty,
        let xNum = item["x"] as? NSNumber,
        let yNum = item["y"] as? NSNumber
      else { return nil }
      let x = xNum.int64Value
      let y = yNum.int64Value
      guard x >= -100_000, x <= 100_000, y >= -100_000, y <= 100_000 else {
        return nil
      }
      targets.append(OriginTarget(id: id, x: Int32(x), y: Int32(y)))
    }
    return targets
  }

  /// Validates that `targets` match `current` exactly, keep primary at `(0, 0)`,
  /// contain no overlaps, and form a single edge-connected component.
  static func validateOrigins(
    current: [Self],
    targets: [OriginTarget]
  ) -> String? {
    guard !current.isEmpty, current.count == targets.count else { return "stale" }
    var currentById: [String: Self] = [:]
    for screen in current { currentById[screen.id] = screen }
    var targetRects: [(screen: Self, x: Int64, y: Int64, w: Int64, h: Int64)] = []
    var seen: Set<String> = []
    var primaryIndex: Int?
    for target in targets {
      guard seen.insert(target.id).inserted else { return "invalid" }
      guard let screen = currentById[target.id] else { return "stale" }
      if target.x < -100_000 || target.x > 100_000 || target.y < -100_000 || target.y > 100_000 {
        return "invalid"
      }
      if screen.primary {
        if target.x != 0 || target.y != 0 { return "invalid" }
        primaryIndex = targetRects.count
      }
      targetRects.append((
        screen: screen,
        x: Int64(target.x),
        y: Int64(target.y),
        w: Int64(screen.rect.width.rounded()),
        h: Int64(screen.rect.height.rounded())
      ))
    }
    guard let root = primaryIndex else { return "stale" }
    // Check pairwise non-overlap and build edge adjacency for BFS connectivity.
    for i in 0..<targetRects.count {
      let a = targetRects[i]
      for j in (i + 1)..<targetRects.count {
        let b = targetRects[j]
        let overlapsX = a.x < b.x + b.w && b.x < a.x + a.w
        let overlapsY = a.y < b.y + b.h && b.y < a.y + a.h
        if overlapsX && overlapsY { return "invalid" }
      }
    }
    var visited: Set<Int> = [root]
    var queue: [Int] = [root]
    while !queue.isEmpty {
      let idx = queue.removeFirst()
      let a = targetRects[idx]
      for next in 0..<targetRects.count where !visited.contains(next) {
        let b = targetRects[next]
        let touchesX = (a.x + a.w == b.x || b.x + b.w == a.x) && a.y < b.y + b.h && b.y < a.y + a.h
        let touchesY = (a.y + a.h == b.y || b.y + b.h == a.y) && a.x < b.x + b.w && b.x < a.x + a.w
        if touchesX || touchesY {
          visited.insert(next)
          queue.append(next)
        }
      }
    }
    return visited.count == targetRects.count ? nil : "invalid"
  }

  /// Applies validated origins atomically via CoreGraphics and returns the
  /// previous rollback snapshot on success.
  static func applyOrigins(
    current: [Self],
    targets: [OriginTarget]
  ) -> (outcome: String, snapshot: [OriginSnapshot]?) {
    if let err = validateOrigins(current: current, targets: targets) {
      return (err, nil)
    }
    var currentById: [String: Self] = [:]
    for screen in current { currentById[screen.id] = screen }
    let snapshot = current.map {
      OriginSnapshot(
        cgDisplayId: $0.cgDisplayId,
        x: Int32($0.rect.minX.rounded()),
        y: Int32($0.rect.minY.rounded())
      )
    }
    let updates: [OriginSnapshot] = targets.compactMap { target in
      guard let screen = currentById[target.id], !screen.primary else { return nil }
      return OriginSnapshot(cgDisplayId: screen.cgDisplayId, x: target.x, y: target.y)
    }
    return commitOrigins(updates) ? ("ok", snapshot) : ("failed", nil)
  }

  /// Restores a previously captured CoreGraphics origin snapshot atomically.
  static func restoreOrigins(_ snapshot: [OriginSnapshot]) -> Bool {
    let updates = snapshot.filter { CGDisplayIsMain($0.cgDisplayId) == 0 }
    return commitOrigins(updates)
  }

  /// Commits one CoreGraphics origin transaction permanently, cancelling on error.
  private static func commitOrigins(_ updates: [OriginSnapshot]) -> Bool {
    guard !updates.isEmpty else { return true }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let config else {
      return false
    }
    for entry in updates {
      if CGConfigureDisplayOrigin(config, entry.cgDisplayId, entry.x, entry.y) != .success {
        CGCancelDisplayConfiguration(config)
        return false
      }
    }
    // CGCompleteDisplayConfiguration always consumes and releases `config`,
    // even on error, so never call CGCancelDisplayConfiguration afterwards.
    return CGCompleteDisplayConfiguration(config, .permanently) == .success
  }
}
