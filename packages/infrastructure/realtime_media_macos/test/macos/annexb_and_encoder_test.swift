// Offline synthetic Swift tests for ABI layout, 2K sizing, 90 kHz timestamps, Annex-B packing,
// catalog token binding, and VideoToolbox H.264 encoding (no GUI, no real windows).
import CoreMedia
import CoreVideo
import Foundation

/// Minimal assertion helper for standalone `swiftc` execution.
private func check(_ condition: Bool, _ message: String) {
  if !condition {
    fputs("FAIL: \(message)\n", stderr)
    exit(1)
  }
}

/// Creates a synthetic NV12 `CVPixelBuffer` with a moving vertical bar pattern.
private func makeSyntheticNv12Buffer(width: Int, height: Int, frameIndex: Int) -> CVPixelBuffer {
  var buffer: CVPixelBuffer?
  let attrs: [CFString: Any] = [
    kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
  ]
  let status = CVPixelBufferCreate(
    kCFAllocatorDefault,
    width,
    height,
    kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    attrs as CFDictionary,
    &buffer
  )
  check(status == kCVReturnSuccess && buffer != nil, "CVPixelBufferCreate failed: \(status)")
  let pixelBuffer = buffer!
  CVPixelBufferLockBaseAddress(pixelBuffer, [])
  defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

  if let yBase = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
    let yStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
    let yPtr = yBase.assumingMemoryBound(to: UInt8.self)
    let barX = (frameIndex * 37) % max(1, width - 32)
    for row in 0..<height {
      let rowPtr = yPtr.advanced(by: row * yStride)
      memset(rowPtr, 48, width)
      memset(rowPtr.advanced(by: barX), 210, min(32, width - barX))
    }
  }
  if let uvBase = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1) {
    let uvStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1)
    let uvHeight = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)
    memset(uvBase, 128, uvStride * uvHeight)
  }
  return pixelBuffer
}

/// Extracts all Annex-B NALU types `(byte0 & 0x1F)` in order from an Annex-B buffer.
private func extractNaluTypes(_ data: Data) -> [UInt8] {
  let bytes = [UInt8](data)
  var types: [UInt8] = []
  var i = 0
  while i + 3 < bytes.count {
    if bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
      if i + 4 < bytes.count {
        types.append(bytes[i + 4] & 0x1F)
      }
      i += 4
    } else {
      i += 1
    }
  }
  return types
}

func runAllTests() {
  // 1. C ABI layout sizes match Rust ssh_net_sdk.h.
  check(
    MemoryLayout<SshNetRealtimeMediaFrameMetadata>.size == 32,
    "SshNetRealtimeMediaFrameMetadata must be 32 bytes"
  )
  check(
    MemoryLayout<SshNetRealtimeMediaStats>.size == 88,
    "SshNetRealtimeMediaStats must be 88 bytes"
  )
  check(LoadedNetworkFfiBridge.parseOwnerToken("42") == 42, "parseOwnerToken valid")
  check(LoadedNetworkFfiBridge.parseOwnerToken("0") == nil, "parseOwnerToken rejects 0")
  check(LoadedNetworkFfiBridge.parseOwnerToken("abc") == nil, "parseOwnerToken rejects non-numeric")
  check(!LoadedNetworkFfiBridge.isFatalPushStatus(0), "status 0 is non-fatal")
  check(!LoadedNetworkFfiBridge.isFatalPushStatus(1), "status 1 (dropped) is non-fatal")
  check(LoadedNetworkFfiBridge.isFatalPushStatus(-5), "status -5 (stale gen) is fatal")

  // 2. 2K aspect-ratio-preserving sizing without upscaling.
  let small = MacosCaptureTargetSize.compute(sourceWidth: 1281, sourceHeight: 721)
  check(small?.width == 1280 && small?.height == 720, "Small window must not upscale and must be even")

  let exact2k = MacosCaptureTargetSize.compute(sourceWidth: 2560, sourceHeight: 1440)
  check(exact2k?.width == 2560 && exact2k?.height == 1440, "Exact 2K preserved")

  let ultra4k = MacosCaptureTargetSize.compute(sourceWidth: 3840, sourceHeight: 2160)
  check(ultra4k?.width == 2560 && ultra4k?.height == 1440, "4K 16:9 scales to 2560x1440")

  let tall = MacosCaptureTargetSize.compute(sourceWidth: 2000, sourceHeight: 3000)
  check(tall?.width == 960 && tall?.height == 1440, "Tall window preserves 2:3 aspect ratio within 1440h")

  check(MacosCaptureTargetSize.compute(sourceWidth: 0, sourceHeight: 100) == nil, "Zero width rejected")

  // 3. Monotonic 90 kHz timestamp clock.
  let clock = MacosRtpTimestampClock()
  let t1 = clock.next(ptsSeconds: 10.0)
  let t2 = clock.next(ptsSeconds: 10.0)  // identical PTS still advances monotonically
  let t3 = clock.next(ptsSeconds: 10.0 + (1.0 / 60.0))
  check(t1 != nil && t2 != nil && t3 != nil, "Valid timestamps produced")
  check(t1!.sequence == 1 && t2!.sequence == 2 && t3!.sequence == 3, "Strictly monotonic sequence")
  check(t1!.timestamp < t2!.timestamp && t2!.timestamp < t3!.timestamp, "Strictly monotonic 90 kHz ts")
  check(t3!.timestamp >= 1500, "1/60s equals ~1500 ticks at 90 kHz")

  // 4. Pure AVCC -> Annex-B packing & SPS/PPS injection on IDR.
  let sps = Data([0x67, 0x42, 0xC0, 0x1F])
  let pps = Data([0x68, 0xCE, 0x3C, 0x80])
  let idrPayload = Data([0x65, 0x88, 0x84, 0x21])
  var avcc = Data([0x00, 0x00, 0x00, 0x04])
  avcc.append(idrPayload)
  let packed = MacosH264AnnexBPacker.packAvccPayload(
    avcc: avcc,
    nalLengthSize: 4,
    parameterSets: [sps, pps],
    isKeyframe: true
  )
  check(packed != nil, "AVCC keyframe packing succeeded")
  check(MacosH264AnnexBPacker.isValidAnnexB(packed!), "Packed output passes Annex-B validator")
  check(extractNaluTypes(packed!) == [7, 8, 5], "Keyframe prepends SPS(7) + PPS(8) before IDR(5)")
  check(!MacosH264AnnexBPacker.isValidAnnexB(Data([0x00, 0x00, 0x00, 0x01, 0x00])), "NALU type 0 rejected")
  check(!MacosH264AnnexBPacker.isValidAnnexB(Data([0x01, 0x02, 0x03])), "Missing start code rejected")

  // 5. Window catalog generation binding.
  let catalog = MacosWindowCatalog()
  let gen1 = catalog.replace(rawWindows: [(windowID: 55, ownerPid: 9001, label: "Editor", width: 1200, height: 800)])
  check(gen1.count == 1 && gen1[0].token == "win:1:55", "Gen 1 token bound")
  check(catalog.lookup("win:1:55")?.ownerPid == 9001, "Gen 1 lookup succeeds")
  _ = catalog.replace(rawWindows: [(windowID: 55, ownerPid: 9002, label: "Editor", width: 1200, height: 800)])
  check(catalog.lookup("win:1:55") == nil, "Stale gen 1 token invalidated after refresh")
  check(catalog.lookup("win:2:55")?.ownerPid == 9002, "Gen 2 token bound to new PID")

  // 6. Real VideoToolbox H.264 Baseline encoding with synthetic NV12 CVPixelBuffers (no GUI).
  var frames: [MacosEncodedH264Frame] = []
  var encoderErrors: [MacosMediaError] = []
  let frameLock = NSLock()
  do {
    let encoder = try MacosVideoToolboxEncoder(
      width: 640,
      height: 360,
      framerate: 60,
      bitrateKbps: 2000,
      codecMode: .automatic,
      onFrame: { frame in
        frameLock.lock()
        frames.append(frame)
        frameLock.unlock()
      },
      onError: { err in
        frameLock.lock()
        encoderErrors.append(err)
        frameLock.unlock()
      }
    )

    for idx in 0..<5 {
      if idx == 3 {
        encoder.forceNextKeyframe()
      }
      let pb = makeSyntheticNv12Buffer(width: 640, height: 360, frameIndex: idx)
      let pts = CMTime(value: CMTimeValue(idx * 1500), timescale: 90_000)
      try encoder.encode(pixelBuffer: pb, presentationTime: pts)
    }
    encoder.flush()
    encoder.invalidate()
  } catch {
    check(false, "VideoToolbox synthetic encode threw: \(error)")
  }

  check(encoderErrors.isEmpty, "VideoToolbox emitted zero errors")
  check(frames.count == 5, "VideoToolbox emitted all 5 synthetic frames (got \(frames.count))")
  check(frames[0].isKeyframe, "First encoded frame must be a keyframe")
  let firstNalus = extractNaluTypes(frames[0].data)
  check(firstNalus.contains(7) && firstNalus.contains(8) && firstNalus.contains(5),
        "First keyframe contains SPS(7), PPS(8), and IDR(5): \(firstNalus)")
  check(frames[3].isKeyframe, "Forced keyframe at index 3 must be an IDR keyframe")
  for frame in frames {
    check(MacosH264AnnexBPacker.isValidAnnexB(frame.data), "Every encoded frame passes Annex-B validation")
  }

  // 7. Regression Bug #1: dynamic -> static 10s (50 keepalives @ 200ms) -> resume dynamic.
  let ptsTracker = MacosKeepalivePtsTracker()
  let pacedClock = MacosRtpTimestampClock()
  check(ptsTracker.nextKeepalivePts(hostUptimeSeconds: 100.0) == nil, "No keepalive before first real frame")
  var prevSeq: UInt64 = 0
  var prevTs: UInt64 = 0
  // Phase A: 10 dynamic frames @ 60 FPS on host uptime timebase (e.g., 12345.0s).
  var hostTime = 12345.0
  var sckPts = 12345.0
  for _ in 0..<10 {
    let normPts = ptsTracker.recordRealFrame(ptsSeconds: sckPts, hostUptimeSeconds: hostTime)
    let timing = pacedClock.next(ptsSeconds: normPts)
    check(timing != nil, "Dynamic phase timing valid")
    check(timing!.sequence == prevSeq + 1 && timing!.timestamp > prevTs, "Dynamic phase monotonic")
    prevSeq = timing!.sequence
    prevTs = timing!.timestamp
    hostTime += 1.0 / 60.0
    sckPts += 1.0 / 60.0
  }
  let staticStartTs = prevTs
  // Phase B: 10 seconds static (50 keepalive frames @ 200ms).
  for _ in 0..<50 {
    hostTime += 0.2
    let keepalivePts = ptsTracker.nextKeepalivePts(hostUptimeSeconds: hostTime)
    check(keepalivePts != nil, "Keepalive PTS produced")
    let timing = pacedClock.next(ptsSeconds: keepalivePts!)
    check(timing != nil, "Keepalive 90 kHz timestamp must not overflow UInt32")
    check(timing!.sequence == prevSeq + 1 && timing!.timestamp > prevTs, "Keepalive monotonic")
    prevSeq = timing!.sequence
    prevTs = timing!.timestamp
  }
  let staticElapsedTicks = prevTs - staticStartTs
  check(
    staticElapsedTicks >= 880_000 && staticElapsedTicks <= 920_000,
    "10s static span should be ~900,000 ticks at 90 kHz (got \(staticElapsedTicks))"
  )
  // Phase C: Resume dynamic 60 FPS (even with slight jitter slightly behind last keepalive).
  sckPts = hostTime - 0.005
  for _ in 0..<10 {
    let normPts = ptsTracker.recordRealFrame(ptsSeconds: sckPts, hostUptimeSeconds: hostTime)
    let timing = pacedClock.next(ptsSeconds: normPts)
    check(timing != nil, "Resumed dynamic timing valid")
    check(timing!.sequence == prevSeq + 1 && timing!.timestamp > prevTs, "Resumed dynamic never moves backward")
    prevSeq = timing!.sequence
    prevTs = timing!.timestamp
    hostTime += 1.0 / 60.0
    sckPts += 1.0 / 60.0
  }

  // 8. Regression Bug #2 (real production guard path): pending async start cancelled
  // during delayed window lookup -> encoderBuilt=0, captureStarted=0, bridgePush=0,
  // and stale cleanup never stops a newly restarted generation's owner.
  final class DummySession {
    var stopCount = 0
  }
  final class CountingBridge: NativeMediaBridgeProtocol {
    var pushCount = 0
    var stopCount = 0
    func ensureAvailable() throws {}
    func validateOwner(_ ownerId: UInt64) -> Int32 { 0 }
    func startOwner(_ ownerId: UInt64) -> Int32 { 0 }
    func stopOwner(_ ownerId: UInt64) -> Int32 {
      stopCount += 1
      return 0
    }
    func requestKeyframe(_ ownerId: UInt64) -> Int32 { 0 }
    func applyAdaptation(
      ownerId: UInt64,
      bitrateKbps: UInt32,
      framerate: UInt32,
      width: UInt32,
      height: UInt32,
      reason: UInt32
    ) -> Int32 { 0 }
    func pushH264(
      ownerId: UInt64,
      metadata: SshNetRealtimeMediaFrameMetadata,
      payload: Data
    ) -> Int32 {
      pushCount += 1
      return 0
    }
    func readStats(ownerId: UInt64) throws -> SshNetRealtimeMediaStats {
      SshNetRealtimeMediaStats()
    }
  }

  let registry = MacosCaptureOwnerRegistry()
  let bridge = CountingBridge()
  let pending1 = registry.beginStart(ownerId: 77, generation: 1)
  check(pending1 != nil, "beginStart reserves pending slot")
  check(registry.beginStart(ownerId: 77, generation: 1) == nil, "Duplicate pending start rejected")
  check(registry.hasEntry(ownerId: 77), "Pending entry tracked")

  var delayedLookupCallback: ((Result<String, MacosMediaError>) -> Void)?
  var encoderBuiltCount = 0
  var captureStartedCount = 0
  var guardedOutcome: Result<DummySession, MacosMediaError>?

  MacosCaptureLifecycleGuard.runGuardedStart(
    cancellation: pending1!.cancellation,
    fetchWindow: { finishLookup in
      delayedLookupCallback = finishLookup
    },
    buildSession: { _ in
      encoderBuiltCount += 1
      return DummySession()
    },
    startCapture: { _, finishStart in
      captureStartedCount += 1
      finishStart(.success(()))
    },
    stopSession: { session in
      session.stopCount += 1
    },
    completion: { outcome in
      guardedOutcome = outcome
    }
  )

  // Release/detach arrives while async window lookup is still pending.
  check(registry.invalidateAndTakeActive(ownerId: 77) == nil, "Stopping pending returns no active session")
  check(pending1!.cancellation.isCancelled, "invalidateAndTakeActive immediately cancels token")
  check(!registry.hasEntry(ownerId: 77), "Pending entry cleared on stop")
  // Duplicate stop is idempotent.
  check(registry.invalidateAndTakeActive(ownerId: 77) == nil, "Duplicate stop is idempotent")

  // Now the delayed SCShareableContent lookup finishes AFTER release!
  delayedLookupCallback?(.success("SyntheticWindow"))
  check(encoderBuiltCount == 0, "Cancelled startup must never build encoder (got \(encoderBuiltCount))")
  check(captureStartedCount == 0, "Cancelled startup must never start SCStream capture (got \(captureStartedCount))")
  if case .failure(let err)? = guardedOutcome {
    check(err.code == "stale_endpoint", "Cancelled startup reports stale_endpoint")
  } else {
    check(false, "Cancelled startup must fail, not succeed")
  }

  // Late frame push after cancellation must be suppressed before touching Rust bridge.
  let lateMeta = SshNetRealtimeMediaFrameMetadata(
    sequence: 1,
    timestamp: 1500,
    width: 640,
    height: 360,
    keyframe: 1
  )
  let latePushResult = MacosCaptureLifecycleGuard.pushFrameIfActive(
    cancellation: pending1!.cancellation,
    ownerId: 77,
    metadata: lateMeta,
    payload: Data([0x00, 0x00, 0x00, 0x01, 0x65]),
    bridge: bridge
  )
  check(latePushResult == nil && bridge.pushCount == 0, "Cancelled token suppresses frame push (pushCount=\(bridge.pushCount))")

  // New generation starts cleanly; stale token1 cannot disturb it or trigger bridge.stopOwner.
  let pending2 = registry.beginStart(ownerId: 77, generation: 2)
  check(pending2 != nil && pending2!.token != pending1!.token, "New generation start succeeds after invalidation")
  check(!registry.commitStart(ownerId: 77, token: pending1!.token, session: DummySession()), "Stale commit rejected")
  check(!registry.failStart(ownerId: 77, token: pending1!.token), "Stale failStart cannot clear new pending start")
  check(bridge.stopCount == 0, "Stale cleanup must not stop newly restarted owner")
  let activeSession = DummySession()
  check(registry.commitStart(ownerId: 77, token: pending2!.token, session: activeSession), "Current token commits")
  check(registry.activeSession(ownerId: 77) === activeSession, "Active session retrievable")
  // Active (uncancelled) token pushes frames normally.
  let activePushResult = MacosCaptureLifecycleGuard.pushFrameIfActive(
    cancellation: pending2!.cancellation,
    ownerId: 77,
    metadata: lateMeta,
    payload: Data([0x00, 0x00, 0x00, 0x01, 0x65]),
    bridge: bridge
  )
  check(activePushResult == 0 && bridge.pushCount == 1, "Active token pushes frame to bridge")
  check(registry.invalidateAndTakeActive(ownerId: 77) === activeSession, "Release returns active session once")
  check(pending2!.cancellation.isCancelled, "Release cancels active session token")
  check(registry.invalidateAndTakeActive(ownerId: 77) == nil, "Second release is idempotent")

  // 9. Regression Bug #3: multi-block non-contiguous CMBlockBuffer spanning NALU boundaries & 4 MiB cap.
  var multiBlock: CMBlockBuffer?
  let emptyStatus = CMBlockBufferCreateEmpty(
    allocator: kCFAllocatorDefault,
    capacity: 3,
    flags: 0,
    blockBufferOut: &multiBlock
  )
  check(emptyStatus == kCMBlockBufferNoErr && multiBlock != nil, "CMBlockBufferCreateEmpty succeeded")
  // Split a 4-byte AVCC length (00 00 00 06) + 6-byte IDR NALU (65 88 84 21 11 22) across 3 disjoint blocks!
  let chunk1: [UInt8] = [0x00, 0x00]
  let chunk2: [UInt8] = [0x00, 0x06, 0x65, 0x88]
  let chunk3: [UInt8] = [0x84, 0x21, 0x11, 0x22]
  for chunk in [chunk1, chunk2, chunk3] {
    var singleBlock: CMBlockBuffer?
    let allocStatus = CMBlockBufferCreateWithMemoryBlock(
      allocator: kCFAllocatorDefault,
      memoryBlock: nil,
      blockLength: chunk.count,
      blockAllocator: kCFAllocatorDefault,
      customBlockSource: nil,
      offsetToData: 0,
      dataLength: chunk.count,
      flags: kCMBlockBufferAssureMemoryNowFlag,
      blockBufferOut: &singleBlock
    )
    check(allocStatus == kCMBlockBufferNoErr && singleBlock != nil, "Allocated chunk block")
    let replaceStatus = chunk.withUnsafeBytes { raw in
      CMBlockBufferReplaceDataBytes(
        with: raw.baseAddress!,
        blockBuffer: singleBlock!,
        offsetIntoDestination: 0,
        dataLength: chunk.count
      )
    }
    check(replaceStatus == kCMBlockBufferNoErr, "Populated chunk block")
    let appendStatus = CMBlockBufferAppendBufferReference(
      multiBlock!,
      targetBBuf: singleBlock!,
      offsetToData: 0,
      dataLength: chunk.count,
      flags: 0
    )
    check(appendStatus == kCMBlockBufferNoErr, "Appended chunk to multi-block CMBlockBuffer")
  }
  check(!CMBlockBufferIsRangeContiguous(multiBlock!, atOffset: 0, length: 10), "Multi-block buffer is genuinely non-contiguous")
  let copied = MacosH264AnnexBPacker.copyBlockBufferBytes(multiBlock!)
  check(copied == Data([0x00, 0x00, 0x00, 0x06, 0x65, 0x88, 0x84, 0x21, 0x11, 0x22]),
        "copyBlockBufferBytes reassembled non-contiguous multi-block buffer accurately")

  // Pack the non-contiguous CMBlockBuffer via real CMSampleBuffer + real H.264 CMFormatDescription
  // extracted from VideoToolbox's encoded keyframe in test #6.
  var realSps: [UInt8] = []
  var realPps: [UInt8] = []
  do {
    let bytes = [UInt8](frames[0].data)
    var starts: [Int] = []
    var i = 0
    while i + 3 < bytes.count {
      if bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
        starts.append(i)
        i += 4
      } else {
        i += 1
      }
    }
    for idx in 0..<starts.count {
      let s = starts[idx] + 4
      let e = (idx + 1 < starts.count) ? starts[idx + 1] : bytes.count
      if s < e {
        let t = bytes[s] & 0x1F
        if t == 7 && realSps.isEmpty { realSps = Array(bytes[s..<e]) }
        if t == 8 && realPps.isEmpty { realPps = Array(bytes[s..<e]) }
      }
    }
  }
  check(!realSps.isEmpty && !realPps.isEmpty, "Extracted real SPS/PPS from VideoToolbox output")
  var formatDesc: CMFormatDescription?
  let fmtStatus: OSStatus = realSps.withUnsafeBufferPointer { spsBuf in
    realPps.withUnsafeBufferPointer { ppsBuf in
      let pointers: [UnsafePointer<UInt8>] = [spsBuf.baseAddress!, ppsBuf.baseAddress!]
      let sizes: [Int] = [realSps.count, realPps.count]
      return CMVideoFormatDescriptionCreateFromH264ParameterSets(
        allocator: kCFAllocatorDefault,
        parameterSetCount: 2,
        parameterSetPointers: pointers,
        parameterSetSizes: sizes,
        nalUnitHeaderLength: 4,
        formatDescriptionOut: &formatDesc
      )
    }
  }
  check(fmtStatus == noErr && formatDesc != nil, "Created H.264 CMFormatDescription")
  var sampleBuffer: CMSampleBuffer?
  var timing = CMSampleTimingInfo(
    duration: CMTime(value: 1500, timescale: 90_000),
    presentationTimeStamp: CMTime(value: 0, timescale: 90_000),
    decodeTimeStamp: .invalid
  )
  var sampleSize = 10
  let sbStatus = CMSampleBufferCreateReady(
    allocator: kCFAllocatorDefault,
    dataBuffer: multiBlock,
    formatDescription: formatDesc,
    sampleCount: 1,
    sampleTimingEntryCount: 1,
    sampleTimingArray: &timing,
    sampleSizeEntryCount: 1,
    sampleSizeArray: &sampleSize,
    sampleBufferOut: &sampleBuffer
  )
  check(sbStatus == noErr && sampleBuffer != nil, "Created CMSampleBuffer with non-contiguous dataBuffer")
  let packedMulti = MacosH264AnnexBPacker.pack(sampleBuffer: sampleBuffer!)
  check(packedMulti != nil && packedMulti!.isKeyframe, "pack(sampleBuffer:) handled non-contiguous multi-block buffer")
  check(extractNaluTypes(packedMulti!.data) == [7, 8, 5], "Non-contiguous keyframe packed SPS(7), PPS(8), IDR(5)")
  check(MacosH264AnnexBPacker.isValidAnnexB(packedMulti!.data), "Non-contiguous packed output is valid Annex-B")

  // Reject > 4 MiB CMBlockBuffer before copying.
  var oversized: CMBlockBuffer?
  let oversizeLen = MacosH264AnnexBPacker.maxPayloadBytes + 1
  let overStatus = CMBlockBufferCreateWithMemoryBlock(
    allocator: kCFAllocatorDefault,
    memoryBlock: nil,
    blockLength: oversizeLen,
    blockAllocator: kCFAllocatorDefault,
    customBlockSource: nil,
    offsetToData: 0,
    dataLength: oversizeLen,
    flags: 0,
    blockBufferOut: &oversized
  )
  check(overStatus == kCMBlockBufferNoErr && oversized != nil, "Created oversized CMBlockBuffer")
  check(MacosH264AnnexBPacker.copyBlockBufferBytes(oversized!) == nil, "Oversized (>4 MiB) CMBlockBuffer rejected")

  print("PASS: All macOS realtime_media_macos synthetic Swift tests passed (frames=\(frames.count)).")
}

@main
struct AnnexBAndEncoderTestMain {
  static func main() {
    runAllTests()
  }
}
