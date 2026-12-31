import AppKit
import FlutterMacOS

final class MacInputSharingBridge: NSObject {
  private weak var window: NSWindow?
  private weak var hostView: NSView?
  let channel: FlutterMethodChannel
  private var radio: MacInputBluetooth?
  private var abi: MacInputSharingABI?
  private var owner: UInt64 = 0
  private var input: MacInputInjection?
  private var keyUsages: [Int32: Int32] = [:]
  private var flagsDown: Set<Int32> = []
  private var suppressedKeys: Set<Int32> = []
  private var suppressedButtons: Set<Int32> = []
  private var displayChanged = false
  private var displays: [MacInputDisplay] = []
  private var selectedRect: CGRect?
  private var selectedEdge: Int32 = -1
  private var lastDragSeq: Int = -1
  private var networks: [Int32] = []
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var timer: MacInputPump?
  private var action = [Int32](repeating: 0, count: 5)
  private var envTimer: DispatchSourceTimer?
  private let envQueue = DispatchQueue(label: "ssh_mobile.input_sharing.env", qos: .utility)
  private var reparkAt = 0.0
  private var skipWarpUntil = 0.0
  private var lastRemotePoint: CGPoint?
  private var deltaRemX = 0.0
  private var deltaRemY = 0.0
  private var tray: NSStatusItem?
  private var phase: Int32 = 0
  private var needsEntryWarp = false
  private var anchor: CGPoint?
  private var pendingDown: Set<Int32> = []
  private var dragPromiseHost: MacDragPromiseHost?
  private var activity: NSObjectProtocol?
  private var keepAliveActive = false
  private var keepAliveReconnecting = false
  private var appName = "SSH Mobile"
  private var appNameZh = "SSH Mobile"
  private var pendingDisplaySnapshot: [MacInputDisplay.OriginSnapshot]?
  private let edgeOverlay = MacEdgeHighlightOverlay()
  private let isChinese: Bool

  /// Creates the bridge bound to [messenger] and an optional host [window] or
  /// [view] resolved lazily after `awakeFromNib`.
  init(messenger: FlutterBinaryMessenger, window: NSWindow? = nil, view: NSView? = nil) {
    self.window = window
    self.hostView = view
    isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
    channel = FlutterMethodChannel(name: "ssh_mobile/input_sharing", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterMethodNotImplemented); return }
      handleMethodCall(call, result)
    }
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification] {
      workspace.addObserver(self, selector: #selector(environmentChanged), name: name, object: nil)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(environmentChanged),
      name: NSApplication.willTerminateNotification, object: nil)
    DistributedNotificationCenter.default().addObserver(self, selector: #selector(environmentChanged),
      name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    showTray()
  }

  deinit {
    keepAliveActive = false; keepAliveReconnecting = false
    edgeOverlay.hide()
    revertPendingDisplayIfNeeded()
    stop(); syncActivity()
    if let tray { NSStatusBar.system.removeStatusItem(tray) }
    channel.setMethodCallHandler(nil)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
  }

  @objc private func environmentChanged(_ notification: Notification) {
    if notification.name == NSApplication.willTerminateNotification {
      revertPendingDisplayIfNeeded()
    }
    stop()
  }

  /// Reverts any unconfirmed local display arrangement before exit.
  private func revertPendingDisplayIfNeeded() {
    guard let snapshot = pendingDisplaySnapshot else { return }
    pendingDisplaySnapshot = nil
    _ = MacInputDisplay.restoreOrigins(snapshot)
  }

  /// Ignore redundant notifications. Only a real screen change permits automatic resume.
  @objc private func screensChanged() {
    guard owner != 0, MacInputDisplay.list() != displays else { return }
    let active = (2...7).contains(radio?.status ?? abi?.status(owner) ?? -1)
    stop()
    displayChanged = active
  }

  /// Handles incoming MethodChannel requests for display, session, clipboard,
  /// drag promise, and host app identity configuration.
  func handleMethodCall(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configure":
      if let name = arguments["appName"] as? String, !name.isEmpty { appName = name }
      if let nameZh = arguments["appNameZh"] as? String, !nameZh.isEmpty { appNameZh = nameZh }
      updateTrayMenu()
      result(nil)
    case "displays": result(MacInputDisplay.channelDisplays(preferred: call.arguments as? String))
    case "displayWallpapers":
      let thumbs = MacInputDisplay.wallpaperThumbnails()
      var encoded: [String: FlutterStandardTypedData] = [:]
      for (id, data) in thumbs {
        encoded[id] = FlutterStandardTypedData(bytes: data)
      }
      result(encoded)
    case "showEdgeHighlight":
      let displayId = arguments["displayId"] as? String
      let edge = (arguments["edge"] as? NSNumber)?.intValue ?? 1
      let low = (arguments["low"] as? NSNumber)?.intValue ?? 0
      let high = (arguments["high"] as? NSNumber)?.intValue ?? 65535
      let durationMs = (arguments["durationMs"] as? NSNumber)?.intValue ?? 2200
      edgeOverlay.show(
        displayId: displayId,
        edge: edge,
        low: low,
        high: high,
        durationMs: durationMs
      )
      result(nil)
    case "hideEdgeHighlight":
      edgeOverlay.hide()
      result(nil)
    case "canArrangeDisplays": result(true)
    case "applyDisplayArrangement":
      guard pendingDisplaySnapshot == nil else { result("failed"); return }
      guard let targets = MacInputDisplay.parseTargets(arguments["displays"]) else {
        result("invalid"); return
      }
      let outcome = MacInputDisplay.applyOrigins(current: MacInputDisplay.list(), targets: targets)
      if let snapshot = outcome.snapshot { pendingDisplaySnapshot = snapshot }
      result(outcome.outcome)
    case "confirmDisplayArrangement":
      let hadPending = pendingDisplaySnapshot != nil
      pendingDisplaySnapshot = nil
      result(hadPending)
    case "revertDisplayArrangement":
      guard let snapshot = pendingDisplaySnapshot else { result("none"); return }
      // Clear snapshot unconditionally so a failed rollback after hot-plug
      // never deadlocks subsequent display arrangement attempts.
      pendingDisplaySnapshot = nil
      result(MacInputDisplay.restoreOrigins(snapshot) ? "ok" : "failed")
    case "permitted": result(MacInputSharingEnvironment.permitted)
    case "missingPermissions": result(MacInputSharingEnvironment.missing())
    case "requestPermission": result(MacInputSharingEnvironment.request(call.arguments as? String ?? ""))
    case "attach": result(attach(arguments))
    case "motionStats": result(input?.motionStats())
    case "status": result(displayChanged ? -3 : Int(radio?.status ?? abi?.status(owner) ?? -1))
    case "enableBluetooth":
      radio?.shutdown(); radio = nil
      if call.arguments as? Bool == true, let abi, owner != 0 { radio = MacInputBluetooth(owner: owner, abi: abi) }
      updateTrayMenu(); result(radio != nil)
    case "prepareBluetooth": result(radio?.prepare(choose: call.arguments as? Bool == true) ?? "failed")
    case "startBluetooth": result(radio?.start(selected: call.arguments as? Bool == true) ?? false)
    case "start":
      radio?.cancelSearch()
      result(owner != 0 && abi?.start(owner) == true)
    case "end": end(); result(nil)
    case "close": stop(); result(nil)
    case "setKeepAliveState":
      keepAliveActive = arguments["active"] as? Bool == true
      keepAliveReconnecting = arguments["reconnecting"] as? Bool == true
      syncActivity(); updateTrayMenu(); result(nil)
    case "clipboardSequence": result(NSPasteboard.general.changeCount)
    case "clipboardSnapshot":
      MacClipboardBridge.payloadAsync(arguments["lastSeq"] as? Int, queue: envQueue) { payload in
        result(payload)
      }
    case "writeClipboardText":
      result(MacClipboardBridge.writeText(arguments["text"] as? String ?? ""))
    case "writeClipboardImage":
      let data = (arguments["bytes"] as? FlutterStandardTypedData)?.data
      result(MacClipboardBridge.writeImage(data))
    case "writeClipboardFiles":
      result(MacClipboardBridge.writeFiles(arguments["paths"] as? [String] ?? []))
    case "openFolder":
      MacClipboardBridge.openFolder(arguments["path"] as? String ?? "")
      result(nil)
    case "presentDragOffer": presentDragOffer(arguments); result(nil)
    case "dismissDragOffer": dragPromiseHost?.dismiss(); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func failAttach(_ stage: String) -> Bool {
    NSLog("[MacInputSharing] attach failed: %@", stage)
    return false
  }

  private func attach(_ arguments: [String: Any]) -> Bool {
    if owner != 0 { return failAttach("busy") }
    if !MacInputSharingEnvironment.permitted { return failAttach("permitted") }
    if !MacInputSharingEnvironment.usableDesktop { return failAttach("usableDesktop") }
    guard let token = (arguments["owner"] as? NSNumber)?.uint64Value, token > 0,
      let screenID = arguments["display"] as? String,
      let edge = (arguments["edge"] as? NSNumber)?.int32Value,
      let low = (arguments["low"] as? NSNumber)?.int32Value,
      let high = (arguments["high"] as? NSNumber)?.int32Value,
      let codes = arguments["keys"] as? [Int32], codes.count <= 512, codes.count.isMultiple(of: 2)
    else { return failAttach("args") }
    guard let native = MacInputSharingABI() else { return failAttach("abi") }
    let displays = MacInputDisplay.list()
    let networks = MacInputSharingEnvironment.networks()
    guard let selected = displays.firstIndex(where: { $0.id == screenID }), displays.count <= 16
    else { return failAttach("display") }
    let mask: CGEventMask = ([
      .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
      .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown,
      .otherMouseUp, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
    ] as [CGEventType]).reduce(0) { $0 | (1 << $1.rawValue) }
    guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
      options: .defaultTap, eventsOfInterest: mask,
      callback: { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        return Unmanaged<MacInputSharingBridge>.fromOpaque(info).takeUnretainedValue()
          .inputEvent(type, event) ? nil : Unmanaged.passUnretained(event)
      }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
      let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    else { return failAttach("tap") }
    let shortcuts = (arguments["shortcuts"] as? NSNumber)?.int32Value ?? 0
    guard (shortcuts == 0 || shortcuts == 1), networks.count.isMultiple(of: 2),
      let extras = MacInputSharingEnvironment.allowedNetworkWords(arguments["allowedNetworks"])
    else { return failAttach("allowedNetworks") }
    let words = [edge, low, high, shortcuts, 1, Int32(selected), Int32(displays.count)] + displays.flatMap {
      [
        Int32($0.rect.minX.rounded()),
        Int32($0.rect.minY.rounded()),
        Int32($0.rect.width.rounded()),
        Int32($0.rect.height.rounded()),
      ]
    } + [Int32(networks.count / 2)] + networks + extras
    guard words.withUnsafeBufferPointer({ native.attach(token, $0.baseAddress, $0.count) }) else {
      CFMachPortInvalidate(tap); return failAttach("native")
    }
    var reverse: [Int32: Int32] = [:]
    for i in stride(from: 0, to: codes.count, by: 2) {
      keyUsages[codes[i]] = codes[i + 1]
      if reverse[codes[i + 1]] == nil { reverse[codes[i + 1]] = codes[i] }
    }
    input = MacInputInjection(nativeKeys: reverse)
    (self.displays, selectedRect, selectedEdge) = (displays, displays[selected].rect, edge)
    (lastDragSeq, self.networks, self.tap, self.source, abi, owner) = (
      NSPasteboard(name: .drag).changeCount, networks, tap, source, native, token)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    guard CGEvent.tapIsEnabled(tap: tap) else { stop(); return false }
    let hz = (arguments["pollingRateHz"] as? NSNumber)?.intValue ?? 1000
    timer = MacInputPump(hz: hz) { [weak self] in self?.pump() }
    displayChanged = false
    envTimer = MacInputSharingEnvironment.watch(queue: envQueue, networks: networks) { [weak self] valid in
      // Discard late checks from a replaced lease.
      guard let self, self.owner == token else { return }
      if valid { self.screensChanged() } else { self.stop() }
    }
    syncActivity()
    showTray()
    return true
  }

  private func inputEvent(_ type: CGEventType, _ event: CGEvent) -> Bool {
    guard let abi, owner != 0 else { return false }
    if type == .tapDisabledByTimeout {
      if let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
        if CGEvent.tapIsEnabled(tap: tap) {
          reconcileStuckButtons(abi)
          return false
        }
      }
      stop()
      return false
    }
    if type == .tapDisabledByUserInput {
      stop()
      return false
    }
    if event.getIntegerValueField(.eventSourceUserData) == MacInputInjection.marker { return false }
    let process = event.getIntegerValueField(.eventSourceUnixProcessID)
    if process != 0 { return false }
    var previous = phase
    let live = abi.status(owner)
    if (previous == 4 || previous == 5) && live != 4 && live != 5 {
      // Rust already left remote control before pump() ticked. Release capture
      // and synchronously warp to the queued return-edge entry BEFORE reporting
      // any event so the stale bottom-left parkPoint cannot pop the entry move
      // via `observe_local_pointer`.
      pump()
      previous = phase
      if [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type) {
        return true
      }
    }
    var suppress = false
    switch type {
    case .keyDown, .keyUp, .flagsChanged:
      let code = Int32(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
      guard let usage = keyUsages[code] else {
        let status = abi.status(owner)
        return status == 4 || status == 5
      }
      let down = type == .flagsChanged ? modifierDown(usage, event.flags) : type == .keyDown
      if down { pendingDown.insert(usage) } else { pendingDown.remove(usage) }
      suppress = abi.report(owner, 10, usage, down ? 1 : 0, 0, 0)
      if down && suppress { suppressedKeys.insert(usage) }
      if !down && suppressedKeys.remove(usage) != nil { suppress = true }
    case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
      if previous == 5 { input?.sent.move(at: DispatchTime.now().uptimeNanoseconds) }
      if previous == 7 { input?.unhideCursor() }
      if type == .mouseMoved && (previous == 4 || previous == 5) {
        reconcileStuckButtons(abi)
      }
      let point = event.location
      if (previous == 4 || previous == 5), let park = remoteParkPoint(),
        abs(point.x - park.x) > 2 || abs(point.y - park.y) > 2 {
        let moved = lastRemotePoint.map { abs(point.x - $0.x) > 1 || abs(point.y - $0.y) > 1 } ?? true
        lastRemotePoint = point
        let now = ProcessInfo.processInfo.systemUptime
        if moved && now >= reparkAt {
          reparkAt = now + 0.1
          captureAndPark(park)
        }
      } else {
        lastRemotePoint = nil
      }
      let rawDx = event.getDoubleValueField(.mouseEventDeltaX)
      let rawDy = event.getDoubleValueField(.mouseEventDeltaY)
      if (previous == 4 || previous == 5) &&
        ProcessInfo.processInfo.systemUptime < skipWarpUntil &&
        (abs(rawDx) > 80 || abs(rawDy) > 80) {
        skipWarpUntil = 0
        return true
      }
      deltaRemX += rawDx
      deltaRemY += rawDy
      let dx = Int32(clamping: Int64(deltaRemX.rounded(.towardZero)))
      let dy = Int32(clamping: Int64(deltaRemY.rounded(.towardZero)))
      deltaRemX -= Double(dx)
      deltaRemY -= Double(dy)
      suppress = abi.report(owner, 7, Int32(point.x.rounded()), Int32(point.y.rounded()), dx, dy)
    case .scrollWheel:
      if previous == 7 { input?.unhideCursor() }
      var x = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
      var y = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
      if x == 0 && y == 0 {
        x = 24 * event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        y = 24 * event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
      }
      suppress = abi.report(owner, 9, Int32(clamping: x), Int32(clamping: y), 0, 0)
    default:
      if previous == 7 { input?.unhideCursor() }
      let button = Int32(clamping: event.getIntegerValueField(.mouseEventButtonNumber)) + 1
      let down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type)
      suppress = abi.report(owner, 8, button, down ? 1 : 0, 0, 0)
      if down && suppress { suppressedButtons.insert(button) }
      if !down && suppressedButtons.remove(button) != nil { suppress = true }
    }
    let after = abi.status(owner)
    if previous == 6 && after != 6 { input?.release() }
    if previous != 4 && after == 4 {
      anchor = CGEvent(source: nil)?.location
      captureAndPark(remoteParkPoint())
      phase = 4
      timer?.update(phase: phase, active: true)
    } else if (previous == 4 || previous == 5) && after != 4 && after != 5 {
      // Release capture and synchronously drain the return warp on hotkey/leave
      // transitions so the cursor never flashes at the bottom-left park point.
      pump()
    }
    return suppress
  }

  /// Releases any suppressed mouse button whose physical up event was missed
  /// (e.g. during a tap timeout) so the peer's edge-return check never sticks.
  private func reconcileStuckButtons(_ abi: MacInputSharingABI) {
    guard !suppressedButtons.isEmpty else { return }
    let pressedMask = NSEvent.pressedMouseButtons
    let stale = suppressedButtons.filter { btn in
      btn >= 1 && btn <= 5 && (pressedMask & (1 << (btn - 1))) == 0
    }
    for btn in stale {
      suppressedButtons.remove(btn)
      _ = abi.report(owner, 8, btn, 0, 0, 0)
    }
  }

  private func modifierDown(_ usage: Int32, _ flags: CGEventFlags) -> Bool {
    let mask = MacInputInjection.modifierMask(usage)
    // The flag describes the pair of modifier keys. Per-key transitions
    // distinguish releasing one side when both sides had been held.
    let down = !mask.isEmpty && flags.contains(mask) && !flagsDown.contains(usage)
    if down { flagsDown.insert(usage) } else { flagsDown.remove(usage) }
    if usage == 0x39 { flagsDown.remove(usage) }
    return down
  }

  private func pump() {
    guard let abi, owner != 0, let input else { return }
    if phase == 6 { input.timing.pump(at: DispatchTime.now().uptimeNanoseconds) }
    if phase == 5 { input.sent.pump(at: DispatchTime.now().uptimeNanoseconds) }
    radio?.pump()
    let current = abi.status(owner)
    if current == -1 { stop(); return }
    if phase != current {
      if current == 4 || current == 5 {
        if anchor == nil { anchor = CGEvent(source: nil)?.location }
        captureAndPark(remoteParkPoint())
      } else {
        if (phase == 4 || phase == 5) && current == 6 {
          needsEntryWarp = true
        }
        input.capture(false)
        if phase == 4, let point = anchor {
          input.anchor(point)
          anchor = nil
        } else if phase == 6 && current == 7 {
          input.parkAway(at: remoteParkPoint())
        }
      }
      if phase == 6 && current != 6 { input.release() }
      input.timing.endBurst(); input.sent.endBurst()
      phase = current
      updateTrayMenu()
    }
    checkEdgeDrag(abi)
    let injected = drain(abi, input)
    timer?.update(phase: phase, active: injected || radio?.transmitting == true)
  }

  /// Detects file drags touching the shared edge whether driven by the Mac
  /// trackpad/mouse or by an injected remote Windows pointer.
  private func checkEdgeDrag(_ abi: MacInputSharingABI) {
    guard dragPromiseHost?.active != true, phase == 3 || phase == 6 || phase == 7,
      (NSEvent.pressedMouseButtons & 1) != 0,
      let point = CGEvent(source: nil)?.location,
      isAtSelectedEdge(point),
      let dragged = MacClipboardBridge.dragFilePaths(lastDragSeq: lastDragSeq)
    else { return }
    lastDragSeq = dragged.seq
    // Cancel Finder's local drag loop cleanly with Escape.
    if let down = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false) {
      down.post(tap: .cghidEventTap)
      up.post(tap: .cghidEventTap)
    }
    // Begin crossing before publishing metadata so a fast release is captured.
    _ = abi.report(owner, phase == 6 ? 12 : 13, 0, 0, 0, 0)
    channel.invokeMethod("dragFilesCrossed", arguments: dragged.paths)
  }

  /// Reuse one buffer across idle polls and report bursts to the pump.
  @discardableResult private func drain(_ abi: MacInputSharingABI, _ input: MacInputInjection) -> Bool {
    for index in 0..<64 {
      guard action.withUnsafeMutableBufferPointer({ abi.next(owner, $0.baseAddress) }) else { return index != 0 }
      if action[0] == 7 && (phase != 6 || needsEntryWarp) {
        let point = CGPoint(x: Int(action[1]), y: Int(action[2]))
        input.anchor(point)
        anchor = nil
        needsEntryWarp = false
      } else if !input.action(action) {
        stop()
        break
      }
    }
    return true
  }

  @objc private func end() {
    dragPromiseHost?.dismiss()
    guard let abi else { return }
    abi.end(owner)
    radio?.requestEnd()
    if let input { drain(abi, input) }
    input?.capture(false)
    input?.release()
  }

  /// Releases local input immediately and informs Flutter to pause keep-alive.
  @objc private func stopFromTray() {
    end()
    channel.invokeMethod("trayStopSharing", arguments: nil)
  }

  /// Requests an immediate background reconnect attempt from the tray.
  @objc private func retrySharing() {
    channel.invokeMethod("trayRetrySharing", arguments: nil)
  }

  /// Holds an App Nap assertion only while attached or keeping a session alive.
  private func syncActivity() {
    let needed = owner != 0 || keepAliveActive
    if needed && activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep,
        reason: "Desktop input sharing background keep-alive"
      )
    } else if !needed, let token = activity {
      ProcessInfo.processInfo.endActivity(token)
      activity = nil
    }
  }

  private func stop() {
    displayChanged = false
    radio?.shutdown()
    radio = nil
    timer = nil
    envTimer?.cancel()
    envTimer = nil
    (deltaRemX, deltaRemY, lastRemotePoint) = (0, 0, nil)
    if let tap { CFMachPortInvalidate(tap) }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    (tap, source) = (nil, nil)
    if owner != 0 { abi?.close(owner) }
    input?.capture(false, force: true)
    if let anchor { input?.anchor(anchor) }
    input?.release()
    (owner, phase, needsEntryWarp, selectedRect, selectedEdge, input, abi, anchor) =
      (0, 0, false, nil, -1, nil, nil, nil)
    keyUsages.removeAll(); flagsDown.removeAll(); suppressedKeys.removeAll()
    suppressedButtons.removeAll(); pendingDown.removeAll()
    dragPromiseHost?.dismiss(); syncActivity(); updateTrayMenu()
  }

  /// Describes the currently attached desktop in the menu bar.
  private var statusTitle: String {
    MacInputSharingEnvironment.trayToolTip(
      phase,
      reconnecting: keepAliveReconnecting,
      chinese: isChinese,
      appName: isChinese ? appNameZh : appName
    )
  }

  private func showTray() {
    if tray == nil {
      tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      tray?.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: statusTitle)
    }
    updateTrayMenu()
  }

  private func updateTrayMenu() {
    guard let tray else { return }
    tray.button?.toolTip = statusTitle
    let active = owner != 0 && (phase >= 3 && phase <= 7)
    let reconnecting = !active && ((owner != 0 && phase == 2) || keepAliveReconnecting)
    let flags = (active, reconnecting, radio != nil && (phase == 1 || phase == -2), isChinese)
    tray.menu = MacInputSharingEnvironment.buildTrayMenu(
      target: self,
      selectors: [
        "open": #selector(showWindow), "stop": #selector(stopFromTray),
        "retry": #selector(retrySharing), "toggle": #selector(toggleSharing(_:)),
        "quit": #selector(quitApp),
      ],
      flags: flags,
      appName: isChinese ? appNameZh : appName
    )
  }

  /// The explicit picker is also reachable when LAN discovery is isolated.
  @objc private func toggleSharing(_ item: NSMenuItem) {
    channel.invokeMethod("trayToggleSharing", arguments: item.tag == 1) { [weak self] result in
      if (result as? Bool) != true { self?.showWindow() }
    }
  }
  @objc private func quitApp() {
    keepAliveActive = false; keepAliveReconnecting = false
    stop(); syncActivity(); NSApp.terminate(nil)
  }

  /// Resolves the host NSWindow lazily and brings it to the front.
  @objc private func showWindow() {
    let target = window ?? hostView?.window ?? NSApp.windows.first
    target?.deminiaturize(nil)
    target?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func captureAndPark(_ park: CGPoint?) {
    skipWarpUntil = ProcessInfo.processInfo.systemUptime + 0.05
    (deltaRemX, deltaRemY) = (0, 0)
    input?.capture(true, parkAt: park)
  }

  private func remoteParkPoint() -> CGPoint? {
    guard let rect = selectedRect ?? displays.first?.rect else { return nil }
    return MacInputDisplay.parkPoint(for: rect, edge: selectedEdge)
  }

  private func isAtSelectedEdge(_ point: CGPoint) -> Bool {
    selectedRect.map { MacInputDisplay.isAtEdge(point, rect: $0, edge: selectedEdge) } ?? false
  }

  /// Hand off the existing press and defer all reads until Finder requests a file.
  private func presentDragOffer(_ arguments: [String: Any]) {
    guard let offerId = arguments["offerId"] as? String, !offerId.isEmpty,
      let rawFiles = arguments["files"] as? [[String: Any]], !rawFiles.isEmpty
    else { return }
    let files = MacClipboardBridge.dragFiles(rawFiles)
    guard !files.isEmpty else { return }
    if dragPromiseHost == nil {
      dragPromiseHost = MacDragPromiseHost { [weak self] offerId, index, targetPath, done in
        guard let self else { done(false); return }
        let args: [String: Any] = ["offerId": offerId, "fileIndex": index, "targetPath": targetPath]
        self.channel.invokeMethod("fulfillDragPromise", arguments: args) { done(($0 as? Bool) == true) }
      }
    }
    dragPromiseHost?.begin(offerId: offerId, files: files, prepare: prepareDragHold, press: pressDragHold)
  }

  /// Restore the cursor before positioning the catcher, including a queued peer LEAVE.
  private func prepareDragHold() -> MacDragHoldMode {
    guard owner != 0, let abi, let input else { return .none }
    if abi.status(owner) == 5 && suppressedButtons.contains(1) {
      _ = abi.report(owner, 12, 0, 0, 0, 0)
    }
    pump()
    guard owner != 0 else { return .none }
    let mode = MacDragHoldPolicy.mode(phase: phase, localLeftHeld: suppressedButtons.contains(1))
    if mode == .local { input.unhideCursor() }
    return mode
  }

  /// Serialize the core decision and synthetic down with the main-thread pump.
  private func pressDragHold(_ mode: MacDragHoldMode) -> Bool {
    guard owner != 0, let abi, let input,
      mode == MacDragHoldPolicy.mode(phase: abi.status(owner), localLeftHeld: suppressedButtons.contains(1)),
      abi.report(owner, 14, phase, 0, 0, 0) else { return false }
    if mode == .receiving { return input.action([8, 1, 1, 0, 0]) }
    guard input.pressHeldPhysicalLeft() else { return false }
    suppressedButtons.remove(1)
    return true
  }
}
