import FileProvider
import Foundation
import UniformTypeIdentifiers

/// Read-only `NSFileProviderItem` representing a remote SFTP file or directory
/// inside an authorized root directory.
final class SftpFileProviderItem: NSObject, NSFileProviderItem {
  let itemIdentifier: NSFileProviderItemIdentifier
  let parentItemIdentifier: NSFileProviderItemIdentifier
  let filename: String
  let contentType: UTType
  let documentSize: NSNumber?
  let contentModificationDate: Date?
  let itemVersion: NSFileProviderItemVersion
  let capabilities: NSFileProviderItemCapabilities

  init(entry: FinderSftpEntry, domainVersion: Int) {
    if entry.relativePath.isEmpty {
      itemIdentifier = .rootContainer
      parentItemIdentifier = .rootContainer
    } else {
      itemIdentifier = NSFileProviderItemIdentifier(entry.relativePath)
      let parent = (entry.relativePath as NSString).deletingLastPathComponent
      parentItemIdentifier = parent.isEmpty
        ? .rootContainer
        : NSFileProviderItemIdentifier(parent)
    }
    filename = entry.name
    if entry.isDirectory {
      contentType = .folder
      documentSize = nil
      capabilities = [.allowsReading, .allowsContentEnumerating]
    } else {
      let ext = (entry.name as NSString).pathExtension
      contentType = UTType(filenameExtension: ext) ?? .data
      documentSize = NSNumber(value: entry.size)
      capabilities = [.allowsReading]
    }
    contentModificationDate = entry.modifiedAt
    let mtime = Int64(entry.modifiedAt?.timeIntervalSince1970 ?? 0)
    let contentTag = Data("v\(domainVersion)-\(entry.size)-\(mtime)".utf8)
    let metaTag = Data("v\(domainVersion)-\(entry.name)-\(mtime)".utf8)
    itemVersion = NSFileProviderItemVersion(contentVersion: contentTag, metadataVersion: metaTag)
    super.init()
  }
}

/// Strictly read-only `NSFileProviderReplicatedExtension` backed by an isolated
/// SFTP session per request. Rejects all mutations, path escapes, symlinks,
/// host-key mismatches, and revoked authorizations.
final class SftpFileProviderExtension: NSObject, NSFileProviderReplicatedExtension {
  private let domain: NSFileProviderDomain
  private let store: FinderAuthorizationStore
  private let clientFactory: FinderSftpClientFactory
  private let stagingRoot: URL
  private let queue = DispatchQueue(label: "ssh-mobile.finder-sftp-provider", qos: .userInitiated)
  private let stateLock = NSLock()
  private var invalidated = false
  private var activeProgresses: [UUID: Progress] = [:]

  required convenience init(domain: NSFileProviderDomain) {
    let store = FinderAuthorizationStore(
      directory: FinderAuthorizationStore.defaultDirectory(),
      credentials: KeychainFinderCredentialStore()
    )
    self.init(
      domain: domain,
      store: store,
      clientFactory: Libssh2SftpClientFactory(),
      stagingRoot: FileManager.default.temporaryDirectory
        .appendingPathComponent("ssh-mobile-finder-staging", isDirectory: true)
    )
  }

  init(
    domain: NSFileProviderDomain,
    store: FinderAuthorizationStore,
    clientFactory: FinderSftpClientFactory,
    stagingRoot: URL
  ) {
    self.domain = domain
    self.store = store
    self.clientFactory = clientFactory
    self.stagingRoot = stagingRoot
    super.init()
  }

  func invalidate() {
    stateLock.lock()
    invalidated = true
    let running = Array(activeProgresses.values)
    activeProgresses.removeAll()
    stateLock.unlock()
    for progress in running {
      progress.cancel()
    }
  }

  func item(
    for identifier: NSFileProviderItemIdentifier,
    request: NSFileProviderRequest,
    completionHandler: @escaping (NSFileProviderItem?, Error?) -> Void
  ) -> Progress {
    let progress = registerProgress()
    queue.async { [weak self] in
      guard let self = self else { return }
      defer { self.unregisterProgress(progress) }
      if self.isCancelledOrInvalidated(progress) {
        completionHandler(nil, CocoaError(.userCancelled))
        return
      }
      do {
        let relative = try self.relativePath(for: identifier)
        let (auth, cred) = try self.store.loadActiveCredentials(
          forDomain: self.domain.identifier.rawValue)
        let session = try self.clientFactory.openSession(
          authorization: auth, credential: cred)
        defer { session.close() }
        let entry = try session.statItem(relativePath: relative)
        if entry.isSymlink {
          throw FinderSftpError.symlinkNotSupported
        }
        completionHandler(
          SftpFileProviderItem(entry: entry, domainVersion: auth.connectionVersion),
          nil
        )
      } catch {
        completionHandler(nil, Self.mapError(error))
      }
    }
    return progress
  }

  func fetchContents(
    for itemIdentifier: NSFileProviderItemIdentifier,
    version requestedVersion: NSFileProviderItemVersion?,
    request: NSFileProviderRequest,
    completionHandler: @escaping (URL?, NSFileProviderItem?, Error?) -> Void
  ) -> Progress {
    let progress = registerProgress()
    queue.async { [weak self] in
      guard let self = self else { return }
      defer { self.unregisterProgress(progress) }
      if self.isCancelledOrInvalidated(progress) {
        completionHandler(nil, nil, CocoaError(.userCancelled))
        return
      }
      var tempURL: URL?
      do {
        let relative = try self.relativePath(for: itemIdentifier)
        guard !relative.isEmpty else {
          throw FinderSftpError.invalidRequest
        }
        let (auth, cred) = try self.store.loadActiveCredentials(
          forDomain: self.domain.identifier.rawValue)
        let session = try self.clientFactory.openSession(
          authorization: auth, credential: cred)
        defer { session.close() }
        let entry = try session.statItem(relativePath: relative)
        if entry.isSymlink {
          throw FinderSftpError.symlinkNotSupported
        }
        if entry.isDirectory {
          throw FinderSftpError.invalidRequest
        }
        let files = FileManager.default
        try files.createDirectory(
          at: self.stagingRoot,
          withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700]
        )
        let staged = self.stagingRoot.appendingPathComponent(UUID().uuidString)
        tempURL = staged
        try session.downloadFile(relativePath: relative, to: staged) { [weak self] in
          self?.isCancelledOrInvalidated(progress) ?? true
        }
        if self.isCancelledOrInvalidated(progress) {
          throw CocoaError(.userCancelled)
        }
        let item = SftpFileProviderItem(entry: entry, domainVersion: auth.connectionVersion)
        tempURL = nil
        completionHandler(staged, item, nil)
      } catch {
        if let partial = tempURL {
          try? FileManager.default.removeItem(at: partial)
        }
        completionHandler(nil, nil, Self.mapError(error))
      }
    }
    return progress
  }

  func createItem(
    basedOn itemTemplate: NSFileProviderItem,
    fields: NSFileProviderItemFields,
    contents url: URL?,
    options: NSFileProviderCreateItemOptions = [],
    request: NSFileProviderRequest,
    completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
  ) -> Progress {
    completionHandler(nil, [], false, Self.readOnlyError())
    return Progress()
  }

  func modifyItem(
    _ item: NSFileProviderItem,
    baseVersion version: NSFileProviderItemVersion,
    changedFields: NSFileProviderItemFields,
    contents newContents: URL?,
    options: NSFileProviderModifyItemOptions = [],
    request: NSFileProviderRequest,
    completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
  ) -> Progress {
    completionHandler(nil, [], false, Self.readOnlyError())
    return Progress()
  }

  func deleteItem(
    identifier: NSFileProviderItemIdentifier,
    baseVersion version: NSFileProviderItemVersion,
    options: NSFileProviderDeleteItemOptions = [],
    request: NSFileProviderRequest,
    completionHandler: @escaping (Error?) -> Void
  ) -> Progress {
    completionHandler(Self.readOnlyError())
    return Progress()
  }

  func enumerator(
    for containerItemIdentifier: NSFileProviderItemIdentifier,
    request: NSFileProviderRequest
  ) throws -> NSFileProviderEnumerator {
    let relative = try relativePath(for: containerItemIdentifier)
    return SftpFileProviderEnumerator(
      domainId: domain.identifier.rawValue,
      relativePath: relative,
      store: store,
      clientFactory: clientFactory,
      queue: queue
    )
  }

  private func relativePath(for identifier: NSFileProviderItemIdentifier) throws -> String {
    if identifier == .rootContainer || identifier == .workingSet {
      return ""
    }
    if identifier == .trashContainer {
      throw FinderSftpError.notFound
    }
    _ = try FinderPathPolicy.resolveRemotePath(rootPath: "/", relativePath: identifier.rawValue)
    return identifier.rawValue
  }

  private func registerProgress() -> Progress {
    let id = UUID()
    let progress = Progress(totalUnitCount: 1)
    stateLock.lock()
    activeProgresses[id] = progress
    let alreadyInvalidated = invalidated
    stateLock.unlock()
    if alreadyInvalidated {
      progress.cancel()
    }
    progress.setUserInfoObject(id, forKey: ProgressUserInfoKey("sshMobileOpId"))
    return progress
  }

  private func unregisterProgress(_ progress: Progress) {
    if let id = progress.userInfo[ProgressUserInfoKey("sshMobileOpId")] as? UUID {
      stateLock.lock()
      activeProgresses.removeValue(forKey: id)
      stateLock.unlock()
    }
  }

  private func isCancelledOrInvalidated(_ progress: Progress) -> Bool {
    stateLock.lock()
    let isInv = invalidated
    stateLock.unlock()
    return isInv || progress.isCancelled
  }

  static func readOnlyError() -> NSError {
    NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: nil)
  }

  static func mapError(_ error: Error) -> Error {
    if let cocoa = error as? CocoaError, cocoa.code == .userCancelled {
      return cocoa
    }
    guard let sftpError = error as? FinderSftpError else {
      return NSFileProviderError(.serverUnreachable)
    }
    switch sftpError {
    case .revoked, .hostKeyMismatch, .missingHostKey, .authenticationFailed:
      return NSFileProviderError(.notAuthenticated)
    case .notFound, .pathOutsideRoot, .symlinkNotSupported:
      return NSFileProviderError(.noSuchItem)
    case .readOnly:
      return readOnlyError()
    case .connectionFailed, .libssh2Unavailable, .unavailable, .ioFailed,
         .invalidRequest, .unsupportedConnection:
      return NSFileProviderError(.serverUnreachable)
    }
  }
}

final class SftpFileProviderEnumerator: NSObject, NSFileProviderEnumerator {
  private let domainId: String
  private let relativePath: String
  private let store: FinderAuthorizationStore
  private let clientFactory: FinderSftpClientFactory
  private let queue: DispatchQueue
  private let lock = NSLock()
  private var invalidated = false

  init(
    domainId: String,
    relativePath: String,
    store: FinderAuthorizationStore,
    clientFactory: FinderSftpClientFactory,
    queue: DispatchQueue
  ) {
    self.domainId = domainId
    self.relativePath = relativePath
    self.store = store
    self.clientFactory = clientFactory
    self.queue = queue
    super.init()
  }

  func invalidate() {
    lock.lock()
    invalidated = true
    lock.unlock()
  }

  func enumerateItems(
    for observer: NSFileProviderEnumerationObserver,
    startingAt page: NSFileProviderPage
  ) {
    queue.async { [weak self] in
      guard let self = self else { return }
      self.lock.lock()
      let isInv = self.invalidated
      self.lock.unlock()
      if isInv {
        observer.finishEnumeratingWithError(CocoaError(.userCancelled))
        return
      }
      do {
        let (auth, cred) = try self.store.loadActiveCredentials(forDomain: self.domainId)
        let session = try self.clientFactory.openSession(authorization: auth, credential: cred)
        defer { session.close() }
        let entries = try session.listDirectory(relativePath: self.relativePath)
          .filter { !$0.isSymlink }
        let items = entries.map {
          SftpFileProviderItem(entry: $0, domainVersion: auth.connectionVersion)
        }
        observer.didEnumerate(items)
        observer.finishEnumerating(upTo: nil)
      } catch {
        observer.finishEnumeratingWithError(SftpFileProviderExtension.mapError(error))
      }
    }
  }
}
