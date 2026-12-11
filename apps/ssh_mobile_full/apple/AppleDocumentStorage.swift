import Foundation

enum AppleDocumentError: String, Error {
  case openFailed = "OPEN_FAILED"
  case tooLarge = "TOO_LARGE"
  case previewUnavailable = "PREVIEW_UNAVAILABLE"
  case saveFailed = "SAVE_FAILED"
}

struct StagedAppleDocument {
  let url: URL
  let size: Int64
}

final class AppleDocumentStorage {
  private let files = FileManager.default
  private let root: URL
  private var prepared = false

  init(temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
    root = temporaryDirectory.appendingPathComponent("ssh-mobile-open-documents", isDirectory: true)
  }

  func importFile(_ url: URL, maximumBytes: Int64? = nil) throws -> StagedAppleDocument {
    try prepare()
    let name = url.lastPathComponent
    guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
      throw AppleDocumentError.openFailed
    }
    if let maximumBytes = maximumBytes,
       let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
       let size = values.fileSize,
       Int64(size) > maximumBytes {
      throw AppleDocumentError.tooLarge
    }
    let target = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
      .appendingPathComponent(name)
    let directory = target.deletingLastPathComponent()
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    do {
      var coordinationError: NSError?
      var copied: Result<Int64, Error>?
      NSFileCoordinator(filePresenter: nil).coordinate(
        readingItemAt: url, options: [], error: &coordinationError
      ) { source in
        copied = Result { try self.copyFile(source, to: target, maximumBytes: maximumBytes) }
      }
      if let coordinationError = coordinationError { throw coordinationError }
      guard let copied = copied else { throw AppleDocumentError.openFailed }
      return StagedAppleDocument(url: target, size: try copied.get())
    } catch {
      try? files.removeItem(at: directory)
      throw error
    }
  }

  func release(_ document: StagedAppleDocument) {
    try? files.removeItem(at: document.url.deletingLastPathComponent())
  }

  func prepare() throws {
    guard !prepared else { return }
    if files.fileExists(atPath: root.path) {
      try files.removeItem(at: root)
    }
    try files.createDirectory(
      at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    prepared = true
  }

  private func copyFile(_ source: URL, to target: URL, maximumBytes: Int64?) throws -> Int64 {
    let properties = try source.resourceValues(
      forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
    guard properties.isRegularFile == true, properties.isSymbolicLink != true else {
      throw AppleDocumentError.openFailed
    }
    if let maximumBytes = maximumBytes, let size = properties.fileSize, Int64(size) > maximumBytes {
      throw AppleDocumentError.tooLarge
    }
    guard files.createFile(atPath: target.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw AppleDocumentError.openFailed }

    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    let output = try FileHandle(forWritingTo: target)
    defer { try? output.close() }
    var size: Int64 = 0
    while let chunk = try input.read(upToCount: 256 * 1024), !chunk.isEmpty {
      size += Int64(chunk.count)
      if let maximumBytes = maximumBytes, size > maximumBytes {
        throw AppleDocumentError.tooLarge
      }
      try output.write(contentsOf: chunk)
    }
    return size
  }

#if os(macOS)
  func save(_ document: StagedAppleDocument, to destination: URL) throws {
    var coordinationError: NSError?
    var saved: Result<Void, Error>?
    NSFileCoordinator(filePresenter: nil).coordinate(
      writingItemAt: destination, options: .forReplacing, error: &coordinationError
    ) { url in
      saved = Result {
        let staging = try self.files.url(
          for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? self.files.removeItem(at: staging) }
        let copy = staging.appendingPathComponent(UUID().uuidString)
        try self.files.copyItem(at: document.url, to: copy)
        if self.files.fileExists(atPath: url.path) {
          _ = try self.files.replaceItemAt(url, withItemAt: copy)
        } else {
          try self.files.moveItem(at: copy, to: url)
        }
      }
    }
    if let coordinationError = coordinationError { throw coordinationError }
    guard let saved = saved else { throw AppleDocumentError.saveFailed }
    try saved.get()
  }
#endif
}
