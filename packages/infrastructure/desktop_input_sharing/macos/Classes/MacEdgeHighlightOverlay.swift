// Displays a non-activating, click-through blue edge highlight bar on a target
// macOS display while the user aligns cross-screen monitor positions.
import AppKit

final class MacEdgeHighlightOverlay {
  private var panel: NSPanel?
  private var hideWorkItem: DispatchWorkItem?
  private let barThickness: CGFloat = 10

  deinit {
    hide()
  }

  /// Shows or updates the blue edge highlight bar on the display matching
  /// [displayId] (falling back to the main display) along [edge] (`0=left`,
  /// `1=right`, `2=top`, `3=bottom`) covering normalized `[low, high]` in
  /// `[0, 65535]`, and auto-hides after [durationMs].
  func show(
    displayId: String?,
    edge: Int,
    low: Int,
    high: Int,
    durationMs: Int
  ) {
    let clampedLow = max(0, min(65535, low))
    let clampedHigh = max(clampedLow, min(65535, high))
    guard clampedHigh > clampedLow else {
      hide()
      return
    }
    guard let screen = resolveScreen(displayId: displayId) else {
      hide()
      return
    }
    let frame = computeFrame(
      screenFrame: screen.frame,
      edge: edge,
      low: CGFloat(clampedLow) / 65535.0,
      high: CGFloat(clampedHigh) / 65535.0
    )
    let overlay = ensurePanel(frame: frame)
    overlay.setFrame(frame, display: true)
    overlay.contentView?.frame = NSRect(origin: .zero, size: frame.size)
    overlay.contentView?.needsDisplay = true
    overlay.orderFrontRegardless()
    scheduleHide(durationMs: max(300, min(10000, durationMs)))
  }

  /// Immediately hides any visible highlight bar and cancels its timer.
  func hide() {
    hideWorkItem?.cancel()
    hideWorkItem = nil
    panel?.orderOut(nil)
  }

  private func scheduleHide(durationMs: Int) {
    hideWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.panel?.orderOut(nil)
      self?.hideWorkItem = nil
    }
    hideWorkItem = work
    DispatchQueue.main.asyncAfter(
      deadline: .now() + .milliseconds(durationMs),
      execute: work
    )
  }

  private func ensurePanel(frame: NSRect) -> NSPanel {
    if let existing = panel { return existing }
    let created = NSPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    created.isOpaque = false
    created.backgroundColor = .clear
    created.hasShadow = false
    created.ignoresMouseEvents = true
    created.hidesOnDeactivate = false
    created.level = .screenSaver
    created.collectionBehavior = [
      .canJoinAllSpaces,
      .fullScreenAuxiliary,
      .ignoresCycle,
    ]
    created.contentView = EdgeBarView(frame: NSRect(origin: .zero, size: frame.size))
    panel = created
    return created
  }

  private func resolveScreen(displayId: String?) -> NSScreen? {
    if let target = displayId, !target.isEmpty {
      for screen in NSScreen.screens {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
          let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        {
          if (CFUUIDCreateString(nil, uuid) as String) == target {
            return screen
          }
        }
      }
    }
    return NSScreen.main ?? NSScreen.screens.first
  }

  private func computeFrame(
    screenFrame: NSRect,
    edge: Int,
    low: CGFloat,
    high: CGFloat
  ) -> NSRect {
    let t = barThickness
    switch edge {
    case 0: // left (top-down low..high mapped to AppKit bottom-up y)
      let topY = screenFrame.maxY - low * screenFrame.height
      let bottomY = screenFrame.maxY - high * screenFrame.height
      return NSRect(
        x: screenFrame.minX,
        y: bottomY,
        width: t,
        height: max(t, topY - bottomY)
      )
    case 1: // right
      let topY = screenFrame.maxY - low * screenFrame.height
      let bottomY = screenFrame.maxY - high * screenFrame.height
      return NSRect(
        x: screenFrame.maxX - t,
        y: bottomY,
        width: t,
        height: max(t, topY - bottomY)
      )
    case 2: // top
      let x = screenFrame.minX + low * screenFrame.width
      let w = max(t, (high - low) * screenFrame.width)
      return NSRect(x: x, y: screenFrame.maxY - t, width: w, height: t)
    default: // bottom
      let x = screenFrame.minX + low * screenFrame.width
      let w = max(t, (high - low) * screenFrame.width)
      return NSRect(x: x, y: screenFrame.minY, width: w, height: t)
    }
  }
}

private final class EdgeBarView: NSView {
  override func draw(_ dirtyRect: NSRect) {
    NSColor.clear.setFill()
    dirtyRect.fill()
    let inset = bounds.insetBy(dx: 1, dy: 1)
    let radius = min(inset.width, inset.height) / 2
    let path = NSBezierPath(roundedRect: inset, xRadius: radius, yRadius: radius)
    NSColor(calibratedRed: 0.145, green: 0.498, blue: 1.0, alpha: 0.92).setFill()
    path.fill()
    NSColor(calibratedRed: 0.72, green: 0.88, blue: 1.0, alpha: 0.95).setStroke()
    path.lineWidth = 1.2
    path.stroke()
  }
}
