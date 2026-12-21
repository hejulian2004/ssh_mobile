import Cocoa
import XCTest
import UniformTypeIdentifiers
@testable import ssh_mobile

final class RunnerTests: XCTestCase {
  /// Prefer an external screen, keep a selected external and tolerate an empty desktop.
  func testInputDisplayPriority() {
    /// Use a synthetic display so the test never changes the real desktop.
    func screen(_ id: String, internalPanel: Bool = false) -> MacInputDisplay {
      MacInputDisplay(id: id, rect: CGRect(x: -100, y: 0, width: 100, height: 100),
        label: "Screen", widthMm: 0, heightMm: 0, builtIn: internalPanel)
    }
    let laptop = screen("internal", internalPanel: true)
    let a = screen("a"), b = screen("b")
    let all = [laptop, a, b]
    XCTAssertEqual(MacInputDisplay.ordered(all, preferred: laptop.id), [a, laptop, b])
    XCTAssertEqual(MacInputDisplay.ordered(all, preferred: b.id), [b, laptop, a])
    XCTAssertEqual(MacInputDisplay.ordered([laptop], preferred: a.id), [laptop])
    XCTAssertEqual(MacInputDisplay.ordered([], preferred: a.id), [])
    XCTAssertEqual(MacInputDisplay.ordered([b, a], preferred: nil), [b, a])
    let live = MacInputDisplay.channelDisplays(preferred: nil)
    XCTAssertTrue(live.allSatisfy { $0["width"] is Int && $0["height"] is Int })
  }

  /// Parking coordinates stay opposite the crossing edge on negative-origin displays.
  func testInputDisplayEdges() {
    let rect = CGRect(x: -100, y: 0, width: 100, height: 100)
    for edge: Int32 in 0...3 {
      let corner = MacInputDisplay.parkPoint(for: rect, edge: edge)
      XCTAssertFalse(MacInputDisplay.isAtEdge(corner, rect: rect, edge: edge))
      XCTAssertTrue(MacInputDisplay.isAtEdge(corner, rect: rect, edge: edge ^ 1))
    }
    XCTAssertFalse(MacInputDisplay.isAtEdge(.zero, rect: rect, edge: -1))
  }

  /// Dormant adapters still renew the two-second watchdog. A burst must
  /// immediately restore the configured input rate until motion settles.
  func testInputCadencePreservesBursts() {
    for hz in [125, 500, 1000] {
      var cadence = MacInputCadence(hz: hz)
      XCTAssertEqual(cadence.rate(phase: 1, active: false, now: 1), 20)
      XCTAssertEqual(cadence.rate(phase: 7, active: false, now: 2), 125)
      XCTAssertEqual(cadence.rate(phase: 4, active: false, now: 3), hz)
      XCTAssertEqual(cadence.rate(phase: 6, active: true, now: 4), hz)
      XCTAssertEqual(cadence.rate(phase: 6, active: false, now: 4.05), hz)
      XCTAssertEqual(cadence.rate(phase: 6, active: false, now: 5), 125)
      XCTAssertEqual(cadence.rate(phase: 5, active: true, now: 6), hz)
      XCTAssertEqual(cadence.rate(phase: -2, active: false, now: 6.01), 20)
    }
  }

  /// A hidden receiver must wake for the first packet, even after a pause.
  func testReceiverKeepsIdleSchedulingWithoutFastPolling() {
    var cadence = MacInputCadence(hz: 1000)
    XCTAssertEqual(cadence.rate(phase: 6, active: false, now: 1), 125)
    XCTAssertTrue(cadence.preventNap)
    XCTAssertFalse(cadence.interactive)
    XCTAssertEqual(cadence.rate(phase: 6, active: true, now: 2), 1000)
    XCTAssertTrue(cadence.preventNap)
    XCTAssertTrue(cadence.interactive)
    XCTAssertEqual(cadence.rate(phase: 6, active: false, now: 3), 125)
    XCTAssertTrue(cadence.preventNap)
    for phase: Int32 in [5, 7, 3, 1, -2] {
      _ = cadence.rate(phase: phase, active: false, now: 4)
      XCTAssertFalse(cadence.preventNap)
    }
  }

  /// Count only short pauses within motion bursts. Idle time must not look like lag.
  func testInputMotionTiming() {
    var timing = MacMotionTiming()
    for t in [1000, 1008, 1034, 1134, 1400, 1408] {
      timing.move(at: UInt64(t) * 1_000_000)
    }
    timing.pump(at: 1_000_000_000)
    timing.pump(at: 1_009_000_000)
    XCTAssertEqual(timing.take(), [6, 100, 2, 9])
    XCTAssertEqual(timing.take(), [0, 0, 0, 0])
    timing.move(at: 1_431_000_000)
    XCTAssertEqual(timing.take(), [1, 23, 1, 0])
  }

  /// A direction change ends a burst but must not lose its counters.
  func testShortDirectionChangesDoNotCountTimeOnOtherDesktop() {
    var timing = MacMotionTiming()
    for start: UInt64 in [1_000_000_000, 1_100_000_000] {
      timing.pump(at: start)
      timing.move(at: start)
      timing.pump(at: start + 8_000_000)
      timing.endBurst()
    }
    XCTAssertEqual(timing.takeWindow(), [2, 0, 0, 8, 16])
    XCTAssertEqual(timing.takeWindow(), [0, 0, 0, 0, 0])
  }

  /// Even at a 125 Hz preset, short bursts should request low-latency scheduling.
  func testActiveSchedulingEndsAfterTheBurst() {
    var cadence = MacInputCadence(hz: 125)
    _ = cadence.rate(phase: 6, active: true, now: 1)
    XCTAssertTrue(cadence.interactive)
    _ = cadence.rate(phase: 6, active: false, now: 1.1)
    XCTAssertTrue(cadence.interactive)
    _ = cadence.rate(phase: 6, active: false, now: 1.2)
    XCTAssertFalse(cadence.interactive)
    _ = cadence.rate(phase: 6, active: true, now: 2)
    _ = cadence.rate(phase: 1, active: false, now: 2.01)
    XCTAssertFalse(cadence.interactive)
  }

  /// Use the promised extension and the selected screen without accessing a file.
  func testDragPreviewUsesSystemTypeAndStaysWithinScreen() {
    XCTAssertEqual(MacDragPromiseFile(index: 0, name: "photo.PNG", size: 1).contentType, .png)
    XCTAssertEqual(MacDragPromiseFile(index: 0, name: "README", size: 1).contentType, .data)
    let screen = CGRect(x: -1440, y: 12, width: 1440, height: 870)
    for point in [CGPoint(x: -1440, y: 12), CGPoint(x: -1, y: 881), CGPoint(x: -300, y: 450)] {
      let frame = MacDragPromiseHost.previewFrame(at: point, visible: screen)
      XCTAssertTrue(screen.contains(frame))
      XCTAssertLessThanOrEqual(abs(frame.midX - point.x), frame.width / 2 + 10)
      XCTAssertLessThanOrEqual(abs(frame.midY - point.y), frame.height / 2 + 10)
    }
  }

  /// A successful dialog alone never authorizes a missing or unpaired selection.
  func testPairingRequiresOneAuthenticatedComputer() {
    XCTAssertTrue(MacInputBluetooth.validSelection(count: 1, paired: true, major: 1))
    XCTAssertTrue(MacInputBluetooth.validSelection(count: 1, paired: true, major: 0))
    XCTAssertFalse(MacInputBluetooth.validSelection(count: 1, paired: false, major: 1))
    XCTAssertFalse(MacInputBluetooth.validSelection(count: 2, paired: true, major: 1))
    XCTAssertFalse(MacInputBluetooth.validSelection(count: 1, paired: true, major: 2))
  }

  /// Refuse oversize reads and split records to the negotiated channel MTU.
  func testRadioChunkBounds() {
    XCTAssertEqual(MacInputBluetooth.service.length, 16)
    XCTAssertEqual(MacInputBluetooth.chunk(remaining: 400, mtu: 127), 127)
    XCTAssertEqual(MacInputBluetooth.chunk(remaining: 40, mtu: 127), 40)
    XCTAssertEqual(MacInputBluetooth.chunk(remaining: 8193, mtu: 127), 0)
    XCTAssertEqual(MacInputBluetooth.chunk(remaining: 60, mtu: 0), 0)
  }

  /// Mission Control distinguishes arrows from ordinary Control chords.
  func testControlArrowsKeepDirectionalFlags() {
    for code: CGKeyCode in [123, 124, 125, 126] {
      for control: Int32 in [0xe0, 0xe4] {
        let flags = MacInputInjection.keyboardFlags(code: code, keys: [control])
        XCTAssertEqual(flags, [.maskControl, .maskNumericPad, .maskSecondaryFn])
      }
    }
  }

  /// Shift input-source switching and ordinary text must not inherit arrow flags.
  func testOrdinaryKeysKeepOnlySharedModifiers() {
    XCTAssertEqual(MacInputInjection.keyboardFlags(code: 49, keys: [0xe0]), [.maskControl])
    XCTAssertEqual(MacInputInjection.keyboardFlags(code: 0, keys: [0xe5, 0xe6, 0xe7]),
                   [.maskShift, .maskAlternate, .maskCommand])
    XCTAssertEqual(MacInputInjection.keyboardFlags(code: 0, keys: []), [])
  }
}
