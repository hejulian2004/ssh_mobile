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

  /// Only a receiving session or a still-held physical press can start a drag.
  func testNativeDragHoldPhases() {
    for phase: Int32 in -2...8 {
      XCTAssertEqual(MacDragHoldPolicy.mode(phase: phase, localLeftHeld: false), phase == 6 ? .receiving : .none)
      let expected: MacDragHoldMode = switch phase {
      case 6: .receiving
      case 5: .returnThenLocal
      case 3, 7: .local
      default: .none
      }
      XCTAssertEqual(MacDragHoldPolicy.mode(phase: phase, localLeftHeld: true), expected)
    }
  }

  /// Unavailable holds never fetch files. A pending press expires even if no event arrives.
  func testCatcherTimeoutAndReleasedOffer() {
    let host = MacDragPromiseHost { _, _, _, _ in XCTFail("premature fetch") }
    let files = [MacDragPromiseFile(index: 0, name: "document.pdf", size: 20)]
    host.begin(offerId: "test", files: files, prepare: { .none }, press: { _ in XCTFail(); return false })
    XCTAssertFalse(host.active)
    host.begin(offerId: "test", files: files, prepare: { .local }, press: { _ in false })
    XCTAssertFalse(host.active)
    host.begin(offerId: "test", files: files, prepare: { .receiving }, press: { $0 == .receiving })
    XCTAssertTrue(host.active)
    host.begin(offerId: "other", files: files, prepare: { XCTFail(); return .none }, press: { _ in false })
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
    XCTAssertFalse(host.active)
  }

  /// Hide only the catcher during the gesture and detach it on cancellation.
  func testNativeDragPanelLifecycle() throws {
    let host = MacDragPromiseHost { _, _, _, _ in XCTFail("unexpected write") }
    defer { host.dismiss() }
    host.begin(offerId: "test", files: [MacDragPromiseFile(index: 0, name: "a.txt", size: 1)],
               prepare: { .local }, press: { $0 == .local })
    let source = try XCTUnwrap(NSApplication.shared.windows.compactMap { $0.contentView as? MacPromiseSource }.first)
    let panel = try XCTUnwrap(source.window)
    let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero,
      modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
      eventNumber: 1, clickCount: 1, pressure: 1))
    source.mouseDown(with: click)
    XCTAssertFalse(panel.ignoresMouseEvents)
    source.onBegan?()
    XCTAssertTrue(panel.ignoresMouseEvents)
    XCTAssertEqual(panel.alphaValue, 0)
    XCTAssertTrue(host.active)
    source.onEnded?()
    XCTAssertFalse(host.active)
    XCTAssertFalse(panel.isVisible)
  }

  /// Reject foreign providers and report a failed write without publishing a file.
  func testNativePromiseFailure() throws {
    let done = expectation(description: "both writes rejected")
    done.expectedFulfillmentCount = 2
    let files = [MacDragPromiseFile(index: 0, name: "empty.png", size: 8)]
    let first = MacPromiseSource(offerId: "a", files: files) { _, _, _, completion in completion(false) }
    let second = MacPromiseSource(offerId: "b", files: files) { _, _, _, _ in XCTFail() }
    let provider = try XCTUnwrap(first.draggingItems(at: .zero)[0].item as? NSFilePromiseProvider)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    for source in [first, second] {
      source.filePromiseProvider(provider, writePromiseTo: url) { error in
        XCTAssertNotNil(error)
        done.fulfill()
      }
    }
    wait(for: [done], timeout: 2)
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }

  /// A native item is metadata-only until its destination requests a write.
  func testNativePromiseItems() throws {
    let done = expectation(description: "requested file written")
    let files = ["a.pdf", "b.png", "c"].enumerated().map {
      MacDragPromiseFile(index: $0.offset, name: $0.element, size: 3)
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let source = MacPromiseSource(offerId: "batch", files: files) { offer, index, path, completion in
      XCTAssertEqual(offer, "batch")
      XCTAssertEqual(index, 1)
      XCTAssertEqual(path, url.path)
      completion(FileManager.default.createFile(atPath: path, contents: Data([1, 2, 3])))
    }
    XCTAssertTrue(source.acceptsFirstMouse(for: nil))
    let items = source.draggingItems(at: .zero)
    XCTAssertEqual(items.count, 3)
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    let provider = try XCTUnwrap(items[1].item as? NSFilePromiseProvider)
    XCTAssertEqual(source.filePromiseProvider(provider, fileNameForType: provider.fileType), "b.png")
    XCTAssertNotIdentical(source.operationQueue(for: provider), OperationQueue.main)
    source.filePromiseProvider(provider, writePromiseTo: url) { error in
      XCTAssertNil(error)
      done.fulfill()
    }
    wait(for: [done], timeout: 2)
    XCTAssertEqual(try Data(contentsOf: url), Data([1, 2, 3]))
  }

  /// Use the promised extension and the selected screen without accessing a file.
  func testDragCatcherUsesSystemTypeAndStaysWithinScreen() {
    XCTAssertEqual(MacDragPromiseFile(index: 0, name: "photo.PNG", size: 1).contentType, .png)
    XCTAssertEqual(MacDragPromiseFile(index: 0, name: "README", size: 1).contentType, .data)
    let screen = CGRect(x: -1440, y: 12, width: 1440, height: 870)
    for point in [CGPoint(x: -1440, y: 12), CGPoint(x: -1, y: 881), CGPoint(x: -300, y: 450)] {
      let frame = MacDragPromiseHost.catcherFrame(at: point, visible: screen)
      XCTAssertTrue(screen.contains(frame))
      XCTAssertTrue(frame.contains(point))
      XCTAssertEqual(frame.width, 96)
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
