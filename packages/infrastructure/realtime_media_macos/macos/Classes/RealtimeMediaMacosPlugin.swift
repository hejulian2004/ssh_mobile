// FlutterMacOS plugin entry point for unidirectional macOS single-window screen sharing.
import Cocoa
import FlutterMacOS

/// MethodChannel plugin owning macOS ScreenCaptureKit + VideoToolbox send sessions.
public final class RealtimeMediaMacosPlugin: NSObject, FlutterPlugin {
  private static let channelName = "ssh_mobile/realtime_media/macos"

  private let bridge: NativeMediaBridgeProtocol = LoadedNetworkFfiBridge()
  private let catalog = MacosWindowCatalog()
  private let registry = MacosCaptureOwnerRegistry()

  /// Registers [RealtimeMediaMacosPlugin] on `ssh_mobile/realtime_media/macos`.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = RealtimeMediaMacosPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  /// Dispatches bounded lifecycle, catalog, and statistics method calls from Dart.
  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = (call.arguments as? [String: Any]) ?? [:]
    switch call.method {
    case "listSources":
      handleListSources(result: result)
    case "openScreenRecordingSettings":
      handleOpenScreenRecordingSettings(result: result)
    case "startCapture":
      handleStartCapture(args: args, result: result)
    case "attachRemoteVideoSurface":
      handleUnsupportedReceive(args: args, result: result)
    case "detach":
      handleDetach(args: args, result: result)
    case "release":
      handleRelease(args: args, result: result)
    case "readStats":
      handleReadStats(args: args, result: result)
    case "requestKeyframe":
      handleRequestKeyframe(args: args, result: result)
    case "resetDecoder":
      handleUnsupportedReceive(args: args, result: result)
    case "applyAdaptation":
      handleApplyAdaptation(args: args, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Opens macOS System Settings -> Privacy & Security -> Screen Recording.
  private func handleOpenScreenRecordingSettings(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
      ) {
        NSWorkspace.shared.open(url)
      }
      result(nil)
    }
  }

  /// Enumerates shareable macOS application windows (macOS 12.3+).
  private func handleListSources(result: @escaping FlutterResult) {
    guard #available(macOS 12.3, *) else {
      replyError(result, MacosMediaError("driver_unavailable", "macOS 12.3+ is required for ScreenCaptureKit."))
      return
    }
    MacosWindowCaptureSession.listShareableWindows(catalog: catalog) { outcome in
      DispatchQueue.main.async {
        switch outcome {
        case .success(let descriptors):
          result(descriptors.map { $0.toChannelMap() })
        case .failure(let error):
          self.replyError(result, error)
        }
      }
    }
  }

  /// Starts single-window ScreenCaptureKit capture and VideoToolbox H.264 ingress.
  private func handleStartCapture(args: [String: Any], result: @escaping FlutterResult) {
    guard #available(macOS 12.3, *) else {
      replyError(result, MacosMediaError("driver_unavailable", "macOS 12.3+ is required for ScreenCaptureKit."))
      return
    }
    guard let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String) else {
      replyError(result, MacosMediaError("invalid_argument", "A native owner token is required."))
      return
    }
    guard let direction = args["direction"] as? String, direction == "send" else {
      replyError(result, MacosMediaError("direction_mismatch", "macOS capture requires a send owner."))
      return
    }
    guard let sourceKind = args["source_kind"] as? String, sourceKind == "window" else {
      replyError(result, MacosMediaError("invalid_argument", "macOS v1 supports single-window capture only."))
      return
    }
    guard let sourceId = args["source_id"] as? String,
      let descriptor = catalog.lookup(sourceId)
    else {
      replyError(result, MacosMediaError("capture_source_ended", "The selected window source token is unknown or stale."))
      return
    }
    let codecModeRaw = (args["codec_mode"] as? String) ?? "automatic"
    guard let codecMode = MacosCodecMode(rawValue: codecModeRaw) else {
      replyError(result, MacosMediaError("invalid_argument", "Invalid codec_mode argument."))
      return
    }

    guard let generationNum = args["generation"] as? NSNumber, generationNum.int64Value > 0 else {
      replyError(result, MacosMediaError("invalid_argument", "A positive generation is required."))
      return
    }
    let generation = generationNum.uint64Value

    do {
      try bridge.ensureAvailable()
    } catch let error as MacosMediaError {
      replyError(result, error)
      return
    } catch {
      replyError(result, MacosMediaError("driver_unavailable", "Native media bridge is unavailable."))
      return
    }

    guard let pending = registry.beginStart(ownerId: ownerId, generation: generation) else {
      replyError(result, MacosMediaError("duplicate_endpoint", "Capture is already pending or active for this owner."))
      return
    }

    let validateStatus = bridge.validateOwner(ownerId)
    if validateStatus != 0 {
      _ = registry.failStart(ownerId: ownerId, token: pending.token)
      replyError(result, LoadedNetworkFfiBridge.mapStatusError(validateStatus))
      return
    }
    let startStatus = bridge.startOwner(ownerId)
    if startStatus != 0 {
      _ = registry.failStart(ownerId: ownerId, token: pending.token)
      replyError(result, LoadedNetworkFfiBridge.mapStatusError(startStatus))
      return
    }

    MacosWindowCaptureSession.start(
      ownerId: ownerId,
      target: descriptor,
      catalog: catalog,
      cancellation: pending.cancellation,
      codecMode: codecMode,
      bridge: bridge
    ) { outcome in
      DispatchQueue.main.async {
        switch outcome {
        case .success(let session):
          if !self.registry.commitStart(
            ownerId: ownerId,
            token: pending.token,
            session: session
          ) {
            // Detach or release invalidated this startup attempt; stop ONLY
            // this stale session and never stop a potentially restarted owner.
            session.stop()
            self.replyError(
              result,
              MacosMediaError(
                "stale_endpoint",
                "Capture owner was stopped or released before startup completed."
              )
            )
            return
          }
          result(nil)
        case .failure(let error):
          if self.registry.failStart(ownerId: ownerId, token: pending.token) {
            _ = self.bridge.stopOwner(ownerId)
          }
          self.replyError(result, error)
        }
      }
    }
  }

  /// Fails closed for receive/decode calls in v1 unidirectional macOS sender mode.
  private func handleUnsupportedReceive(args: [String: Any], result: @escaping FlutterResult) {
    let direction = args["direction"] as? String
    if direction != "receive" {
      replyError(
        result,
        MacosMediaError("direction_mismatch", "macOS v1 supports send-only window sharing.")
      )
      return
    }
    replyError(
      result,
      MacosMediaError("decoder_unavailable", "macOS remote video decoding is not enabled in v1.")
    )
  }

  /// Stops active capture and transitions the native owner to stopped.
  private func handleDetach(args: [String: Any], result: @escaping FlutterResult) {
    guard let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String) else {
      replyError(result, MacosMediaError("invalid_argument", "A native owner token is required."))
      return
    }
    stopAndRemoveSession(ownerId: ownerId)
    _ = bridge.stopOwner(ownerId)
    result(nil)
  }

  /// Idempotently stops active capture, stops the native owner, and clears local state.
  private func handleRelease(args: [String: Any], result: @escaping FlutterResult) {
    if let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String) {
      stopAndRemoveSession(ownerId: ownerId)
      _ = bridge.stopOwner(ownerId)
    }
    result(nil)
  }

  /// Validates the native owner, merges native + local counters, and surfaces terminal errors.
  private func handleReadStats(args: [String: Any], result: @escaping FlutterResult) {
    guard let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String) else {
      replyError(result, MacosMediaError("invalid_argument", "A native owner token is required."))
      return
    }
    let validateStatus = bridge.validateOwner(ownerId)
    if validateStatus != 0 {
      stopAndRemoveSession(ownerId: ownerId)
      replyError(result, LoadedNetworkFfiBridge.mapStatusError(validateStatus))
      return
    }

    let nativeStats: SshNetRealtimeMediaStats
    do {
      nativeStats = try bridge.readStats(ownerId: ownerId)
    } catch let error as MacosMediaError {
      replyError(result, error)
      return
    } catch {
      replyError(result, MacosMediaError("backend_failure", "Failed to read native media statistics."))
      return
    }

    var width = 0
    var height = 0
    var framesCaptured: UInt64 = 0
    var framesSent: UInt64 = 0
    var localDropped: UInt64 = 0
    if #available(macOS 12.3, *), let session = activeSession(ownerId: ownerId) {
      let local = session.readStats()
      if let terminal = local.terminalError {
        replyError(result, terminal)
        return
      }
      width = local.width
      height = local.height
      framesCaptured = local.framesCaptured
      framesSent = local.framesSent
      localDropped = local.framesDropped
    }

    let totalDropped = localDropped &+ nativeStats.dropped
    result([
      "width": width,
      "height": height,
      "frames_captured": Self.boundedInt64(framesCaptured),
      "frames_sent": Self.boundedInt64(framesSent),
      "frames_dropped": Self.boundedInt64(totalDropped),
      "frames_decoded": 0,
      "frames_rendered": 0,
      "packets_sent": Self.boundedInt64(nativeStats.packets_sent),
      "packets_received": Self.boundedInt64(nativeStats.packets_received),
      "packets_lost": Self.boundedInt64(nativeStats.packets_lost),
      "frames_recovered": Self.boundedInt64(nativeStats.frames_recovered),
      "keyframe_requests": Self.boundedInt64(nativeStats.keyframe_requests),
      "jitter_ms": Self.boundedInt64(nativeStats.jitter_ms),
      "rtt_ms": Self.boundedInt64(nativeStats.rtt_ms),
      "queue_depth": Int(nativeStats.queue_depth),
      "queue_capacity": Int(nativeStats.queue_capacity),
    ])
  }

  /// Requests an IDR keyframe from both the native runtime owner and VideoToolbox.
  private func handleRequestKeyframe(args: [String: Any], result: @escaping FlutterResult) {
    guard let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String) else {
      replyError(result, MacosMediaError("invalid_argument", "A native owner token is required."))
      return
    }
    let status = bridge.requestKeyframe(ownerId)
    if status != 0 {
      replyError(result, LoadedNetworkFfiBridge.mapStatusError(status))
      return
    }
    if #available(macOS 12.3, *), let session = activeSession(ownerId: ownerId) {
      session.requestKeyframe()
    }
    result(nil)
  }

  /// Applies bounded bitrate and framerate adaptation to the native owner and VideoToolbox.
  private func handleApplyAdaptation(args: [String: Any], result: @escaping FlutterResult) {
    guard let ownerId = LoadedNetworkFfiBridge.parseOwnerToken(args["owner_token"] as? String),
      let bitrateKbps = (args["bitrate_kbps"] as? NSNumber)?.intValue,
      let framerate = (args["framerate"] as? NSNumber)?.intValue,
      let width = (args["width"] as? NSNumber)?.intValue,
      let height = (args["height"] as? NSNumber)?.intValue,
      let reasonCode = LoadedNetworkFfiBridge.adaptationReasonCode(args["reason"] as? String),
      bitrateKbps > 0, framerate > 0, width >= 0, height >= 0
    else {
      replyError(result, MacosMediaError("invalid_argument", "Invalid adaptation arguments."))
      return
    }

    if #available(macOS 12.3, *), let session = activeSession(ownerId: ownerId) {
      if width > 0 && height > 0 && (width != session.encodedWidth || height != session.encodedHeight) {
        replyError(
          result,
          MacosMediaError(
            "recreate_required",
            "macOS encoder resolution changes require recreating the media owner."
          )
        )
        return
      }
      let nativeStatus = bridge.applyAdaptation(
        ownerId: ownerId,
        bitrateKbps: UInt32(bitrateKbps),
        framerate: UInt32(framerate),
        width: UInt32(width),
        height: UInt32(height),
        reason: reasonCode
      )
      if nativeStatus != 0 {
        replyError(result, LoadedNetworkFfiBridge.mapStatusError(nativeStatus))
        return
      }
      do {
        try session.applyAdaptation(
          bitrateKbps: bitrateKbps,
          framerate: framerate,
          width: width,
          height: height
        )
        result(nil)
      } catch let error as MacosMediaError {
        replyError(result, error)
      } catch {
        replyError(result, MacosMediaError("encoder_failed", "Failed to apply encoder adaptation."))
      }
      return
    }

    replyError(result, MacosMediaError("driver_unavailable", "No active macOS capture session for adaptation."))
  }

  @available(macOS 12.3, *)
  private func activeSession(ownerId: UInt64) -> MacosWindowCaptureSession? {
    registry.activeSession(ownerId: ownerId) as? MacosWindowCaptureSession
  }

  /// Stops and removes any pending or active capture session for [ownerId].
  private func stopAndRemoveSession(ownerId: UInt64) {
    let removed = registry.invalidateAndTakeActive(ownerId: ownerId)
    if #available(macOS 12.3, *), let session = removed as? MacosWindowCaptureSession {
      session.stop()
    }
  }

  /// Clamps a `UInt64` counter into signed `Int64` for Flutter standard codec safety.
  private static func boundedInt64(_ value: UInt64) -> Int64 {
    value > UInt64(Int64.max) ? Int64.max : Int64(value)
  }

  /// Replies with a typed `FlutterError`.
  private func replyError(_ result: @escaping FlutterResult, _ error: MacosMediaError) {
    result(FlutterError(code: error.code, message: error.message, details: nil))
  }
}
