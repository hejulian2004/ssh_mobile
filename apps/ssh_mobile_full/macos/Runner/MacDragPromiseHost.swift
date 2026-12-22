// Hand off a still-held cross-screen drag to AppKit without fetching any file bodies.
import AppKit
import UniformTypeIdentifiers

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

enum MacDragHoldMode: Equatable { case receiving, returnThenLocal, local, none }

enum MacDragHoldPolicy {
  /// Local resumption requires a physical press suppressed by this session.
  static func mode(phase: Int32, localLeftHeld: Bool) -> MacDragHoldMode {
    switch phase {
    case 6: return .receiving
    case 5: return localLeftHeld ? .returnThenLocal : .none
    case 3, 7: return localLeftHeld ? .local : .none
    default: return .none
    }
  }
}

/// A transient, non-activating target owns only the initial mouse-down.
final class MacDragPromiseHost: NSObject {
  typealias FulfillHandler = (String, Int, String, @escaping (Bool) -> Void) -> Void
  private let onFulfill: FulfillHandler
  private var panel: NSPanel?
  private var timeout: Timer?
  var active: Bool { panel != nil }

  /// Keep the channel callback alive independently of the catcher window.
  init(onFulfill: @escaping FulfillHandler) {
    self.onFulfill = onFulfill
  }

  /// Fit the entire hit target on the current monitor, including negative origins.
  static func catcherFrame(at point: CGPoint, visible: CGRect) -> CGRect {
    let width = min(96, visible.width), height = min(96, visible.height)
    return CGRect(x: min(max(point.x - width / 2, visible.minX), visible.maxX - width),
                  y: min(max(point.y - height / 2, visible.minY), visible.maxY - height),
                  width: width, height: height)
  }

  /// Resolve the actual pointer after returning focus and before posting a press.
  func begin(offerId: String, files: [MacDragPromiseFile],
             prepare: () -> MacDragHoldMode, press: (MacDragHoldMode) -> Bool) {
    guard !active, !files.isEmpty else { return }
    let mode = prepare()
    let point = NSEvent.mouseLocation
    guard mode == .receiving || mode == .local,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
    let frame = Self.catcherFrame(at: point, visible: screen.frame)
    let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = NSColor.black.withAlphaComponent(0.01)
    window.hasShadow = false
    window.level = .screenSaver
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.hidesOnDeactivate = false
    window.isMovable = false
    let source = MacPromiseSource(offerId: offerId, files: files, onFulfill: onFulfill)
    // Keep AppKit's source ordered in until the native session has finished.
    source.onBegan = { [weak self, weak window] in
      self?.timeout?.invalidate()
      window?.ignoresMouseEvents = true
      window?.alphaValue = 0
    }
    source.onEnded = { [weak self, weak window] in
      if self?.panel === window { self?.dismiss() }
    }
    window.contentView = source
    panel = window
    window.orderFrontRegardless()
    guard window.frame.contains(NSEvent.mouseLocation), press(mode) else { dismiss(); return }
    // A missed press must never intercept a later click.
    let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in self?.dismiss() }
    timeout = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  /// Cancel a pending press or remove the source on session teardown.
  func dismiss() {
    timeout?.invalidate()
    timeout = nil
    panel?.orderOut(nil)
    panel = nil
  }
}

/// Promises survive the source window because Finder can request them after drop.
final class MacPromiseSource: NSView, NSDraggingSource, NSFilePromiseProviderDelegate {
  private let offerId: String
  private let files: [MacDragPromiseFile]
  private let onFulfill: MacDragPromiseHost.FulfillHandler
  private let promiseQueue = OperationQueue()
  var onBegan: (() -> Void)?
  var onEnded: (() -> Void)?

  /// Retain only metadata and a deferred transfer callback.
  init(offerId: String, files: [MacDragPromiseFile], onFulfill: @escaping MacDragPromiseHost.FulfillHandler) {
    self.offerId = offerId
    self.files = files
    self.onFulfill = onFulfill
    super.init(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
  }

  /// This transient view is never loaded from an archive.
  required init?(coder: NSCoder) { nil }

  /// The first click belongs to the drag even if Finder is still active.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  /// Start immediately on the marked event. Never consume a later human click as an offer.
  override func mouseDown(with event: NSEvent) {
    guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) == MacInputInjection.marker,
      let start = onBegan else { return }
    onBegan = nil
    let items = draggingItems(at: convert(event.locationInWindow, from: nil))
    let session = beginDraggingSession(with: items, event: event, source: self)
    session.draggingFormation = .pile
    start()
  }

  /// Resolve Finder icons from extensions only. Each provider keeps its weak delegate alive.
  func draggingItems(at point: CGPoint) -> [NSDraggingItem] {
    files.map { file in
      let provider = NSFilePromiseProvider(fileType: file.contentType.identifier, delegate: self)
      provider.userInfo = (file, self)
      let item = NSDraggingItem(pasteboardWriter: provider)
      let rect = NSRect(x: point.x - 32, y: point.y - 32, width: 64, height: 64)
      item.setDraggingFrame(rect, contents: NSWorkspace.shared.icon(for: file.contentType))
      return item
    }
  }

  /// Let AppKit finish the gesture before removing its source panel.
  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                       operation: NSDragOperation) {
    onEnded?()
  }

  /// Never authorize a move or deletion of the source files.
  func draggingSession(_ session: NSDraggingSession,
                       sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

  /// Return only the filename to Finder.
  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    fileNameForType fileType: String
  ) -> String {
    (filePromiseProvider.userInfo as? (MacDragPromiseFile, MacPromiseSource))?.0.name ?? "shared_file"
  }

  /// Keep file promise writes off the UI queue.
  func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
    promiseQueue
  }

  /// Fulfill only when the destination requests the promised file.
  func filePromiseProvider(
    _ filePromiseProvider: NSFilePromiseProvider,
    writePromiseTo url: URL,
    completionHandler: @escaping (Error?) -> Void
  ) {
    guard let (file, source) = filePromiseProvider.userInfo as? (MacDragPromiseFile, MacPromiseSource), source === self else {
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
