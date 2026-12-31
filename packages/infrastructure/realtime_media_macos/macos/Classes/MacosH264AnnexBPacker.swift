// Pure H.264 Annex-B packing, validation, 90 kHz timestamping, and 2K sizing helpers.
import CoreMedia
import Foundation

/// Computes aspect-ratio-preserving capture/encode dimensions capped at 2K without upscaling.
public enum MacosCaptureTargetSize {
  public static let defaultMaxWidth: Int = 2560
  public static let defaultMaxHeight: Int = 1440
  public static let maxAllowedWidth: Int = 7680
  public static let maxAllowedHeight: Int = 4320

  /// Computes even output dimensions preserving source aspect ratio and never upscaling.
  public static func compute(
    sourceWidth: Int,
    sourceHeight: Int,
    maxWidth: Int = defaultMaxWidth,
    maxHeight: Int = defaultMaxHeight
  ) -> (width: Int, height: Int)? {
    guard sourceWidth >= 2, sourceHeight >= 2, maxWidth >= 2, maxHeight >= 2 else {
      return nil
    }
    let clampedMaxW = min(maxWidth, maxAllowedWidth)
    let clampedMaxH = min(maxHeight, maxAllowedHeight)
    let scaleW = Double(clampedMaxW) / Double(sourceWidth)
    let scaleH = Double(clampedMaxH) / Double(sourceHeight)
    let scale = min(1.0, min(scaleW, scaleH))

    let rawW = Int((Double(sourceWidth) * scale).rounded(.down))
    let rawH = Int((Double(sourceHeight) * scale).rounded(.down))
    let evenW = max(2, rawW & ~1)
    let evenH = max(2, rawH & ~1)
    return (min(evenW, clampedMaxW & ~1), min(evenH, clampedMaxH & ~1))
  }
}

/// Generates strictly monotonic 90 kHz RTP timestamps bounded by `UInt32.max`.
public final class MacosRtpTimestampClock {
  private var firstPtsSeconds: Double?
  private var lastTimestamp: UInt64 = 0
  private var nextSequence: UInt64 = 1

  /// Creates a new monotonic 90 kHz timestamp and sequence generator.
  public init() {}

  /// Returns the next strictly monotonic `(sequence, timestamp90k)` pair.
  ///
  /// Fails closed (`nil`) if the session exceeds the `UInt32.max` RTP timestamp ceiling.
  public func next(ptsSeconds: Double) -> (sequence: UInt64, timestamp: UInt64)? {
    let finitePts = ptsSeconds.isFinite ? ptsSeconds : 0.0
    if firstPtsSeconds == nil {
      firstPtsSeconds = finitePts
    }
    let elapsed = max(0.0, finitePts - (firstPtsSeconds ?? finitePts))
    let rawTicks = UInt64((elapsed * 90_000.0).rounded())
    let candidate: UInt64
    if nextSequence == 1 {
      candidate = max(1, rawTicks)
    } else {
      candidate = max(lastTimestamp + 1, rawTicks)
    }
    guard candidate <= UInt64(UInt32.max) else {
      return nil
    }
    let sequence = nextSequence
    nextSequence += 1
    lastTimestamp = candidate
    return (sequence, candidate)
  }
}

/// Tracks monotonic presentation timestamps across dynamic frames and static keepalives.
///
/// Always stays on the same timebase as real `SCStream` sample buffers by advancing
/// static keepalive frames as `lastRealPts + monotonicHostDelta`, preventing epoch jumps
/// or `UInt32` 90 kHz overflow when transitioning dynamic -> static -> dynamic.
public final class MacosKeepalivePtsTracker {
  private var lastRealPtsSeconds: Double?
  private var lastRealHostSeconds: Double?
  private var lastEmittedPtsSeconds: Double?

  /// Creates an empty keepalive PTS tracker.
  public init() {}

  /// Records a real captured frame's PTS and monotonic host time, returning normalized PTS.
  public func recordRealFrame(ptsSeconds: Double, hostUptimeSeconds: Double) -> Double {
    let validPts = ptsSeconds.isFinite ? ptsSeconds : (lastEmittedPtsSeconds ?? hostUptimeSeconds)
    let normalizedPts: Double
    if let lastEmitted = lastEmittedPtsSeconds, validPts <= lastEmitted {
      normalizedPts = lastEmitted + 0.0001
    } else {
      normalizedPts = validPts
    }
    lastRealPtsSeconds = normalizedPts
    lastRealHostSeconds = hostUptimeSeconds
    lastEmittedPtsSeconds = normalizedPts
    return normalizedPts
  }

  /// Computes a monotonic keepalive PTS on the exact same timebase as real frames.
  ///
  /// Returns `nil` before any real frame has been observed.
  public func nextKeepalivePts(hostUptimeSeconds: Double) -> Double? {
    guard let basePts = lastRealPtsSeconds, let baseHost = lastRealHostSeconds else {
      return nil
    }
    let delta = max(0.001, hostUptimeSeconds - baseHost)
    let candidate = basePts + delta
    let normalizedPts: Double
    if let lastEmitted = lastEmittedPtsSeconds, candidate <= lastEmitted {
      normalizedPts = lastEmitted + 0.001
    } else {
      normalizedPts = candidate
    }
    lastEmittedPtsSeconds = normalizedPts
    return normalizedPts
  }
}

/// Thread-safe one-way cancellation token shared between the plugin owner
/// registry and an in-flight or active `MacosWindowCaptureSession`.
public final class MacosCaptureCancellationToken {
  private let lock = NSLock()
  private var cancelled = false

  /// Creates an active (uncancelled) token.
  public init() {}

  /// Returns whether cancellation has been signaled.
  public var isCancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return cancelled
  }

  /// Permanently marks this token as cancelled (idempotent).
  public func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
  }
}

/// Handle returned when reserving a `.pending` capture slot before async startup.
public struct MacosPendingCaptureHandle {
  public let token: UUID
  public let generation: UInt64
  public let cancellation: MacosCaptureCancellationToken
}

/// Thread-safe registry tracking pending and active capture sessions per native owner ID.
///
/// Prevents late async `SCStream` start callbacks from registering or leaking a session
/// after `detach` or `release` has already invalidated the owner, and immediately
/// cancels the shared [MacosCaptureCancellationToken] so delayed window lookup callbacks
/// never create an encoder, start capture, or push frames.
public final class MacosCaptureOwnerRegistry {
  private enum Entry {
    case pending(token: UUID, generation: UInt64, cancellation: MacosCaptureCancellationToken)
    case active(
      token: UUID,
      generation: UInt64,
      cancellation: MacosCaptureCancellationToken,
      session: AnyObject
    )
  }

  private let lock = NSLock()
  private var entries: [UInt64: Entry] = [:]

  /// Creates an empty owner registry.
  public init() {}

  /// Reserves an owner slot in `.pending` state before async capture startup begins.
  ///
  /// Returns `nil` if the owner already has a pending or active session.
  public func beginStart(ownerId: UInt64, generation: UInt64) -> MacosPendingCaptureHandle? {
    lock.lock()
    defer { lock.unlock() }
    if entries[ownerId] != nil {
      return nil
    }
    let handle = MacosPendingCaptureHandle(
      token: UUID(),
      generation: generation,
      cancellation: MacosCaptureCancellationToken()
    )
    entries[ownerId] = .pending(
      token: handle.token,
      generation: generation,
      cancellation: handle.cancellation
    )
    return handle
  }

  /// Transitions a matching `.pending` entry to `.active`.
  ///
  /// Returns `false` if the owner was stopped/released or replaced while startup was in flight.
  public func commitStart(ownerId: UInt64, token: UUID, session: AnyObject) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard case let .pending(existingToken, generation, cancellation) = entries[ownerId],
      existingToken == token,
      !cancellation.isCancelled
    else {
      return false
    }
    entries[ownerId] = .active(
      token: token,
      generation: generation,
      cancellation: cancellation,
      session: session
    )
    return true
  }

  /// Clears a matching `.pending` entry after an async startup failure.
  public func failStart(ownerId: UInt64, token: UUID) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard case let .pending(existingToken, _, cancellation) = entries[ownerId],
      existingToken == token
    else {
      return false
    }
    cancellation.cancel()
    entries.removeValue(forKey: ownerId)
    return true
  }

  /// Returns the currently active session object for [ownerId], if any.
  public func activeSession(ownerId: UInt64) -> AnyObject? {
    lock.lock()
    defer { lock.unlock() }
    if case let .active(_, _, _, session) = entries[ownerId] {
      return session
    }
    return nil
  }

  /// Returns whether [ownerId] currently has a pending or active entry.
  public func hasEntry(ownerId: UInt64) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return entries[ownerId] != nil
  }

  /// Atomically cancels and removes any `.pending` or `.active` entry and returns the active session.
  public func invalidateAndTakeActive(ownerId: UInt64) -> AnyObject? {
    lock.lock()
    defer { lock.unlock() }
    guard let removed = entries.removeValue(forKey: ownerId) else {
      return nil
    }
    switch removed {
    case let .pending(_, _, cancellation):
      cancellation.cancel()
      return nil
    case let .active(_, _, cancellation, session):
      cancellation.cancel()
      return session
    }
  }
}

/// Production guard helpers ensuring cancelled/stale capture pipelines never
/// create an encoder, start capture, or push encoded frames into Rust.
public enum MacosCaptureLifecycleGuard {
  /// Executes the guarded startup sequence (lookup -> encoder -> startCapture),
  /// aborting immediately at every boundary if [cancellation] has been triggered.
  public static func runGuardedStart<Window, Session>(
    cancellation: MacosCaptureCancellationToken,
    fetchWindow: (@escaping (Result<Window, MacosMediaError>) -> Void) -> Void,
    buildSession: @escaping (Window) throws -> Session,
    startCapture: @escaping (Session, @escaping (Result<Void, MacosMediaError>) -> Void) -> Void,
    stopSession: @escaping (Session) -> Void,
    completion: @escaping (Result<Session, MacosMediaError>) -> Void
  ) {
    let cancelledError = MacosMediaError(
      "stale_endpoint",
      "Capture owner was stopped or released before startup completed."
    )
    if cancellation.isCancelled {
      completion(.failure(cancelledError))
      return
    }
    fetchWindow { lookupResult in
      if cancellation.isCancelled {
        completion(.failure(cancelledError))
        return
      }
      switch lookupResult {
      case .failure(let error):
        completion(.failure(error))
      case .success(let window):
        if cancellation.isCancelled {
          completion(.failure(cancelledError))
          return
        }
        let session: Session
        do {
          session = try buildSession(window)
        } catch let err as MacosMediaError {
          completion(.failure(err))
          return
        } catch {
          completion(
            .failure(
              MacosMediaError("encoder_unavailable", "Failed to initialize VideoToolbox encoder.")
            )
          )
          return
        }
        if cancellation.isCancelled {
          stopSession(session)
          completion(.failure(cancelledError))
          return
        }
        startCapture(session) { startResult in
          if cancellation.isCancelled {
            stopSession(session)
            completion(.failure(cancelledError))
            return
          }
          switch startResult {
          case .success:
            completion(.success(session))
          case .failure(let error):
            stopSession(session)
            completion(.failure(error))
          }
        }
      }
    }
  }

  /// Pushes one encoded H.264 frame into [bridge] only while [cancellation] is active.
  /// Returns `nil` when suppressed by cancellation so no late frame reaches Rust.
  public static func pushFrameIfActive(
    cancellation: MacosCaptureCancellationToken,
    ownerId: UInt64,
    metadata: SshNetRealtimeMediaFrameMetadata,
    payload: Data,
    bridge: NativeMediaBridgeProtocol
  ) -> Int32? {
    guard !cancellation.isCancelled else { return nil }
    return bridge.pushH264(ownerId: ownerId, metadata: metadata, payload: payload)
  }
}

/// Converts VideoToolbox AVCC H.264 output into validated Annex-B access units.
public enum MacosH264AnnexBPacker {
  public static let maxPayloadBytes: Int = 4 * 1024 * 1024
  private static let startCode: [UInt8] = [0x00, 0x00, 0x00, 0x01]

  /// Packs a `CMSampleBuffer` emitted by `VTCompressionSession` into Annex-B bytes.
  public static func pack(
    sampleBuffer: CMSampleBuffer
  ) -> (data: Data, isKeyframe: Bool)? {
    guard CMSampleBufferDataIsReady(sampleBuffer),
      let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
      let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer)
    else {
      return nil
    }

    let isKeyframe = isSampleKeyframe(sampleBuffer)
    var nalLengthSize: Int32 = 4
    var parameterSetCount: Int = 0
    let countStatus = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
      formatDescription,
      parameterSetIndex: 0,
      parameterSetPointerOut: nil,
      parameterSetSizeOut: nil,
      parameterSetCountOut: &parameterSetCount,
      nalUnitHeaderLengthOut: &nalLengthSize
    )
    guard countStatus == noErr, nalLengthSize == 1 || nalLengthSize == 2 || nalLengthSize == 4 else {
      return nil
    }

    var parameterSets: [Data] = []
    if isKeyframe {
      parameterSets.reserveCapacity(parameterSetCount)
      for index in 0..<parameterSetCount {
        var ptr: UnsafePointer<UInt8>?
        var size: Int = 0
        let status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
          formatDescription,
          parameterSetIndex: index,
          parameterSetPointerOut: &ptr,
          parameterSetSizeOut: &size,
          parameterSetCountOut: nil,
          nalUnitHeaderLengthOut: nil
        )
        guard status == noErr, let validPtr = ptr, size > 0 else { return nil }
        parameterSets.append(Data(bytes: validPtr, count: size))
      }
    }

    guard let avcc = copyBlockBufferBytes(blockBuffer) else {
      return nil
    }
    guard
      let packed = packAvccPayload(
        avcc: avcc,
        nalLengthSize: Int(nalLengthSize),
        parameterSets: parameterSets,
        isKeyframe: isKeyframe
      )
    else {
      return nil
    }
    return (packed, isKeyframe)
  }

  /// Safely copies all bytes from a contiguous or multi-block `CMBlockBuffer`.
  ///
  /// Enforces the 4 MiB ceiling before allocation and uses `CMBlockBufferCopyDataBytes`
  /// so non-contiguous VideoToolbox buffers never read past a segment boundary.
  public static func copyBlockBufferBytes(_ blockBuffer: CMBlockBuffer) -> Data? {
    let totalLength = CMBlockBufferGetDataLength(blockBuffer)
    guard totalLength > 0, totalLength <= maxPayloadBytes else {
      return nil
    }
    var data = Data(count: totalLength)
    let copyStatus = data.withUnsafeMutableBytes { rawBuffer -> OSStatus in
      guard let destination = rawBuffer.baseAddress else {
        return kCMBlockBufferBadPointerParameterErr
      }
      return CMBlockBufferCopyDataBytes(
        blockBuffer,
        atOffset: 0,
        dataLength: totalLength,
        destination: destination
      )
    }
    guard copyStatus == kCMBlockBufferNoErr else {
      return nil
    }
    return data
  }

  /// Pure AVCC-to-Annex-B converter used by both production encoding and unit tests.
  public static func packAvccPayload(
    avcc: Data,
    nalLengthSize: Int,
    parameterSets: [Data],
    isKeyframe: Bool
  ) -> Data? {
    guard nalLengthSize == 1 || nalLengthSize == 2 || nalLengthSize == 4, !avcc.isEmpty else {
      return nil
    }

    var output = Data()
    output.reserveCapacity(avcc.count + parameterSets.count * 32 + 16)
    var hasSps = false
    var hasPps = false

    // Parse AVCC NALUs first to inspect whether SPS/PPS are already present in-band.
    var nalus: [Data] = []
    var offset = 0
    while offset < avcc.count {
      guard offset + nalLengthSize <= avcc.count else { return nil }
      var naluLength = 0
      for i in 0..<nalLengthSize {
        naluLength = (naluLength << 8) | Int(avcc[offset + i])
      }
      offset += nalLengthSize
      guard naluLength > 0, offset + naluLength <= avcc.count else { return nil }
      let nalu = avcc.subdata(in: offset..<(offset + naluLength))
      let naluType = nalu[0] & 0x1F
      if naluType == 0 { return nil }
      if naluType == 7 { hasSps = true }
      if naluType == 8 { hasPps = true }
      nalus.append(nalu)
      offset += naluLength
    }
    guard !nalus.isEmpty else { return nil }

    if isKeyframe && (!hasSps || !hasPps) {
      for param in parameterSets where !param.isEmpty {
        let paramType = param[0] & 0x1F
        if paramType == 0 { return nil }
        if paramType == 7 && hasSps { continue }
        if paramType == 8 && hasPps { continue }
        output.append(contentsOf: startCode)
        output.append(param)
      }
    }

    for nalu in nalus {
      output.append(contentsOf: startCode)
      output.append(nalu)
    }

    guard isValidAnnexB(output) else { return nil }
    return output
  }

  /// Validates Annex-B framing identically to Rust `is_valid_annex_b` in `network-webrtc`.
  public static func isValidAnnexB(_ data: Data) -> Bool {
    guard !data.isEmpty, data.count <= maxPayloadBytes else { return false }
    let bytes = [UInt8](data)
    let count = bytes.count
    var startOffsets: [(pos: Int, len: Int)] = []
    var index = 0
    while index + 2 < count {
      if bytes[index] == 0x00 && bytes[index + 1] == 0x00 {
        if index + 3 < count && bytes[index + 2] == 0x00 && bytes[index + 3] == 0x01 {
          startOffsets.append((index, 4))
          index += 4
          continue
        }
        if bytes[index + 2] == 0x01 {
          startOffsets.append((index, 3))
          index += 3
          continue
        }
      }
      index += 1
    }
    guard let first = startOffsets.first, first.pos == 0 else { return false }
    for i in 0..<startOffsets.count {
      let naluStart = startOffsets[i].pos + startOffsets[i].len
      let naluEnd = (i + 1 < startOffsets.count) ? startOffsets[i + 1].pos : count
      guard naluStart < naluEnd else { return false }
      if (bytes[naluStart] & 0x1F) == 0 { return false }
    }
    return true
  }

  /// Determines whether a `CMSampleBuffer` represents an H.264 sync/IDR keyframe.
  private static func isSampleKeyframe(_ sampleBuffer: CMSampleBuffer) -> Bool {
    guard
      let attachments = CMSampleBufferGetSampleAttachmentsArray(
        sampleBuffer,
        createIfNecessary: false
      ) as? [[CFString: Any]],
      let first = attachments.first
    else {
      return true
    }
    let notSync = (first[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
    return !notSync
  }
}
