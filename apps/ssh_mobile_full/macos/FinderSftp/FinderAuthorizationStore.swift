import Foundation
import Security

protocol FinderCredentialStore: AnyObject {
  func save(_ credential: FinderCredential, for domainId: String) throws
  func load(for domainId: String) throws -> FinderCredential?
  func delete(for domainId: String) throws
}

final class KeychainFinderCredentialStore: FinderCredentialStore {
  private let service: String
  private let accessGroup: String?

  init(
    service: String = "com.sshmobile.finder.sftp.credentials",
    accessGroup: String? = nil
  ) {
    self.service = service
    self.accessGroup = accessGroup
  }

  func save(_ credential: FinderCredential, for domainId: String) throws {
    let encoded = try JSONEncoder().encode(credential)
    var query = baseQuery(for: domainId)
    SecItemDelete(query as CFDictionary)
    query[kSecValueData as String] = encoded
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(query as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw FinderSftpError.ioFailed
    }
  }

  func load(for domainId: String) throws -> FinderCredential? {
    var query = baseQuery(for: domainId)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess, let data = item as? Data else {
      throw FinderSftpError.ioFailed
    }
    return try JSONDecoder().decode(FinderCredential.self, from: data)
  }

  func delete(for domainId: String) throws {
    let status = SecItemDelete(baseQuery(for: domainId) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw FinderSftpError.ioFailed
    }
  }

  private func baseQuery(for domainId: String) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: domainId,
    ]
    if let accessGroup = accessGroup, !accessGroup.isEmpty {
      query[kSecAttrAccessGroup as String] = accessGroup
    }
    return query
  }
}

final class FinderAuthorizationStore {
  private let lock = NSLock()
  private let storageURL: URL
  private let credentials: FinderCredentialStore
  private let files = FileManager.default

  init(directory: URL, credentials: FinderCredentialStore) {
    self.storageURL = directory.appendingPathComponent("finder_authorizations.json")
    self.credentials = credentials
  }

  static func defaultDirectory(appGroupIdentifier: String? = nil) -> URL {
    let files = FileManager.default
    if let group = appGroupIdentifier,
       let container = files.containerURL(forSecurityApplicationGroupIdentifier: group) {
      return container.appendingPathComponent("FinderSftp", isDirectory: true)
    }
    let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? files.temporaryDirectory
    return support.appendingPathComponent("SSHMobileFinderSftp", isDirectory: true)
  }

  func allActive() -> [FinderAuthorization] {
    lock.lock()
    defer { lock.unlock() }
    return loadAllLocked().values.filter { !$0.revoked }.sorted { $0.serverId < $1.serverId }
  }

  func authorization(forDomain domainId: String) -> FinderAuthorization? {
    lock.lock()
    defer { lock.unlock() }
    return loadAllLocked()[domainId]
  }

  func authorization(forServer serverId: String) -> FinderAuthorization? {
    lock.lock()
    defer { lock.unlock() }
    return loadAllLocked().values.first { $0.serverId == serverId && !$0.revoked }
  }

  func loadActiveCredentials(
    forDomain domainId: String
  ) throws -> (FinderAuthorization, FinderCredential) {
    lock.lock()
    let auth = loadAllLocked()[domainId]
    lock.unlock()
    guard let auth = auth, !auth.revoked else {
      throw FinderSftpError.revoked
    }
    guard let credential = try credentials.load(for: domainId) else {
      throw FinderSftpError.revoked
    }
    return (auth, credential)
  }

  /// Creates or replaces the single authorized root directory for a server.
  /// Returns the new authorization and any previous domain ID that was superseded.
  func authorize(
    serverId: String,
    displayName: String,
    host: String,
    port: Int,
    username: String,
    authMethod: FinderAuthMethod,
    rootPath: String,
    hostKeyAlgorithm: String,
    hostKeyFingerprint: String,
    credential: FinderCredential
  ) throws -> (authorization: FinderAuthorization, replacedDomainId: String?) {
    let cleanRoot = try FinderPathPolicy.normalizeRootPath(rootPath)
    let cleanFingerprint = hostKeyFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !serverId.isEmpty, !host.isEmpty, port > 0, port <= 65535, !username.isEmpty else {
      throw FinderSftpError.invalidRequest
    }
    guard !cleanFingerprint.isEmpty else {
      throw FinderSftpError.missingHostKey
    }
    switch authMethod {
    case .password:
      guard let password = credential.password, !password.isEmpty else {
        throw FinderSftpError.invalidRequest
      }
    case .ed25519:
      guard let key = credential.privateKey, !key.isEmpty else {
        throw FinderSftpError.invalidRequest
      }
    }

    lock.lock()
    defer { lock.unlock() }
    var records = loadAllLocked()
    let previous = records.values.first { $0.serverId == serverId }
    let nextVersion = (previous?.connectionVersion ?? 0) + 1
    if let previous = previous {
      var revokedPrev = previous
      revokedPrev.revoked = true
      records[previous.domainId] = revokedPrev
      try? credentials.delete(for: previous.domainId)
    }

    let domainId = "sftp-\(serverId)-v\(nextVersion)"
    let auth = FinderAuthorization(
      domainId: domainId,
      serverId: serverId,
      displayName: displayName.isEmpty ? host : displayName,
      host: host,
      port: port,
      username: username,
      authMethod: authMethod,
      rootPath: cleanRoot,
      connectionVersion: nextVersion,
      hostKeyAlgorithm: hostKeyAlgorithm,
      hostKeyFingerprint: cleanFingerprint,
      revoked: false
    )
    try credentials.save(credential, for: domainId)
    records[domainId] = auth
    try persistLocked(records)
    return (auth, previous?.domainId)
  }

  /// Immediately marks the domain revoked, removes its Keychain credential,
  /// and deletes the authorization record.
  @discardableResult
  func revoke(domainId: String) throws -> Bool {
    lock.lock()
    defer { lock.unlock() }
    var records = loadAllLocked()
    guard var existing = records[domainId] else {
      try? credentials.delete(for: domainId)
      return false
    }
    existing.revoked = true
    records[domainId] = existing
    try persistLocked(records)
    try? credentials.delete(for: domainId)
    records.removeValue(forKey: domainId)
    try persistLocked(records)
    return true
  }

  /// Revokes all active authorizations bound to `serverId` and returns their domain IDs.
  func revokeAll(forServer serverId: String) throws -> [String] {
    lock.lock()
    defer { lock.unlock() }
    var records = loadAllLocked()
    let matched = records.values.filter { $0.serverId == serverId }.map(\.domainId)
    for id in matched {
      if var record = records[id] {
        record.revoked = true
        records[id] = record
      }
      try? credentials.delete(for: id)
    }
    if !matched.isEmpty {
      try persistLocked(records)
      for id in matched {
        records.removeValue(forKey: id)
      }
      try persistLocked(records)
    }
    return matched
  }

  private func loadAllLocked() -> [String: FinderAuthorization] {
    guard let data = try? Data(contentsOf: storageURL),
          let decoded = try? JSONDecoder().decode([String: FinderAuthorization].self, from: data)
    else {
      return [:]
    }
    return decoded
  }

  private func persistLocked(_ records: [String: FinderAuthorization]) throws {
    let dir = storageURL.deletingLastPathComponent()
    if !files.fileExists(atPath: dir.path) {
      try files.createDirectory(
        at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let data = try JSONEncoder().encode(records)
    try data.write(to: storageURL, options: [.atomic])
    try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
  }
}
