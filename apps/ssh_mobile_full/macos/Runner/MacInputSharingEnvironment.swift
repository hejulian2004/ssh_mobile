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
  static var permitted: Bool {
    CGPreflightListenEventAccess() && CGPreflightPostEventAccess()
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
    if !CGPreflightPostEventAccess() { items.append("post") }
    return items
  }

  static func request(_ kind: String) -> Bool {
    switch kind {
    case "listen":
      _ = CGRequestListenEventAccess()
      openSettings("Privacy_ListenEvent")
    case "post":
      _ = CGRequestPostEventAccess()
      let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
      openSettings("Privacy_Accessibility")
    default:
      break
    }
    return permitted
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
        flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
        let address = iface.ifa_addr, Int32(address.pointee.sa_family) == AF_INET,
        let netmask = iface.ifa_netmask
      else { continue }
      let ip = UInt32(bigEndian: UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr)
      let mask = UInt32(bigEndian: UnsafeRawPointer(netmask).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr)
      let prefix = mask.leadingZeroBitCount == 0 ? (~mask).leadingZeroBitCount : 0
      guard prefix >= 8, prefix <= 31, mask == UInt32.max << (32 - prefix) else { continue }
      networks[ip] = Int32(prefix)
    }
    return networks.keys.sorted().prefix(32).flatMap { [Int32(bitPattern: $0), networks[$0]!] }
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
