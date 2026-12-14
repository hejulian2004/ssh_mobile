import FileProvider
import Foundation
import XCTest

final class FinderSftpTests: XCTestCase {
  private var fixtureDir: URL!
  private var stagingDir: URL!
  private var credStore: InMemoryCredentialStore!
  private var authStore: FinderAuthorizationStore!

  override func setUpWithError() throws {
    let base = FileManager.default.temporaryDirectory
      .appendingPathComponent("finder-sftp-tests-\(UUID().uuidString)", isDirectory: true)
    fixtureDir = base.appendingPathComponent("store", isDirectory: true)
    stagingDir = base.appendingPathComponent("staging", isDirectory: true)
    try FileManager.default.createDirectory(at: fixtureDir, withIntermediateDirectories: true)
    credStore = InMemoryCredentialStore()
    authStore = FinderAuthorizationStore(directory: fixtureDir, credentials: credStore)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: fixtureDir.deletingLastPathComponent())
  }

  func testPathPolicyNormalizesAndBlocksEscapeAttempts() throws {
    XCTAssertEqual(try FinderPathPolicy.normalizeRootPath("/srv/data/"), "/srv/data")
    XCTAssertEqual(try FinderPathPolicy.normalizeRootPath("/"), "/")
    XCTAssertEqual(
      try FinderPathPolicy.resolveRemotePath(rootPath: "/srv/data", relativePath: ""),
      "/srv/data"
    )
    XCTAssertEqual(
      try FinderPathPolicy.resolveRemotePath(rootPath: "/srv/data", relativePath: "sub/notes.txt"),
      "/srv/data/sub/notes.txt"
    )
    XCTAssertThrowsError(
      try FinderPathPolicy.resolveRemotePath(rootPath: "/srv/data", relativePath: "../etc/passwd")
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .pathOutsideRoot)
    }
    XCTAssertThrowsError(
      try FinderPathPolicy.resolveRemotePath(rootPath: "/srv/data", relativePath: "/etc/passwd")
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .pathOutsideRoot)
    }
    XCTAssertThrowsError(
      try FinderPathPolicy.resolveRemotePath(rootPath: "/srv/data", relativePath: "a\0b")
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .pathOutsideRoot)
    }
  }

  func testHostKeyVerifierEnforcesExactSha256Match() throws {
    let hostKey = Data("ssh-ed25519-test-public-key-bytes".utf8)
    let expected = FinderHostKeyVerifier.sha256Fingerprint(for: hostKey)
    XCTAssertNoThrow(try FinderHostKeyVerifier.verify(hostKeyBytes: hostKey, expectedFingerprint: expected))
    XCTAssertThrowsError(
      try FinderHostKeyVerifier.verify(
        hostKeyBytes: Data("tampered-host-key".utf8),
        expectedFingerprint: expected
      )
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .hostKeyMismatch)
    }
    XCTAssertThrowsError(
      try FinderHostKeyVerifier.verify(hostKeyBytes: hostKey, expectedFingerprint: "")
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .missingHostKey)
    }
  }

  func testTwoServersIsolateCredentialsAndRevokeDeletesImmediately() throws {
    let fp1 = FinderHostKeyVerifier.sha256Fingerprint(for: Data("key-1".utf8))
    let fp2 = FinderHostKeyVerifier.sha256Fingerprint(for: Data("key-2".utf8))

    let first = try authStore.authorize(
      serverId: "srv-1",
      displayName: "Server 1",
      host: "10.0.0.1",
      port: 22,
      username: "alice",
      authMethod: .password,
      rootPath: "/srv/a",
      hostKeyAlgorithm: "ssh-ed25519",
      hostKeyFingerprint: fp1,
      credential: FinderCredential(password: "secret-a", privateKey: nil)
    )
    let second = try authStore.authorize(
      serverId: "srv-2",
      displayName: "Server 2",
      host: "10.0.0.2",
      port: 22,
      username: "bob",
      authMethod: .ed25519,
      rootPath: "/srv/b",
      hostKeyAlgorithm: "ssh-ed25519",
      hostKeyFingerprint: fp2,
      credential: FinderCredential(password: nil, privateKey: "ed25519-key-b")
    )

    let (auth1, cred1) = try authStore.loadActiveCredentials(forDomain: first.authorization.domainId)
    let (auth2, cred2) = try authStore.loadActiveCredentials(forDomain: second.authorization.domainId)
    XCTAssertEqual(auth1.serverId, "srv-1")
    XCTAssertEqual(cred1.password, "secret-a")
    XCTAssertEqual(auth2.serverId, "srv-2")
    XCTAssertEqual(cred2.privateKey, "ed25519-key-b")

    let revokedIds = try authStore.revokeAll(forServer: "srv-1")
    XCTAssertEqual(revokedIds, [first.authorization.domainId])
    XCTAssertThrowsError(
      try authStore.loadActiveCredentials(forDomain: first.authorization.domainId)
    ) { error in
      XCTAssertEqual(error as? FinderSftpError, .revoked)
    }
    XCTAssertNil(try credStore.load(for: first.authorization.domainId))
    // Server 2 remains unaffected.
    XCTAssertNoThrow(try authStore.loadActiveCredentials(forDomain: second.authorization.domainId))
  }

  func testExtensionIsReadOnlySkipsSymlinksAndCleansUpFailedDownloads() throws {
    let fp = FinderHostKeyVerifier.sha256Fingerprint(for: Data("host-key".utf8))
    let authorized = try authStore.authorize(
      serverId: "srv-1",
      displayName: "Prod",
      host: "10.0.0.1",
      port: 22,
      username: "deploy",
      authMethod: .password,
      rootPath: "/srv/app",
      hostKeyAlgorithm: "ssh-ed25519",
      hostKeyFingerprint: fp,
      credential: FinderCredential(password: "pw", privateKey: nil)
    ).authorization

    let fakeFactory = FakeSftpClientFactory(entries: [
      "": FinderSftpEntry(
        relativePath: "", name: "app", isDirectory: true, isSymlink: false, size: 0, modifiedAt: nil),
      "readme.txt": FinderSftpEntry(
        relativePath: "readme.txt", name: "readme.txt", isDirectory: false, isSymlink: false,
        size: 11, modifiedAt: nil),
      "link.txt": FinderSftpEntry(
        relativePath: "link.txt", name: "link.txt", isDirectory: false, isSymlink: true,
        size: 5, modifiedAt: nil),
    ], contents: [
      "readme.txt": Data("hello world".utf8),
    ])

    let domain = NSFileProviderDomain(
      identifier: NSFileProviderDomainIdentifier(authorized.domainId),
      displayName: authorized.displayName
    )
    let ext = SftpFileProviderExtension(
      domain: domain,
      store: authStore,
      clientFactory: fakeFactory,
      stagingRoot: stagingDir
    )

    // 1. Enumeration skips symlinks and reports read-only capabilities.
    let enumExp = expectation(description: "enumerate")
    let enumerator = try ext.enumerator(for: .rootContainer, request: NSFileProviderRequest())
    let observer = CapturingEnumerationObserver {
      enumExp.fulfill()
    }
    enumerator.enumerateItems(for: observer, startingAt: NSFileProviderPage.initialPageSortedByDate as NSFileProviderPage)
    wait(for: [enumExp], timeout: 5)
    XCTAssertNil(observer.error)
    XCTAssertEqual(observer.items.map(\.filename), ["readme.txt"])
    XCTAssertEqual(observer.items.first?.capabilities, [.allowsReading])

    // 2. Fetch contents succeeds and returns staged file matching bytes.
    let fetchExp = expectation(description: "fetch")
    var fetchedURL: URL?
    var fetchError: Error?
    _ = ext.fetchContents(
      for: NSFileProviderItemIdentifier("readme.txt"),
      version: nil,
      request: NSFileProviderRequest()
    ) { url, _, error in
      fetchedURL = url
      fetchError = error
      fetchExp.fulfill()
    }
    wait(for: [fetchExp], timeout: 5)
    XCTAssertNil(fetchError)
    XCTAssertNotNil(fetchedURL)
    XCTAssertEqual(try Data(contentsOf: fetchedURL!), Data("hello world".utf8))
    try? FileManager.default.removeItem(at: fetchedURL!)

    // 3. Failed download cleans up any partial temp file.
    fakeFactory.failDownloads = true
    let failExp = expectation(description: "fail-fetch")
    _ = ext.fetchContents(
      for: NSFileProviderItemIdentifier("readme.txt"),
      version: nil,
      request: NSFileProviderRequest()
    ) { url, _, error in
      XCTAssertNil(url)
      XCTAssertNotNil(error)
      failExp.fulfill()
    }
    wait(for: [failExp], timeout: 5)
    let remaining = (try? FileManager.default.contentsOfDirectory(atPath: stagingDir.path)) ?? []
    XCTAssertTrue(remaining.isEmpty)

    // 4. Write/delete mutations fail closed with read-only error without opening SFTP.
    let beforeOpens = fakeFactory.openCount
    let delExp = expectation(description: "delete-denied")
    _ = ext.deleteItem(
      identifier: NSFileProviderItemIdentifier("readme.txt"),
      baseVersion: NSFileProviderItemVersion(),
      request: NSFileProviderRequest()
    ) { error in
      XCTAssertEqual((error as NSError?)?.code, NSFileWriteNoPermissionError)
      delExp.fulfill()
    }
    wait(for: [delExp], timeout: 5)
    XCTAssertEqual(fakeFactory.openCount, beforeOpens)

    // 5. After revocation, reads fail with notAuthenticated.
    _ = try authStore.revoke(domainId: authorized.domainId)
    let revokedExp = expectation(description: "revoked-read")
    _ = ext.item(
      for: NSFileProviderItemIdentifier("readme.txt"),
      request: NSFileProviderRequest()
    ) { item, error in
      XCTAssertNil(item)
      XCTAssertEqual((error as? NSFileProviderError)?.code, .notAuthenticated)
      revokedExp.fulfill()
    }
    wait(for: [revokedExp], timeout: 5)
  }
}

private final class InMemoryCredentialStore: FinderCredentialStore {
  private var items: [String: FinderCredential] = [:]
  func save(_ credential: FinderCredential, for domainId: String) throws {
    items[domainId] = credential
  }
  func load(for domainId: String) throws -> FinderCredential? {
    items[domainId]
  }
  func delete(for domainId: String) throws {
    items.removeValue(forKey: domainId)
  }
}

private final class FakeSftpClientFactory: FinderSftpClientFactory {
  let entries: [String: FinderSftpEntry]
  let contents: [String: Data]
  var failDownloads = false
  var openCount = 0

  init(entries: [String: FinderSftpEntry], contents: [String: Data]) {
    self.entries = entries
    self.contents = contents
  }

  func openSession(
    authorization: FinderAuthorization,
    credential: FinderCredential
  ) throws -> FinderSftpSession {
    openCount += 1
    return FakeSftpSession(entries: entries, contents: contents, failDownloads: failDownloads)
  }
}

private final class FakeSftpSession: FinderSftpSession {
  let entries: [String: FinderSftpEntry]
  let contents: [String: Data]
  let failDownloads: Bool

  init(entries: [String: FinderSftpEntry], contents: [String: Data], failDownloads: Bool) {
    self.entries = entries
    self.contents = contents
    self.failDownloads = failDownloads
  }

  func listDirectory(relativePath: String) throws -> [FinderSftpEntry] {
    entries.values.filter { !$0.relativePath.isEmpty }
  }

  func statItem(relativePath: String) throws -> FinderSftpEntry {
    guard let entry = entries[relativePath] else {
      throw FinderSftpError.notFound
    }
    return entry
  }

  func downloadFile(
    relativePath: String,
    to destinationURL: URL,
    isCancelled: @escaping () -> Bool
  ) throws {
    try Data("partial".utf8).write(to: destinationURL)
    if failDownloads {
      throw FinderSftpError.ioFailed
    }
    guard let data = contents[relativePath] else {
      throw FinderSftpError.notFound
    }
    try data.write(to: destinationURL)
  }

  func close() {}
}

private final class CapturingEnumerationObserver: NSObject, NSFileProviderEnumerationObserver {
  var items: [NSFileProviderItem] = []
  var error: Error?
  let onDone: () -> Void

  init(onDone: @escaping () -> Void) {
    self.onDone = onDone
  }

  func didEnumerate(_ updatedItems: [NSFileProviderItemProtocol]) {
    items.append(contentsOf: updatedItems)
  }

  func finishEnumerating(upTo nextPage: NSFileProviderPage?) {
    onDone()
  }

  func finishEnumeratingWithError(_ error: Error) {
    self.error = error
    onDone()
  }
}
