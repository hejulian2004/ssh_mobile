// Hardware-first VideoToolbox H.264 Baseline low-latency encoder for macOS window capture.
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// Codec execution preference matching `RealtimeMediaCodecMode`.
public enum MacosCodecMode: String {
  case automatic
  case hardware
  case cpu
}

/// Encoded Annex-B H.264 access unit emitted by [MacosVideoToolboxEncoder].
public struct MacosEncodedH264Frame {
  public let data: Data
  public let width: Int
  public let height: Int
  public let isKeyframe: Bool
  public let ptsSeconds: Double
}

/// Wraps `VTCompressionSession` to produce low-latency H.264 Baseline Annex-B access units.
public final class MacosVideoToolboxEncoder {
  public let width: Int
  public let height: Int
  public let codecMode: MacosCodecMode
  public private(set) var hardwareAccelerated: Bool = false

  private let stateLock = NSLock()
  private var session: VTCompressionSession?
  private var invalidated: Bool = false
  private var forceKeyframeNext: Bool = true
  private var currentBitrateKbps: Int
  private var currentFramerate: Int
  private let onFrame: (MacosEncodedH264Frame) -> Void
  private let onError: (MacosMediaError) -> Void

  /// Creates and prepares a VideoToolbox H.264 Baseline encoder for `[width] x [height]`.
  public init(
    width: Int,
    height: Int,
    framerate: Int = 60,
    bitrateKbps: Int = 6000,
    codecMode: MacosCodecMode = .automatic,
    onFrame: @escaping (MacosEncodedH264Frame) -> Void,
    onError: @escaping (MacosMediaError) -> Void
  ) throws {
    guard width >= 2, height >= 2, width <= MacosCaptureTargetSize.maxAllowedWidth,
      height <= MacosCaptureTargetSize.maxAllowedHeight,
      width % 2 == 0, height % 2 == 0
    else {
      throw MacosMediaError("invalid_argument", "Encoder dimensions must be even and bounded.")
    }
    self.width = width
    self.height = height
    self.codecMode = codecMode
    self.currentBitrateKbps = max(300, min(bitrateKbps, 20_000))
    self.currentFramerate = max(1, min(framerate, 60))
    self.onFrame = onFrame
    self.onError = onError

    try createSession()
  }

  deinit {
    invalidate()
  }

  /// Requests that the next encoded frame be an IDR keyframe with SPS/PPS.
  public func forceNextKeyframe() {
    stateLock.lock()
    forceKeyframeNext = true
    stateLock.unlock()
  }

  /// Updates bitrate and expected framerate without recreating the session.
  public func applyAdaptation(bitrateKbps: Int, framerate: Int) throws {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard !invalidated, let activeSession = session else {
      throw MacosMediaError("encoder_failed", "VideoToolbox encoder session is not active.")
    }
    let clampedBitrate = max(300, min(bitrateKbps, 20_000))
    let clampedFps = max(1, min(framerate, 60))
    try configureRateProperties(
      session: activeSession,
      bitrateKbps: clampedBitrate,
      framerate: clampedFps
    )
    currentBitrateKbps = clampedBitrate
    currentFramerate = clampedFps
  }

  /// Encodes one `CVPixelBuffer` at [presentationTime].
  public func encode(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) throws {
    stateLock.lock()
    guard !invalidated, let activeSession = session else {
      stateLock.unlock()
      throw MacosMediaError("encoder_failed", "VideoToolbox encoder session is already closed.")
    }
    let shouldForceKeyframe = forceKeyframeNext
    forceKeyframeNext = false
    let fps = currentFramerate
    stateLock.unlock()

    var frameProperties: CFDictionary?
    if shouldForceKeyframe {
      let dict: [CFString: Any] = [kVTEncodeFrameOptionKey_ForceKeyFrame: true]
      frameProperties = dict as CFDictionary
    }
    let duration = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
    var infoFlags = VTEncodeInfoFlags()
    let status = VTCompressionSessionEncodeFrame(
      activeSession,
      imageBuffer: pixelBuffer,
      presentationTimeStamp: presentationTime,
      duration: duration,
      frameProperties: frameProperties,
      sourceFrameRefcon: nil,
      infoFlagsOut: &infoFlags
    )
    if status != noErr {
      throw MacosMediaError(
        "encoder_failed",
        "VideoToolbox failed to submit frame (OSStatus=\(status))."
      )
    }
  }

  /// Flushes pending frames synchronously (primarily used in deterministic unit tests).
  public func flush() {
    stateLock.lock()
    let activeSession = invalidated ? nil : session
    stateLock.unlock()
    if let activeSession = activeSession {
      VTCompressionSessionCompleteFrames(activeSession, untilPresentationTimeStamp: .invalid)
    }
  }

  /// Permanently invalidates the underlying `VTCompressionSession`.
  public func invalidate() {
    stateLock.lock()
    if invalidated {
      stateLock.unlock()
      return
    }
    invalidated = true
    let activeSession = session
    session = nil
    stateLock.unlock()

    if let activeSession = activeSession {
      VTCompressionSessionInvalidate(activeSession)
    }
  }

  /// Instantiates and configures the `VTCompressionSession`.
  private func createSession() throws {
    let encoderSpec = Self.encoderSpecification(for: codecMode)
    let refcon = Unmanaged.passUnretained(self).toOpaque()
    var created: VTCompressionSession?
    let status = VTCompressionSessionCreate(
      allocator: kCFAllocatorDefault,
      width: Int32(width),
      height: Int32(height),
      codecType: kCMVideoCodecType_H264,
      encoderSpecification: encoderSpec,
      imageBufferAttributes: nil,
      compressedDataAllocator: nil,
      outputCallback: Self.compressionOutputCallback,
      refcon: refcon,
      compressionSessionOut: &created
    )
    guard status == noErr, let activeSession = created else {
      throw MacosMediaError(
        "encoder_unavailable",
        "Failed to create VideoToolbox H.264 encoder (OSStatus=\(status))."
      )
    }

    do {
      try configureStaticProperties(session: activeSession)
      try configureRateProperties(
        session: activeSession,
        bitrateKbps: currentBitrateKbps,
        framerate: currentFramerate
      )
      let prepareStatus = VTCompressionSessionPrepareToEncodeFrames(activeSession)
      if prepareStatus != noErr {
        throw MacosMediaError(
          "encoder_unavailable",
          "VideoToolbox failed to prepare frames (OSStatus=\(prepareStatus))."
        )
      }
    } catch {
      VTCompressionSessionInvalidate(activeSession)
      throw error
    }

    let valueOut = UnsafeMutablePointer<CFTypeRef?>.allocate(capacity: 1)
    valueOut.initialize(to: nil)
    defer {
      valueOut.deinitialize(count: 1)
      valueOut.deallocate()
    }
    let hwStatus = VTSessionCopyProperty(
      activeSession,
      key: kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder,
      allocator: kCFAllocatorDefault,
      valueOut: valueOut
    )
    if hwStatus == noErr,
      let raw = valueOut.pointee,
      CFGetTypeID(raw) == CFBooleanGetTypeID()
    {
      hardwareAccelerated = CFBooleanGetValue((raw as! CFBoolean))
    }
    if codecMode == .hardware && !hardwareAccelerated {
      VTCompressionSessionInvalidate(activeSession)
      throw MacosMediaError(
        "encoder_unavailable",
        "Hardware H.264 encoder was requested but is unavailable."
      )
    }
    session = activeSession
  }

  /// Applies low-latency H.264 Baseline properties matching the SDP contract.
  private func configureStaticProperties(session: VTCompressionSession) throws {
    let properties: [(CFString, CFTypeRef)] = [
      (kVTCompressionPropertyKey_RealTime, kCFBooleanTrue),
      (kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_Baseline_AutoLevel),
      (kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse),
      (kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, NSNumber(value: 2.0)),
    ]
    for (key, value) in properties {
      let status = VTSessionSetProperty(session, key: key, value: value)
      if status != noErr {
        throw MacosMediaError(
          "encoder_unavailable",
          "Failed to set VideoToolbox property \(key) (OSStatus=\(status))."
        )
      }
    }
  }

  /// Updates bitrate, data-rate limits, expected framerate, and GOP length.
  private func configureRateProperties(
    session: VTCompressionSession,
    bitrateKbps: Int,
    framerate: Int
  ) throws {
    let bitsPerSecond = bitrateKbps * 1000
    let bytesPerSecond = max(32_000, Int(Double(bitsPerSecond) / 8.0 * 1.5))
    let dataRateLimits: [NSNumber] = [NSNumber(value: bytesPerSecond), NSNumber(value: 1.0)]
    let properties: [(CFString, CFTypeRef)] = [
      (kVTCompressionPropertyKey_AverageBitRate, NSNumber(value: bitsPerSecond)),
      (kVTCompressionPropertyKey_DataRateLimits, dataRateLimits as CFArray),
      (kVTCompressionPropertyKey_ExpectedFrameRate, NSNumber(value: framerate)),
      (kVTCompressionPropertyKey_MaxKeyFrameInterval, NSNumber(value: max(15, framerate * 2))),
    ]
    for (key, value) in properties {
      let status = VTSessionSetProperty(session, key: key, value: value)
      if status != noErr {
        throw MacosMediaError(
          "encoder_failed",
          "Failed to update VideoToolbox rate property \(key) (OSStatus=\(status))."
        )
      }
    }
  }

  /// Builds the encoder specification dictionary for hardware/automatic/CPU modes.
  private static func encoderSpecification(for mode: MacosCodecMode) -> CFDictionary? {
    switch mode {
    case .automatic:
      let dict: [CFString: Any] = [
        kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true
      ]
      return dict as CFDictionary
    case .hardware:
      let dict: [CFString: Any] = [
        kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true,
        kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true,
      ]
      return dict as CFDictionary
    case .cpu:
      let dict: [CFString: Any] = [
        kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: false
      ]
      return dict as CFDictionary
    }
  }

  /// C output callback invoked by VideoToolbox for each encoded sample buffer.
  private static let compressionOutputCallback: VTCompressionOutputCallback = {
    outputCallbackRefCon, _, status, infoFlags, sampleBuffer in
    guard let refcon = outputCallbackRefCon else { return }
    let encoder = Unmanaged<MacosVideoToolboxEncoder>.fromOpaque(refcon).takeUnretainedValue()
    encoder.handleEncodedSample(status: status, infoFlags: infoFlags, sampleBuffer: sampleBuffer)
  }

  /// Converts an encoded sample buffer to Annex-B and dispatches to [onFrame].
  private func handleEncodedSample(
    status: OSStatus,
    infoFlags: VTEncodeInfoFlags,
    sampleBuffer: CMSampleBuffer?
  ) {
    stateLock.lock()
    let isInvalid = invalidated
    stateLock.unlock()
    if isInvalid { return }

    if status != noErr {
      onError(
        MacosMediaError(
          "encoder_failed",
          "VideoToolbox output callback failed (OSStatus=\(status))."
        )
      )
      return
    }
    if infoFlags.contains(.frameDropped) {
      return
    }
    guard let buffer = sampleBuffer,
      let packed = MacosH264AnnexBPacker.pack(sampleBuffer: buffer)
    else {
      onError(
        MacosMediaError(
          "encoder_failed",
          "VideoToolbox emitted an invalid H.264 sample buffer."
        )
      )
      return
    }
    let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
    let ptsSeconds = pts.isValid && pts.isNumeric ? CMTimeGetSeconds(pts) : 0.0
    onFrame(
      MacosEncodedH264Frame(
        data: packed.data,
        width: width,
        height: height,
        isKeyframe: packed.isKeyframe,
        ptsSeconds: ptsSeconds
      )
    )
  }
}
