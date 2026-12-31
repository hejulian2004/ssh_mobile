// Same-runtime dynamic symbol bridge into the already-loaded libnetwork_ffi.dylib.
import Darwin
import Foundation
import MachO

/// Typed macOS native media error translated into Flutter `PlatformException` codes.
public struct MacosMediaError: Error, Equatable {
  public let code: String
  public let message: String

  /// Creates a typed macOS media error with a stable platform-channel error code.
  public init(_ code: String, _ message: String) {
    self.code = code
    self.message = message
  }
}

/// Abstract bridge for native owner lifecycle, H.264 ingress, and stats queries.
public protocol NativeMediaBridgeProtocol: AnyObject {
  /// Verifies that the loaded native runtime matches ABI version 1.
  func ensureAvailable() throws

  /// Validates an owner token without mutating its started state.
  func validateOwner(_ ownerId: UInt64) -> Int32

  /// Starts a generation-bound native media owner.
  func startOwner(_ ownerId: UInt64) -> Int32

  /// Stops a generation-bound native media owner.
  func stopOwner(_ ownerId: UInt64) -> Int32

  /// Requests a fresh H.264 keyframe through the native owner.
  func requestKeyframe(_ ownerId: UInt64) -> Int32

  /// Applies a bounded H.264 sender adaptation target through the native owner.
  func applyAdaptation(
    ownerId: UInt64,
    bitrateKbps: UInt32,
    framerate: UInt32,
    width: UInt32,
    height: UInt32,
    reason: UInt32
  ) -> Int32

  /// Pushes one Annex-B H.264 access unit into the Rust realtime media owner.
  func pushH264(
    ownerId: UInt64,
    metadata: SshNetRealtimeMediaFrameMetadata,
    payload: Data
  ) -> Int32

  /// Reads bounded payload-free statistics from the Rust realtime media owner.
  func readStats(ownerId: UInt64) throws -> SshNetRealtimeMediaStats
}

/// Dynamically resolves Rust `libnetwork_ffi.dylib` symbols from the already-loaded process.
///
/// Never calls `dlopen` to load a second copy of the library; uses `RTLD_DEFAULT`
/// and `RTLD_NOLOAD` over currently loaded Mach-O images so the sender shares the
/// exact same Rust `NetworkRuntime` instance as Dart.
public final class LoadedNetworkFfiBridge: NativeMediaBridgeProtocol {
  public static let expectedAbiVersion: UInt32 = 1
  public static let frameDroppedStatus: Int32 = 1

  private typealias AbiVersionFn = @convention(c) () -> UInt32
  private typealias OwnerOpFn = @convention(c) (UInt64) -> Int32
  private typealias ApplyAdaptationFn = @convention(c) (
    UInt64, UInt32, UInt32, UInt32, UInt32, UInt32
  ) -> Int32
  private typealias PushH264Fn = @convention(c) (
    UInt64,
    SshNetRealtimeMediaFrameMetadata,
    UnsafePointer<UInt8>?,
    Int
  ) -> Int32
  private typealias ReadStatsFn = @convention(c) (
    UInt64,
    UnsafeMutablePointer<SshNetRealtimeMediaStats>?
  ) -> Int32

  private let lock = NSLock()
  private var abiVersionFn: AbiVersionFn?
  private var validateOwnerFn: OwnerOpFn?
  private var startOwnerFn: OwnerOpFn?
  private var stopOwnerFn: OwnerOpFn?
  private var requestKeyframeFn: OwnerOpFn?
  private var applyAdaptationFn: ApplyAdaptationFn?
  private var pushH264Fn: PushH264Fn?
  private var readStatsFn: ReadStatsFn?

  /// Creates a lazy dynamic resolver for the already-loaded `libnetwork_ffi.dylib`.
  public init() {}

  /// Ensures all required `ssh_net_*` symbols are resolved and ABI version == 1.
  public func ensureAvailable() throws {
    lock.lock()
    defer { lock.unlock() }
    try resolveLocked()
  }

  /// Validates an owner token without changing its started state.
  public func validateOwner(_ ownerId: UInt64) -> Int32 {
    guard ownerId != 0 else { return -1 }
    guard let fn = resolveFunction({ $0.validateOwnerFn }) else { return -9 }
    return fn(ownerId)
  }

  /// Starts a native owner for capture ingress.
  public func startOwner(_ ownerId: UInt64) -> Int32 {
    guard ownerId != 0 else { return -1 }
    guard let fn = resolveFunction({ $0.startOwnerFn }) else { return -9 }
    return fn(ownerId)
  }

  /// Stops a native owner so late frames are rejected.
  public func stopOwner(_ ownerId: UInt64) -> Int32 {
    guard ownerId != 0 else { return -1 }
    guard let fn = resolveFunction({ $0.stopOwnerFn }) else { return -9 }
    return fn(ownerId)
  }

  /// Requests an IDR keyframe from the native owner.
  public func requestKeyframe(_ ownerId: UInt64) -> Int32 {
    guard ownerId != 0 else { return -1 }
    guard let fn = resolveFunction({ $0.requestKeyframeFn }) else { return -9 }
    return fn(ownerId)
  }

  /// Applies a bounded H.264 adaptation target in the native owner.
  public func applyAdaptation(
    ownerId: UInt64,
    bitrateKbps: UInt32,
    framerate: UInt32,
    width: UInt32,
    height: UInt32,
    reason: UInt32
  ) -> Int32 {
    guard ownerId != 0 else { return -1 }
    guard let fn = resolveFunction({ $0.applyAdaptationFn }) else { return -9 }
    return fn(ownerId, bitrateKbps, framerate, width, height, reason)
  }

  /// Pushes one H.264 Annex-B frame into the native owner ID.
  public func pushH264(
    ownerId: UInt64,
    metadata: SshNetRealtimeMediaFrameMetadata,
    payload: Data
  ) -> Int32 {
    guard ownerId != 0, !payload.isEmpty else { return -1 }
    guard let fn = resolveFunction({ $0.pushH264Fn }) else { return -9 }
    return payload.withUnsafeBytes { rawBuffer -> Int32 in
      guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
        return -1
      }
      return fn(ownerId, metadata, base, payload.count)
    }
  }

  /// Reads native owner statistics for [ownerId].
  public func readStats(ownerId: UInt64) throws -> SshNetRealtimeMediaStats {
    guard ownerId != 0 else {
      throw MacosMediaError("invalid_argument", "Missing native owner token.")
    }
    guard let fn = resolveFunction({ $0.readStatsFn }) else {
      throw MacosMediaError("driver_unavailable", "Native media stats symbol unavailable.")
    }
    var stats = SshNetRealtimeMediaStats()
    let status = fn(ownerId, &stats)
    if status != 0 {
      throw Self.mapStatusError(status)
    }
    if stats.queue_capacity != 3 || stats.queue_depth > 3 {
      throw MacosMediaError(
        "backend_failure",
        "Native media statistics violated the fixed three-frame queue ABI."
      )
    }
    return stats
  }

  /// Resolves and returns one cached C function pointer under [lock].
  private func resolveFunction<T>(_ getter: (LoadedNetworkFfiBridge) -> T?) -> T? {
    lock.lock()
    defer { lock.unlock() }
    do {
      try resolveLocked()
      return getter(self)
    } catch {
      return nil
    }
  }

  /// Resolves `ssh_net_*` symbols from already-loaded images while holding [lock].
  private func resolveLocked() throws {
    if pushH264Fn != nil && readStatsFn != nil && startOwnerFn != nil {
      return
    }
    guard
      let abiSym = Self.lookupLoadedSymbol("ssh_net_abi_version"),
      let validateSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_validate"),
      let startSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_start"),
      let stopSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_stop"),
      let keyframeSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_request_keyframe"),
      let adaptSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_apply_adaptation"),
      let pushSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_push_h264"),
      let statsSym = Self.lookupLoadedSymbol("ssh_net_realtime_media_owner_read_stats")
    else {
      throw MacosMediaError(
        "driver_unavailable",
        "Loaded libnetwork_ffi runtime symbols were not found in this process."
      )
    }
    let abi = unsafeBitCast(abiSym, to: AbiVersionFn.self)
    guard abi() == Self.expectedAbiVersion else {
      throw MacosMediaError(
        "driver_unavailable",
        "Loaded libnetwork_ffi ABI version did not match expected version 1."
      )
    }
    abiVersionFn = abi
    validateOwnerFn = unsafeBitCast(validateSym, to: OwnerOpFn.self)
    startOwnerFn = unsafeBitCast(startSym, to: OwnerOpFn.self)
    stopOwnerFn = unsafeBitCast(stopSym, to: OwnerOpFn.self)
    requestKeyframeFn = unsafeBitCast(keyframeSym, to: OwnerOpFn.self)
    applyAdaptationFn = unsafeBitCast(adaptSym, to: ApplyAdaptationFn.self)
    pushH264Fn = unsafeBitCast(pushSym, to: PushH264Fn.self)
    readStatsFn = unsafeBitCast(statsSym, to: ReadStatsFn.self)
  }

  /// Looks up a symbol via `RTLD_DEFAULT` or `RTLD_NOLOAD` on loaded `libnetwork_ffi` images.
  private static func lookupLoadedSymbol(_ name: String) -> UnsafeMutableRawPointer? {
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    if let direct = dlsym(rtldDefault, name) {
      return direct
    }
    let count = _dyld_image_count()
    for index in 0..<count {
      guard let cName = _dyld_get_image_name(index) else { continue }
      let imageName = String(cString: cName)
      if !imageName.contains("network_ffi") { continue }
      guard let handle = dlopen(cName, RTLD_NOW | RTLD_NOLOAD) else { continue }
      if let sym = dlsym(handle, name) {
        return sym
      }
    }
    return nil
  }

  /// Parses a non-zero unsigned decimal native owner token string.
  public static func parseOwnerToken(_ raw: String?) -> UInt64? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty,
      let parsed = UInt64(trimmed),
      parsed != 0
    else {
      return nil
    }
    return parsed
  }

  /// Maps a Dart adaptation reason name to the Rust FFI numeric code.
  public static func adaptationReasonCode(_ reason: String?) -> UInt32? {
    switch reason {
    case "steady":
      return 0
    case "congestion":
      return 1
    case "recovery":
      return 2
    default:
      return nil
    }
  }

  /// Maps a Rust `ssh_net_realtime_media_*` status code to a [MacosMediaError].
  public static func mapStatusError(_ status: Int32) -> MacosMediaError {
    switch status {
    case -1:
      return MacosMediaError("invalid_argument", "Native media rejected an invalid argument.")
    case -4:
      return MacosMediaError("session_released", "Native media session was already released.")
    case -5:
      return MacosMediaError("stale_generation", "Native media owner generation is stale.")
    case -6, -12:
      return MacosMediaError("stale_endpoint", "Native media endpoint is stale.")
    case -7:
      return MacosMediaError("direction_mismatch", "Native media endpoint direction mismatched.")
    case -8:
      return MacosMediaError("duplicate_endpoint", "Native media endpoint already exists.")
    case -9:
      return MacosMediaError("driver_unavailable", "Native media runtime driver is unavailable.")
    case -10:
      return MacosMediaError("peer_mismatch", "Native media peer identity mismatched.")
    case -11:
      return MacosMediaError("frame_rejected", "Native media queue rejected the frame.")
    default:
      return MacosMediaError("backend_failure", "Native media operation failed (status=\(status)).")
    }
  }

  /// Returns whether a push status code represents a terminal lifecycle/identity failure.
  public static func isFatalPushStatus(_ status: Int32) -> Bool {
    status != 0 && status != frameDroppedStatus
  }
}
