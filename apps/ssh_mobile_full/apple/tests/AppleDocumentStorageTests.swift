import Foundation
import XCTest

final class AppleDocumentStorageTests: XCTestCase {
  private var fixture: URL!
  private let files = FileManager.default

  override func setUpWithError() throws {
    fixture = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.createDirectory(at: fixture, withIntermediateDirectories: false)
  }

  override func tearDownWithError() throws {
    try files.removeItem(at: fixture)
  }

  func testImportCopiesFileWithoutChangingTheSourceAndReleasesCopy() throws {
    let source = fixture.appendingPathComponent("notes.txt")
    let contents = Data("public test document".utf8)
    try contents.write(to: source)
    let storage = AppleDocumentStorage(temporaryDirectory: fixture)

    let document = try storage.importFile(source)
    XCTAssertEqual(document.url.lastPathComponent, "notes.txt")
    XCTAssertEqual(document.size, Int64(contents.count))
    XCTAssertNotEqual(document.url, source)
    XCTAssertEqual(try Data(contentsOf: document.url), contents)

    storage.release(document)
    XCTAssertFalse(files.fileExists(atPath: document.url.deletingLastPathComponent().path))
    XCTAssertEqual(try Data(contentsOf: source), contents)
  }

  func testOversizedAndNonRegularInputsLeaveNoStagedFiles() throws {
    let source = fixture.appendingPathComponent("oversized.bin")
    try Data().write(to: source)
    let output = try FileHandle(forWritingTo: source)
    try output.truncate(atOffset: 100 * 1024 * 1024 + 1)
    try output.close()
    let storage = AppleDocumentStorage(temporaryDirectory: fixture)
    XCTAssertThrowsError(try storage.importFile(source, maximumBytes: 100 * 1024 * 1024)) { error in
      XCTAssertEqual(error as? AppleDocumentError, .tooLarge)
    }
    let directory = fixture.appendingPathComponent("folder", isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    XCTAssertThrowsError(try storage.importFile(directory))
    let symlink = fixture.appendingPathComponent("alias.txt")
    try files.createSymbolicLink(at: symlink, withDestinationURL: source)
    XCTAssertThrowsError(try storage.importFile(symlink))
    let parentRef = fixture.appendingPathComponent("..")
    XCTAssertThrowsError(try storage.importFile(parentRef)) { error in
      XCTAssertEqual(error as? AppleDocumentError, .openFailed)
    }
    let stagedRoot = fixture.appendingPathComponent("ssh-mobile-open-documents")
    XCTAssertTrue(try files.contentsOfDirectory(atPath: stagedRoot.path).isEmpty)
    let unlimited = try storage.importFile(source)
    XCTAssertEqual(unlimited.size, 100 * 1024 * 1024 + 1)
    storage.release(unlimited)
  }

  func testPreparationClearsAbandonedFilesAndEmptyFilesCanBeOpened() throws {
    let root = fixture.appendingPathComponent("ssh-mobile-open-documents", isDirectory: true)
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    try Data().write(to: root.appendingPathComponent("abandoned.txt"))
    let storage = AppleDocumentStorage(temporaryDirectory: fixture)
    try storage.prepare()
    XCTAssertTrue(try files.contentsOfDirectory(atPath: root.path).isEmpty)

    let source = fixture.appendingPathComponent("empty.txt")
    try Data().write(to: source)
    let document = try storage.importFile(source)
    XCTAssertEqual(document.size, 0)
    XCTAssertTrue(files.fileExists(atPath: document.url.path))
  }

#if os(macOS)
  func testSaveCopiesAndReplacesTheSelectedDestination() throws {
    let source = fixture.appendingPathComponent("notes.txt")
    let contents = Data("public test document".utf8)
    try contents.write(to: source)
    let storage = AppleDocumentStorage(temporaryDirectory: fixture)
    let document = try storage.importFile(source)
    let destination = fixture.appendingPathComponent("copy.txt")

    try storage.save(document, to: destination)
    XCTAssertEqual(try Data(contentsOf: destination), contents)
    try Data("old copy".utf8).write(to: destination)
    try storage.save(document, to: destination)
    XCTAssertEqual(try Data(contentsOf: destination), contents)
    XCTAssertEqual(try Data(contentsOf: source), contents)
  }
#endif
}
