// ScreenCaptureKit single-window catalog and capture-to-H.264 pipeline for macOS 12.3+.
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation

#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

/// Bounded capture source descriptor returned to Dart via `listSources`.
public struct MacosWindowSourceDescriptor: Equatable {
  public let token: String
  public let windowID: CGWindowID
  public let ownerPid: pid_t
  public let label: String
  public let width: Int
  public let height: Int

  /// Serializes this window descriptor into the platform-channel map format.
  public func toChannelMap() -> [String: Any] {
    [
      "id": token,
      "kind": "window",
      "label": label,
      "width": width,
      "height": height,
    ]
  }
}

/// Snapshot of local capture/encoder counters and terminal failure state.
public struct MacosLocalCaptureStats {
  public let width: Int
  public let height: Int
  public let framesCaptured: UInt64
  public let framesSent: UInt64
  public let framesDropped: UInt64
  public let terminalError: MacosMediaError?
}

/// Thread-safe catalog binding opaque `win:<gen>:<windowID>` tokens to `(windowID, pid)`.
public final class MacosWindowCatalog {
  private let lock = NSLock()
  private var generation: UInt64 = 0
  private var entries: [String: MacosWindowSourceDescriptor] = [:]

  /// Creates an empty single-window catalog.
  public init() {}

  /// Replaces the catalog with a fresh generation of shareable window descriptors.
  public func replace(
    rawWindows: [(windowID: CGWindowID, ownerPid: pid_t, label: String, width: Int, height: Int)]
  ) -> [MacosWindowSourceDescriptor] {
    lock.lock()
    defer { lock.unlock() }
    generation += 1
    let gen = generation
    var nextEntries: [String: MacosWindowSourceDescriptor] = [:]
    var ordered: [MacosWindowSourceDescriptor] = []
    ordered.reserveCapacity(rawWindows.count)

    for item in rawWindows {
      guard item.windowID != 0, item.ownerPid > 0, item.width >= 64, item.height >= 64 else {
        continue
      }
      let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
      let boundedLabel = trimmed.isEmpty ? "Window \(item.windowID)" : String(trimmed.prefix(128))
      let token = "win:\(gen):\(item.windowID)"
      let descriptor = MacosWindowSourceDescriptor(
        token: token,
        windowID: item.windowID,
        ownerPid: item.ownerPid,
        label: boundedLabel,
        width: item.width,
        height: item.height
      )
      nextEntries[token] = descriptor
      ordered.append(descriptor)
    }
    entries = nextEntries
    return ordered
  }

  /// Looks up a previously enumerated token without re-enumerating windows.
  public func lookup(_ token: String) -> MacosWindowSourceDescriptor? {
    lock.lock()
    defer { lock.unlock() }
    return entries[token]
  }
}

/// Single-window ScreenCaptureKit capture + VideoToolbox H.264 sender session.
@available(macOS 12.3, *)
public final class MacosWindowCaptureSession: NSObject {
  private static let keepaliveIntervalSeconds: Double = 0.2
  private static let livenessCheckIntervalSeconds: Double = 1.0
  private static let excludedBundlePrefixes: [String] = [
    "com.apple.dock",
    "com.apple.controlcenter",
    "com.apple.notificationcenterui",
    "com.apple.WindowManager",
    "com.apple.Spotlight",
  ]

  public let ownerId: UInt64
  public let target: MacosWindowSourceDescriptor
  public let encodedWidth: Int
  public let encodedHeight: Int

  private let bridge: NativeMediaBridgeProtocol
  private let cancellation: MacosCaptureCancellationToken
  private let captureQueue: DispatchQueue
  private let stateLock = NSLock()
  private let timestampClock = MacosRtpTimestampClock()
  private let ptsTracker = MacosKeepalivePtsTracker()

  private var encoder: MacosVideoToolboxEncoder?
  private var stream: SCStream?
  private var keepaliveTimer: DispatchSourceTimer?
  private var livenessTimer: DispatchSourceTimer?
  private var lastPixelBuffer: CVPixelBuffer?
  private var lastFrameHostUptime: Double = 0
  private var stopped: Bool = false
  private var framesCaptured: UInt64 = 0
  private var framesSent: UInt64 = 0
  private var framesDropped: UInt64 = 0
  private var terminalError: MacosMediaError?

  /// Enumerates shareable normal application windows after verifying Screen Recording permission.
  public static func listShareableWindows(
    catalog: MacosWindowCatalog,
    completion: @escaping (Result<[MacosWindowSourceDescriptor], MacosMediaError>) -> Void
  ) {
    guard CGPreflightScreenCaptureAccess() else {
      // Register the app in System Settings -> Screen & System Audio Recording
      // via the public CoreGraphics prompt API while still failing closed.
      _ = CGRequestScreenCaptureAccess()
      completion(
        .failure(
          MacosMediaError(
            "permission_denied",
            "macOS Screen Recording permission is required to list application windows."
          )
        )
      )
      return
    }
    SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) {
      content, error in
      if let error = error {
        let code = CGPreflightScreenCaptureAccess() ? "backend_failure" : "permission_denied"
        let errCode = (error as NSError).code
        completion(.failure(MacosMediaError(code, "Failed to enumerate shareable windows (code=\(errCode)).")))
        return
      }
      guard let content = content else {
        completion(.failure(MacosMediaError("backend_failure", "ScreenCaptureKit returned no content.")))
        return
      }
      let currentPid = ProcessInfo.processInfo.processIdentifier
      var raw: [(CGWindowID, pid_t, String, Int, Int)] = []
      for window in content.windows {
        guard window.windowLayer == 0 else { continue }
        guard let app = window.owningApplication else { continue }
        if app.processID <= 0 || app.processID == currentPid { continue }
        if excludedBundlePrefixes.contains(app.bundleIdentifier) { continue }
        let width = Int(window.frame.width.rounded())
        let height = Int(window.frame.height.rounded())
        guard width >= 64, height >= 64 else { continue }
        let title = (window.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label: String
        if !appName.isEmpty && !title.isEmpty {
          label = "\(appName) - \(title)"
        } else if !title.isEmpty {
          label = title
        } else if !appName.isEmpty {
          label = appName
        } else {
          continue
        }
        raw.append((window.windowID, app.processID, label, width, height))
      }
      completion(.success(catalog.replace(rawWindows: raw)))
    }
  }

  /// Creates and starts a capture session bound to one explicitly selected window.
  public static func start(
    ownerId: UInt64,
    target: MacosWindowSourceDescriptor,
    catalog: MacosWindowCatalog,
    cancellation: MacosCaptureCancellationToken,
    codecMode: MacosCodecMode,
    bridge: NativeMediaBridgeProtocol,
    completion: @escaping (Result<MacosWindowCaptureSession, MacosMediaError>) -> Void
  ) {
    guard CGPreflightScreenCaptureAccess() else {
      completion(
        .failure(
          MacosMediaError(
            "permission_denied",
            "macOS Screen Recording permission is required to start window capture."
          )
        )
      )
      return
    }
    MacosCaptureLifecycleGuard.runGuardedStart(
      cancellation: cancellation,
      fetchWindow: { finishLookup in
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) {
          content, error in
          if let error = error {
            let code = CGPreflightScreenCaptureAccess() ? "backend_failure" : "permission_denied"
            let errCode = (error as NSError).code
            finishLookup(
              .failure(MacosMediaError(code, "ScreenCaptureKit lookup failed (code=\(errCode))."))
            )
            return
          }
          guard catalog.lookup(target.token) == target else {
            finishLookup(
              .failure(
                MacosMediaError(
                  "capture_source_ended",
                  "The selected window catalog generation is no longer current."
                )
              )
            )
            return
          }
          guard let content = content,
            let matched = content.windows.first(where: {
              $0.windowID == target.windowID && $0.owningApplication?.processID == target.ownerPid
            })
          else {
            finishLookup(
              .failure(
                MacosMediaError(
                  "capture_source_ended",
                  "The selected application window is no longer available."
                )
              )
            )
            return
          }
          finishLookup(.success(matched))
        }
      },
      buildSession: { (matched: SCWindow) throws -> (SCWindow, MacosWindowCaptureSession) in
        let sourceWidth = max(2, Int(matched.frame.width.rounded()))
        let sourceHeight = max(2, Int(matched.frame.height.rounded()))
        guard
          let sized = MacosCaptureTargetSize.compute(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight
          )
        else {
          throw MacosMediaError("capture_source_ended", "The selected window has invalid dimensions.")
        }
        return (
          matched,
          try MacosWindowCaptureSession(
            ownerId: ownerId,
            target: target,
            encodedWidth: sized.width,
            encodedHeight: sized.height,
            cancellation: cancellation,
            codecMode: codecMode,
            bridge: bridge
          )
        )
      },
      startCapture: { (pair: (SCWindow, MacosWindowCaptureSession), finishStart) in
        pair.1.beginStream(window: pair.0, completion: finishStart)
      },
      stopSession: { (pair: (SCWindow, MacosWindowCaptureSession)) in
        pair.1.stop()
      },
      completion: { outcome in
        switch outcome {
        case .success(let pair):
          completion(.success(pair.1))
        case .failure(let error):
          completion(.failure(error))
        }
      }
    )
  }

  private init(
    ownerId: UInt64,
    target: MacosWindowSourceDescriptor,
    encodedWidth: Int,
    encodedHeight: Int,
    cancellation: MacosCaptureCancellationToken,
    codecMode: MacosCodecMode,
    bridge: NativeMediaBridgeProtocol
  ) throws {
    self.ownerId = ownerId
    self.target = target
    self.encodedWidth = encodedWidth
    self.encodedHeight = encodedHeight
    self.cancellation = cancellation
    self.bridge = bridge
    self.captureQueue = DispatchQueue(
      label: "ssh_mobile.realtime_media_macos.capture.\(ownerId)",
      qos: .userInteractive
    )
    super.init()
    self.encoder = try MacosVideoToolboxEncoder(
      width: encodedWidth,
      height: encodedHeight,
      framerate: 60,
      bitrateKbps: 6000,
      codecMode: codecMode,
      onFrame: { [weak self] frame in
        self?.handleEncodedFrame(frame)
      },
      onError: { [weak self] error in
        self?.failClosed(error)
      }
    )
  }

  /// Requests an immediate IDR keyframe from the VideoToolbox encoder.
  public func requestKeyframe() {
    stateLock.lock()
    let activeEncoder = stopped ? nil : encoder
    stateLock.unlock()
    activeEncoder?.forceNextKeyframe()
  }

  /// Applies bounded bitrate and framerate adaptation; rejects resolution changes.
  public func applyAdaptation(
    bitrateKbps: Int,
    framerate: Int,
    width: Int,
    height: Int
  ) throws {
    if width > 0 && height > 0 && (width != encodedWidth || height != encodedHeight) {
      throw MacosMediaError(
        "recreate_required",
        "macOS encoder resolution changes require recreating the media owner."
      )
    }
    stateLock.lock()
    guard !stopped, let activeEncoder = encoder, let activeStream = stream else {
      stateLock.unlock()
      throw MacosMediaError("capture_source_ended", "macOS window capture is not active.")
    }
    stateLock.unlock()

    let clampedFps = max(1, min(framerate, 60))
    try activeEncoder.applyAdaptation(bitrateKbps: bitrateKbps, framerate: clampedFps)
    let config = buildStreamConfiguration(framerate: clampedFps)
    activeStream.updateConfiguration(config) { _ in }
  }

  /// Returns a thread-safe snapshot of local capture/encoder statistics.
  public func readStats() -> MacosLocalCaptureStats {
    stateLock.lock()
    defer { stateLock.unlock() }
    return MacosLocalCaptureStats(
      width: encodedWidth,
      height: encodedHeight,
      framesCaptured: framesCaptured,
      framesSent: framesSent,
      framesDropped: framesDropped,
      terminalError: terminalError
    )
  }

  /// Idempotently stops timers, `SCStream`, and `VTCompressionSession`.
  public func stop() {
    stateLock.lock()
    if stopped {
      stateLock.unlock()
      return
    }
    stopped = true
    let activeStream = stream
    let activeEncoder = encoder
    let activeKeepalive = keepaliveTimer
    let activeLiveness = livenessTimer
    stream = nil
    encoder = nil
    keepaliveTimer = nil
    livenessTimer = nil
    lastPixelBuffer = nil
    stateLock.unlock()

    activeKeepalive?.cancel()
    activeLiveness?.cancel()
    activeStream?.stopCapture { _ in }
    activeEncoder?.invalidate()
  }

  /// Configures and starts the `SCStream` for [window].
  private func beginStream(
    window: SCWindow,
    completion: @escaping (Result<Void, MacosMediaError>) -> Void
  ) {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = buildStreamConfiguration(framerate: 60)
    let createdStream = SCStream(filter: filter, configuration: config, delegate: self)
    do {
      try createdStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
    } catch {
      completion(.failure(MacosMediaError("backend_failure", "Failed to attach ScreenCaptureKit output.")))
      return
    }
    stateLock.lock()
    if stopped || cancellation.isCancelled {
      stateLock.unlock()
      completion(.failure(MacosMediaError("capture_source_ended", "Capture session was stopped before start.")))
      return
    }
    stream = createdStream
    stateLock.unlock()

    createdStream.startCapture { [weak self] error in
      if let error = error {
        let code = CGPreflightScreenCaptureAccess() ? "capture_source_ended" : "permission_denied"
        let errCode = (error as NSError).code
        completion(.failure(MacosMediaError(code, "ScreenCaptureKit failed to start (code=\(errCode)).")))
        return
      }
      guard let self = self else {
        createdStream.stopCapture { _ in }
        completion(.failure(MacosMediaError("capture_source_ended", "Capture session was released during start.")))
        return
      }
      self.stateLock.lock()
      let alreadyStopped = self.stopped || self.cancellation.isCancelled
      self.stateLock.unlock()
      if alreadyStopped {
        createdStream.stopCapture { _ in }
        completion(.failure(MacosMediaError("capture_source_ended", "Capture session was stopped during start.")))
        return
      }
      self.startTimers()
      completion(.success(()))
    }
  }

  /// Builds an `SCStreamConfiguration` for NV12 single-window capture.
  private func buildStreamConfiguration(framerate: Int) -> SCStreamConfiguration {
    let config = SCStreamConfiguration()
    config.width = encodedWidth
    config.height = encodedHeight
    config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, framerate)))
    config.queueDepth = 3
    config.showsCursor = true
    if #available(macOS 13.0, *) {
      config.capturesAudio = false
    }
    return config
  }

  /// Starts bounded static-frame keepalive (5 FPS) and window/permission liveness timers.
  private func startTimers() {
    let keepalive = DispatchSource.makeTimerSource(queue: captureQueue)
    keepalive.schedule(
      deadline: .now() + Self.keepaliveIntervalSeconds,
      repeating: Self.keepaliveIntervalSeconds
    )
    keepalive.setEventHandler { [weak self] in
      self?.repeatLastFrameIfIdle()
    }

    let liveness = DispatchSource.makeTimerSource(queue: captureQueue)
    liveness.schedule(
      deadline: .now() + Self.livenessCheckIntervalSeconds,
      repeating: Self.livenessCheckIntervalSeconds
    )
    liveness.setEventHandler { [weak self] in
      self?.verifyTargetLiveness()
    }

    stateLock.lock()
    if stopped {
      stateLock.unlock()
      return
    }
    keepaliveTimer = keepalive
    livenessTimer = liveness
    stateLock.unlock()

    keepalive.resume()
    liveness.resume()
  }

  /// Repeats the last captured `CVPixelBuffer` at 5 FPS while window content is static.
  private func repeatLastFrameIfIdle() {
    guard !cancellation.isCancelled else { return }
    let hostNow = Self.monotonicUptimeSeconds()
    stateLock.lock()
    guard !stopped, !cancellation.isCancelled,
      let pixelBuffer = lastPixelBuffer,
      let activeEncoder = encoder
    else {
      stateLock.unlock()
      return
    }
    if hostNow - lastFrameHostUptime < Self.keepaliveIntervalSeconds * 0.9 {
      stateLock.unlock()
      return
    }
    guard let keepalivePts = ptsTracker.nextKeepalivePts(hostUptimeSeconds: hostNow) else {
      stateLock.unlock()
      return
    }
    lastFrameHostUptime = hostNow
    stateLock.unlock()

    let pts = CMTime(seconds: keepalivePts, preferredTimescale: 90_000)
    do {
      try activeEncoder.encode(pixelBuffer: pixelBuffer, presentationTime: pts)
    } catch let err as MacosMediaError {
      failClosed(err)
    } catch {
      failClosed(MacosMediaError("encoder_failed", "Keepalive encode failed."))
    }
  }

  /// Returns monotonic process/system uptime in seconds for consistent frame pacing.
  private static func monotonicUptimeSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000.0
  }

  /// Fails closed if Screen Recording permission is revoked or the bound window disappears.
  private func verifyTargetLiveness() {
    if !CGPreflightScreenCaptureAccess() {
      failClosed(
        MacosMediaError("permission_denied", "macOS Screen Recording permission was revoked.")
      )
      return
    }
    guard
      let infoList = CGWindowListCopyWindowInfo(.optionIncludingWindow, target.windowID)
        as? [[String: Any]],
      let info = infoList.first,
      let pidNumber = info[kCGWindowOwnerPID as String] as? NSNumber,
      pid_t(pidNumber.int32Value) == target.ownerPid
    else {
      failClosed(
        MacosMediaError("capture_source_ended", "The shared application window was closed.")
      )
      return
    }
  }

  /// Pushes one encoded Annex-B frame directly into the loaded Rust runtime owner.
  private func handleEncodedFrame(_ frame: MacosEncodedH264Frame) {
    stateLock.lock()
    if stopped || cancellation.isCancelled {
      stateLock.unlock()
      return
    }
    guard let timing = timestampClock.next(ptsSeconds: frame.ptsSeconds) else {
      stateLock.unlock()
      failClosed(
        MacosMediaError(
          "recreate_required",
          "Media session reached the 90 kHz timestamp limit; restart required."
        )
      )
      return
    }
    stateLock.unlock()

    let metadata = SshNetRealtimeMediaFrameMetadata(
      sequence: timing.sequence,
      timestamp: timing.timestamp,
      width: UInt32(frame.width),
      height: UInt32(frame.height),
      keyframe: frame.isKeyframe ? 1 : 0
    )
    guard
      let status = MacosCaptureLifecycleGuard.pushFrameIfActive(
        cancellation: cancellation,
        ownerId: ownerId,
        metadata: metadata,
        payload: frame.data,
        bridge: bridge
      )
    else {
      return
    }
    if status == 0 {
      stateLock.lock()
      framesSent += 1
      stateLock.unlock()
      return
    }
    if status == LoadedNetworkFfiBridge.frameDroppedStatus {
      stateLock.lock()
      framesDropped += 1
      stateLock.unlock()
      return
    }
    failClosed(LoadedNetworkFfiBridge.mapStatusError(status))
  }

  /// Records a terminal error and immediately tears down capture/encoding.
  private func failClosed(_ error: MacosMediaError) {
    stateLock.lock()
    if terminalError == nil {
      terminalError = error
    }
    stateLock.unlock()
    stop()
  }
}

@available(macOS 12.3, *)
extension MacosWindowCaptureSession: SCStreamOutput, SCStreamDelegate {
  /// Receives captured `CVPixelBuffer` frames on [captureQueue] and submits them to VideoToolbox.
  public func stream(
    _ stream: SCStream,
    didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    guard type == .screen, CMSampleBufferDataIsReady(sampleBuffer) else { return }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(
      sampleBuffer,
      createIfNecessary: false
    ) as? [[SCStreamFrameInfo: Any]],
      let rawStatus = attachments.first?[.status] as? Int,
      let frameStatus = SCFrameStatus(rawValue: rawStatus),
      frameStatus != .complete
    {
      return
    }
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

    let hostNow = Self.monotonicUptimeSeconds()
    let rawPts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    let rawPtsSeconds = rawPts.isValid && rawPts.isNumeric ? CMTimeGetSeconds(rawPts) : hostNow

    stateLock.lock()
    guard !stopped, !cancellation.isCancelled, let activeEncoder = encoder else {
      stateLock.unlock()
      return
    }
    framesCaptured += 1
    lastPixelBuffer = pixelBuffer
    lastFrameHostUptime = hostNow
    let normalizedPtsSeconds = ptsTracker.recordRealFrame(
      ptsSeconds: rawPtsSeconds,
      hostUptimeSeconds: hostNow
    )
    stateLock.unlock()

    let effectivePts = CMTime(seconds: normalizedPtsSeconds, preferredTimescale: 90_000)
    do {
      try activeEncoder.encode(pixelBuffer: pixelBuffer, presentationTime: effectivePts)
    } catch let err as MacosMediaError {
      failClosed(err)
    } catch {
      failClosed(MacosMediaError("encoder_failed", "VideoToolbox failed to encode captured frame."))
    }
  }

  /// Fails closed when ScreenCaptureKit terminates the stream (e.g. window closed or permission lost).
  public func stream(_ stream: SCStream, didStopWithError error: Error) {
    let code = CGPreflightScreenCaptureAccess() ? "capture_source_ended" : "permission_denied"
    let errCode = (error as NSError).code
    failClosed(
      MacosMediaError(
        code,
        "ScreenCaptureKit stopped capturing the window (code=\(errCode))."
      )
    )
  }
}
