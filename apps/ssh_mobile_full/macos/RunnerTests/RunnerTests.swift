import Cocoa
import XCTest
@testable import ssh_mobile

final class RunnerTests: XCTestCase {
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
