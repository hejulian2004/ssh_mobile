import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Darwin

struct MacInputDisplay: Equatable {
  let id: String
  let rect: CGRect
  let label: String

  static func list() -> [MacInputDisplay] {
    NSScreen.screens.compactMap { screen in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
        let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
      else { return nil }
      let rect = CGDisplayBounds(number.uint32Value)
      return MacInputDisplay(
        id: CFUUIDCreateString(nil, uuid) as String,
        rect: rect,
        label: screen.localizedName
      )
    }
  }
}

enum MacInputSharingEnvironment {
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
      let rawPrefix = mask.leadingZeroBitCount == 0 ? (~mask).leadingZeroBitCount : 0
      let isP2P = (flags & IFF_POINTOPOINT) != 0
      // Accept RFC1918/link-local broadcast adapters and active point-to-point
      // overlay/TUN adapters (e.g. Tailscale/WireGuard in 100.64.0.0/10 or RFC1918).
      if isP2P && !isSharedCgnat(ip) && !isPrivate(ip) { continue }
      var prefix = rawPrefix
      if prefix == 32 && isSharedCgnat(ip) {
        prefix = 10
      } else if prefix < 8 || prefix > 31 || mask != UInt32.max << (32 - prefix) {
        continue
      }
      guard isPrivateOrLinkLocal(ip) || isSharedCgnat(ip) else { continue }
      networks[ip] = Int32(prefix)
    }
    return networks.keys.sorted().prefix(32).flatMap { [Int32(bitPattern: $0), networks[$0]!] }
  }

  /// True when `ip` (host byte order) is RFC1918 private.
  private static func isPrivate(_ ip: UInt32) -> Bool {
    let first = (ip >> 24) & 0xFF
    let second = (ip >> 16) & 0xFF
    return first == 10
      || (first == 172 && (16...31).contains(second))
      || (first == 192 && second == 168)
  }

  /// True when `ip` (host byte order) is RFC6598 shared address space (`100.64.0.0/10`).
  private static func isSharedCgnat(_ ip: UInt32) -> Bool {
    let first = (ip >> 24) & 0xFF
    let second = (ip >> 16) & 0xFF
    return first == 100 && (64...127).contains(second)
  }

  /// True when `ip` (host byte order) is RFC1918 private or IPv4 link-local.
  private static func isPrivateOrLinkLocal(_ ip: UInt32) -> Bool {
    let first = (ip >> 24) & 0xFF
    let second = (ip >> 16) & 0xFF
    return isPrivate(ip) || (first == 169 && second == 254)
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

  private let library: UnsafeMutableRawPointer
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
