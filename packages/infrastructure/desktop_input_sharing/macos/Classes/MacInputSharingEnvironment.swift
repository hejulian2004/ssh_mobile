import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Darwin
import FlutterMacOS

enum MacInputSharingEnvironment {
  /// Keep slow network checks off the main thread. The owner checks AppKit on main.
  /// Tears down if any previously-approved interface disappears (fail-closed)
  /// or if an empty network set gains an interface, while ignoring unrelated
  /// newly added virtual/VPN adapters during an active LAN session.
  static func watch(queue: DispatchQueue, networks expected: [Int32],
                    checked: @escaping (Bool) -> Void) -> DispatchSourceTimer {
    let watcher = DispatchSource.makeTimerSource(queue: queue)
    watcher.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
    watcher.setEventHandler {
      let current = networks()
      let networksOk = networksPreserved(expected: expected, current: current)
      let valid = permitted && usableDesktop && networksOk
      DispatchQueue.main.async { checked(valid) }
    }
    watcher.resume()
    return watcher
  }

  /// Returns `true` when every `(ip, prefix)` pair in `expected` is still
  /// present in `current` (and an empty `expected` has not newly gained one).
  static func networksPreserved(expected: [Int32], current: [Int32]) -> Bool {
    if expected.isEmpty { return current.isEmpty }
    var live = Set<UInt64>()
    for i in stride(from: 0, to: current.count - 1, by: 2) {
      let key = (UInt64(UInt32(bitPattern: current[i])) << 32) | UInt64(UInt32(bitPattern: current[i + 1]))
      live.insert(key)
    }
    for i in stride(from: 0, to: expected.count - 1, by: 2) {
      let key = (UInt64(UInt32(bitPattern: expected[i])) << 32) | UInt64(UInt32(bitPattern: expected[i + 1]))
      if !live.contains(key) { return false }
    }
    return true
  }

  /// Localized status for the menu bar and accessibility label.
  static func statusTitle(_ phase: Int32, chinese isChinese: Bool, appName: String = "SSH Mobile") -> String {
    switch phase {
    case 5: return isChinese ? "键鼠正在控制另一台电脑" : "Controlling the other computer"
    case 6: return isChinese ? "本机正在接收共享键鼠" : "Receiving shared keyboard and mouse"
    default: return isChinese ? "\(appName) 键鼠共享" : "\(appName) Keyboard & Mouse"
    }
  }

  /// Localized tooltip including background reconnect state.
  static func trayToolTip(_ phase: Int32, reconnecting: Bool, chinese isChinese: Bool, appName: String = "SSH Mobile") -> String {
    if reconnecting && !(phase >= 3 && phase <= 7) {
      return isChinese ? "正在自动重连键鼠共享…" : "Reconnecting keyboard & mouse…"
    }
    return statusTitle(phase, chinese: isChinese, appName: appName)
  }

  /// Localized tray menu labels kept outside the bridge to keep file size bounded.
  static func trayLabel(_ key: String, chinese isChinese: Bool, appName: String = "SSH Mobile") -> String {
    switch key {
    case "open": return isChinese ? "打开 \(appName)" : "Open \(appName)"
    case "stop": return isChinese ? "关闭键鼠共享" : "Stop Keyboard & Mouse Sharing"
    case "start": return isChinese ? "开启键鼠共享" : "Start Keyboard & Mouse Sharing"
    case "reconnecting": return isChinese ? "正在自动重连…" : "Reconnecting automatically…"
    case "retry": return isChinese ? "立即重试连接" : "Retry Now"
    case "stopReconnect": return isChinese ? "停止自动重连" : "Stop Auto-Reconnect"
    case "pairBt": return isChinese ? "蓝牙配对并连接" : "Pair and connect via Bluetooth"
    default: return isChinese ? "退出 \(appName)" : "Quit \(appName)"
    }
  }
  /// Builds the localized macOS status-bar menu from current sharing flags.
  static func buildTrayMenu(
    target: AnyObject,
    selectors: [String: Selector],
    flags: (active: Bool, reconnecting: Bool, canPair: Bool, chinese: Bool),
    appName: String = "SSH Mobile"
  ) -> NSMenu {
    let menu = NSMenu()
    func add(_ key: String, _ selKey: String, keyEquiv: String = "", tag: Int = 0) {
      guard let sel = selectors[selKey] else { return }
      let item = menu.addItem(
        withTitle: trayLabel(key, chinese: flags.chinese, appName: appName),
        action: sel,
        keyEquivalent: keyEquiv
      )
      item.target = target
      item.tag = tag
    }
    add("open", "open")
    if flags.active {
      add("stop", "stop")
    } else if flags.reconnecting {
      let status = NSMenuItem(title: trayLabel("reconnecting", chinese: flags.chinese), action: nil, keyEquivalent: "")
      status.isEnabled = false
      menu.addItem(status)
      add("retry", "retry")
      add("stopReconnect", "stop")
    } else {
      add("start", "toggle")
    }
    if !flags.active && flags.canPair { add("pairBt", "toggle", tag: 1) }
    menu.addItem(.separator())
    add("quit", "quit", keyEquiv: "q")
    return menu
  }

  /// Live Accessibility check; `CGPreflightPostEventAccess()` can stay cached
  /// until restart on some macOS releases whereas `AXIsProcessTrusted()` updates
  /// as soon as the user toggles Accessibility in System Settings.
  private static var postPermitted: Bool {
    CGPreflightPostEventAccess() || AXIsProcessTrusted()
  }

  static var permitted: Bool {
    CGPreflightListenEventAccess() && postPermitted
  }

  static var usableDesktop: Bool {
    guard !IsSecureEventInputEnabled(),
      let info = CGSessionCopyCurrentDictionary() as? [String: Any]
    else { return false }
    return info[kCGSessionOnConsoleKey as String] as? Bool == true
      && info["CGSSessionScreenIsLocked"] as? Bool != true
  }

  /// One entry for each grant that is still closed, so the page can open
  /// that list on its own. macOS 13 through 27 still accept these anchors.
  /// A grant applies only after the app is opened again.
  static func missing() -> [String] {
    var items: [String] = []
    if !CGPreflightListenEventAccess() { items.append("listen") }
    if !postPermitted { items.append("post") }
    return items
  }

  static func request(_ kind: String) -> Bool {
    switch kind {
    case "listen":
      // Attempting a real listen-only CGEventTap alongside CGRequestListenEventAccess
      // forces macOS TCC to register the app in Input Monitoring instead of
      // treating the call as a silent preflight check.
      if let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
        callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
        userInfo: nil
      ) {
        CFMachPortInvalidate(tap)
      }
      _ = CGRequestListenEventAccess()
      openSettingsAfterRegistration("Privacy_ListenEvent")
    case "post":
      let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
      _ = CGRequestPostEventAccess()
      openSettingsAfterRegistration("Privacy_Accessibility")
    default:
      break
    }
    return permitted
  }

  /// Waits briefly for macOS TCC to persist the newly registered app row
  /// before opening System Settings so the toggle appears immediately.
  private static func openSettingsAfterRegistration(_ anchor: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      openSettings(anchor)
    }
  }

  static func openSettings(_ anchor: String) {
    let raw = "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
    guard let url = URL(string: raw) else { return }
    _ = NSWorkspace.shared.open(url)
  }

  static func networks() -> [Int32] {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0, let first else { return [] }
    defer { freeifaddrs(first) }
    var networks: [UInt32: Int32] = [:]
    var item: UnsafeMutablePointer<ifaddrs>? = first
    while let current = item {
      let iface = current.pointee
      item = iface.ifa_next
      let flags = Int32(iface.ifa_flags)
      guard flags & (IFF_UP | IFF_RUNNING) == (IFF_UP | IFF_RUNNING),
        flags & IFF_LOOPBACK == 0,
        let address = iface.ifa_addr, Int32(address.pointee.sa_family) == AF_INET,
        let netmask = iface.ifa_netmask
      else { continue }
      let ip = UInt32(bigEndian: UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr)
      let mask = UInt32(bigEndian: UnsafeRawPointer(netmask).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr)
      let prefix = mask == UInt32.max ? 32 : (mask.leadingZeroBitCount == 0 ? (~mask).leadingZeroBitCount : 0)
      guard prefix >= 8, prefix <= 32,
        (prefix == 32 || mask == UInt32.max << (32 - prefix)),
        isRoutableUnicast(ip)
      else { continue }
      networks[ip] = Int32(prefix)
    }
    return networks.keys.sorted().prefix(32).flatMap { [Int32(bitPattern: $0), networks[$0]!] }
  }

  /// True when `ip` (host byte order) is a usable non-loopback unicast IPv4
  /// on an active OS adapter (physical or virtual/TUN) without hardcoding ranges.
  private static func isRoutableUnicast(_ ip: UInt32) -> Bool {
    let first = (ip >> 24) & 0xFF
    return first != 0 && first != 127 && first < 224
  }

  /// Count plus network/prefix words. Nil when a prefix is not an aligned unicast network.
  static func allowedNetworkWords(_ value: Any?) -> [Int32]? {
    guard let values = value as? [String], values.count <= 8 else { return nil }
    var words = [Int32(values.count)]
    for cidr in values {
      guard let pair = parseAllowedPrefix(cidr) else { return nil }
      words.append(contentsOf: pair)
    }
    return words
  }

  /// Host-order IPv4 word and prefix length for one CIDR, or nil when it is rejected.
  private static func parseAllowedPrefix(_ raw: String) -> [Int32]? {
    let text = raw.trimmingCharacters(in: .whitespaces)
    let parts = text.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, let prefix = Int(parts[1]), (8...32).contains(prefix),
      parts[1] == Substring(String(prefix))
    else { return nil }
    let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
    guard octets.count == 4 else { return nil }
    var ip: UInt32 = 0
    for octetText in octets {
      guard let octet = Int(octetText), (0...255).contains(octet),
        octetText == Substring(String(octet))
      else { return nil }
      ip = (ip << 8) | UInt32(octet)
    }
    let mask: UInt32 = prefix == 32 ? .max : (.max << UInt32(32 - prefix))
    if ip & ~mask != 0 { return nil }
    let last = ip | ~mask
    guard let start = privateClass(ip), start == privateClass(last) else { return nil }
    return [Int32(bitPattern: ip), Int32(prefix)]
  }

  /// Scope class for an allowed unicast prefix; nil for 0/8, loopback, link-local, or >= 224.
  private static func privateClass(_ ip: UInt32) -> Int? {
    let first = Int((ip >> 24) & 0xFF)
    let second = Int((ip >> 16) & 0xFF)
    if first == 0 || first == 127 || first >= 224 { return nil }
    if first == 169 && second == 254 { return nil }
    if first == 10 { return 1000 }
    if first == 172 { return (16...31).contains(second) ? 1001 : (second < 16 ? 1002 : 1003) }
    if first == 192 && second == 168 { return 1004 }
    return first
  }
}

/// Loads the already-loaded Flutter native asset. It never starts a runtime.
final class MacInputSharingABI {
  typealias Attach = @convention(c) (UInt64, UnsafePointer<Int32>?, Int) -> Bool
  typealias Report = @convention(c) (UInt64, Int32, Int32, Int32, Int32, Int32) -> Bool
  typealias Next = @convention(c) (UInt64, UnsafeMutablePointer<Int32>?) -> Bool
  typealias Status = @convention(c) (UInt64) -> Int32
  typealias Start = @convention(c) (UInt64) -> Bool
  typealias End = @convention(c) (UInt64) -> Void

  let library: UnsafeMutableRawPointer
  let attach: Attach
  let report: Report
  let next: Next
  let status: Status
  let start: Start
  let end: End
  let close: End

  init?() {
    guard let frameworks = Bundle.main.privateFrameworksURL else { return nil }
    let paths = ["network_ffi.framework/network_ffi", "libnetwork_ffi.framework/libnetwork_ffi", "libnetwork_ffi.dylib"]
    guard let library = paths.lazy.compactMap({
      dlopen(frameworks.appendingPathComponent($0).path, RTLD_NOW | RTLD_NOLOAD)
    }).first ?? dlopen(nil, RTLD_NOW)
    else { return nil }
    guard let attach = dlsym(library, "ssh_net_input_attach"),
      let report = dlsym(library, "ssh_net_input_local"),
      let next = dlsym(library, "ssh_net_input_next"),
      let status = dlsym(library, "ssh_net_input_status"),
      let start = dlsym(library, "ssh_net_input_start"),
      let end = dlsym(library, "ssh_net_input_end"),
      let close = dlsym(library, "ssh_net_input_close")
    else {
      dlclose(library)
      return nil
    }
    self.library = library
    self.attach = unsafeBitCast(attach, to: Attach.self)
    self.report = unsafeBitCast(report, to: Report.self)
    self.next = unsafeBitCast(next, to: Next.self)
    self.status = unsafeBitCast(status, to: Status.self)
    self.start = unsafeBitCast(start, to: Start.self)
    self.end = unsafeBitCast(end, to: End.self)
    self.close = unsafeBitCast(close, to: End.self)
  }

  deinit { dlclose(library) }
}

/// Reads and writes macOS pasteboard text, PNG images, file URLs, and drag
/// pasteboard file lists for desktop collaboration.
enum MacClipboardBridge {
  private static let maxImageBytes = 32 * 1024 * 1024
  private static let maxTextChars = 256 * 1024

  /// Returns a lightweight clipboard snapshot keyed by `NSPasteboard.changeCount`.
  static func snapshot(lastSeq: Int?) -> (
    unchanged: Bool,
    seq: Int,
    kind: String,
    text: String?,
    imageData: Data?,
    paths: [String]?
  ) {
    let pb = NSPasteboard.general
    let seq = pb.changeCount
    if let lastSeq, lastSeq == seq {
      return (true, seq, "none", nil, nil, nil)
    }
    let files = extractRegularFiles(from: pb)
    if !files.isEmpty {
      return (false, seq, "files", nil, nil, files)
    }
    if let png = extractPngImage(from: pb) {
      return (false, seq, "image", nil, png, nil)
    }
    if let text = pb.string(forType: .string), !text.isEmpty, text.count <= maxTextChars {
      return (false, seq, "text", text, nil, nil)
    }
    return (false, seq, "none", nil, nil, nil)
  }

  /// Writes plain text to the general pasteboard and returns the new sequence.
  static func writeText(_ text: String) -> Int {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    return pb.changeCount
  }

  /// Writes PNG image bytes (plus TIFF representation) and returns the new sequence.
  static func writeImage(_ data: Data?) -> Int {
    guard let data, !data.isEmpty, data.count <= maxImageBytes else {
      return NSPasteboard.general.changeCount
    }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setData(data, forType: .png)
    if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
      pb.setData(tiff, forType: .tiff)
    }
    return pb.changeCount
  }

  /// Writes local file URLs to the general pasteboard and returns the new sequence.
  static func writeFiles(_ paths: [String]) -> Int {
    let urls = paths.compactMap { path -> NSURL? in
      guard FileManager.default.fileExists(atPath: path) else { return nil }
      return NSURL(fileURLWithPath: path)
    }
    guard !urls.isEmpty else { return NSPasteboard.general.changeCount }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.writeObjects(urls)
    return pb.changeCount
  }

  /// Reads regular files currently held on the macOS drag pasteboard when its
  /// sequence number advances beyond [lastDragSeq].
  static func dragFilePaths(lastDragSeq: Int) -> (seq: Int, paths: [String])? {
    let pb = NSPasteboard(name: .drag)
    let seq = pb.changeCount
    if seq == lastDragSeq { return nil }
    let files = extractRegularFiles(from: pb)
    return files.isEmpty ? nil : (seq, files)
  }

  /// Reveals a local folder in Finder.
  static func openFolder(_ path: String) {
    guard !path.isEmpty else { return }
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return }
    let url = URL(fileURLWithPath: path)
    if isDir.boolValue {
      NSWorkspace.shared.open(url)
    } else {
      NSWorkspace.shared.activateFileViewerSelecting([url])
    }
  }

  /// Extracts existing regular file paths from a pasteboard (directories skipped).
  private static func extractRegularFiles(from pb: NSPasteboard) -> [String] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
    guard let urls = pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL] else {
      return []
    }
    let fm = FileManager.default
    var result: [String] = []
    for url in urls {
      let path = url.path
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue {
        result.append(path)
      }
    }
    return result
  }

  /// Extracts PNG bytes from a pasteboard, converting TIFF images when needed.
  private static func extractPngImage(from pb: NSPasteboard) -> Data? {
    if let png = pb.data(forType: .png), !png.isEmpty, png.count <= maxImageBytes {
      return png
    }
    if let tiff = pb.data(forType: .tiff),
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]),
      !png.isEmpty, png.count <= maxImageBytes {
      return png
    }
    return nil
  }
}

extension MacClipboardBridge {
  /// Produce the bounded channel snapshot on the pasteboard owner's thread.
  static func payload(_ lastSeq: Int?) -> [String: Any] {
    let snap = snapshot(lastSeq: lastSeq)
    var payload: [String: Any] = ["unchanged": snap.unchanged, "seq": snap.seq, "kind": snap.kind]
    if let text = snap.text { payload["text"] = text }
    if let data = snap.imageData { payload["bytes"] = FlutterStandardTypedData(bytes: data) }
    if let paths = snap.paths { payload["paths"] = paths }
    return payload
  }

  /// Reads raw pasteboard metadata on the main thread and offloads heavy
  /// TIFF-to-PNG image encoding to [queue] so `CGEventTap` never stalls.
  static func payloadAsync(
    _ lastSeq: Int?,
    queue: DispatchQueue,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let pb = NSPasteboard.general
    let seq = pb.changeCount
    if let lastSeq, lastSeq == seq {
      completion(["unchanged": true, "seq": seq, "kind": "none"])
      return
    }
    let files = extractRegularFiles(from: pb)
    if !files.isEmpty {
      completion(["unchanged": false, "seq": seq, "kind": "files", "paths": files])
      return
    }
    if let png = pb.data(forType: .png), !png.isEmpty, png.count <= maxImageBytes {
      completion([
        "unchanged": false,
        "seq": seq,
        "kind": "image",
        "bytes": FlutterStandardTypedData(bytes: png),
      ])
      return
    }
    if let tiff = pb.data(forType: .tiff), !tiff.isEmpty {
      queue.async {
        var result: [String: Any] = ["unchanged": false, "seq": seq, "kind": "none"]
        if let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]),
          !png.isEmpty, png.count <= maxImageBytes {
          result = [
            "unchanged": false,
            "seq": seq,
            "kind": "image",
            "bytes": FlutterStandardTypedData(bytes: png),
          ]
        }
        DispatchQueue.main.async { completion(result) }
      }
      return
    }
    if let text = pb.string(forType: .string), !text.isEmpty, text.count <= maxTextChars {
      completion(["unchanged": false, "seq": seq, "kind": "text", "text": text])
      return
    }
    completion(["unchanged": false, "seq": seq, "kind": "none"])
  }
}

extension MacClipboardBridge {
  /// Filter malformed promises before handing them to the desktop.
  static func dragFiles(_ rawFiles: [[String: Any]]) -> [MacDragPromiseFile] {
    rawFiles.compactMap { entry -> MacDragPromiseFile? in
      guard let index = (entry["index"] as? NSNumber)?.intValue,
        let name = entry["name"] as? String, !name.isEmpty,
        let size = (entry["size"] as? NSNumber)?.int64Value, size > 0
      else { return nil }
      return MacDragPromiseFile(index: index, name: name, size: size)
    }
  }
}

/// Use a short burst window so gaps between packets don't cause timer churn.
struct MacInputCadence {
  let hz: Int
  private(set) var interactive = false
  private(set) var preventNap = false
  private var fastUntil: TimeInterval = 0

  /// Clamp the saved rate to the same range supported by the desktop settings.
  init(hz: Int) { self.hz = min(max(hz, 125), 1000) }

  /// Keep the desktop watchdog alive when disconnected. Connected idle input
  /// waits at most one 125 Hz interval before returning to the full rate.
  mutating func rate(phase: Int32, active: Bool, now: TimeInterval) -> Int {
    defer { preventNap = phase == 6 || interactive }
    if phase == 1 || phase < 0 {
      fastUntil = 0
      interactive = false
      return 20
    }
    if active || phase == 2 || phase == 4 { fastUntil = now + 0.15 }
    interactive = now < fastUntil
    return interactive ? hz : 125
  }
}

/// Owns exactly one main-loop timer and changes it only on rate transitions.
final class MacInputPump {
  private var activity: NSObjectProtocol?
  private var currentRate = 0
  private var cadence: MacInputCadence
  private var timer: Timer?
  private let tick: () -> Void

  /// The bridge lends a weak callback and owns this pump until detach.
  init(hz: Int, tick: @escaping () -> Void) {
    cadence = MacInputCadence(hz: hz)
    self.tick = tick
    update(phase: 1, active: false)
  }

  /// Schedule in common modes so menu and Finder tracking don't block input.
  func update(phase: Int32, active: Bool) {
    let wasInteractive = cadence.interactive
    let rate = cadence.rate(phase: phase, active: active, now: ProcessInfo.processInfo.systemUptime)
    // Keep a hidden receiver responsive between bursts without holding
    // latency-critical scheduling or preventing idle system sleep.
    if wasInteractive != cadence.interactive || !cadence.preventNap { endActivity() }
    if cadence.preventNap && activity == nil {
      var options: ProcessInfo.ActivityOptions = .userInitiatedAllowingIdleSystemSleep
      if cadence.interactive { options.insert(.latencyCritical) }
      activity = ProcessInfo.processInfo.beginActivity(
        options: options, reason: "Interactive desktop input")
    }
    let interval = 1.0 / Double(rate)
    guard rate != currentRate else { return }
    currentRate = rate
    timer?.invalidate()
    // The run loop retains the timer, so never retain the pump here.
    let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
    next.tolerance = 0
    timer = next
    RunLoop.main.add(next, forMode: .common)
  }

  private func endActivity() {
    guard let activity else { return }
    ProcessInfo.processInfo.endActivity(activity)
    self.activity = nil
  }

  deinit {
    timer?.invalidate()
    endActivity()
  }
}
