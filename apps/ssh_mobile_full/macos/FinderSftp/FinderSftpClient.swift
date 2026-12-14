import Darwin
import Foundation

protocol FinderSftpSession: AnyObject {
  func listDirectory(relativePath: String) throws -> [FinderSftpEntry]
  func statItem(relativePath: String) throws -> FinderSftpEntry
  func downloadFile(
    relativePath: String,
    to destinationURL: URL,
    isCancelled: @escaping () -> Bool
  ) throws
  func close()
}

protocol FinderSftpClientFactory: AnyObject {
  func openSession(
    authorization: FinderAuthorization,
    credential: FinderCredential
  ) throws -> FinderSftpSession
}

/// Native SFTP client backed by `libssh2` loaded dynamically from the app bundle
/// or system library path so builds succeed on hosts without Homebrew `libssh2`
/// while signed builds bundling `libssh2.dylib` execute full native SFTP.
final class Libssh2SftpClientFactory: FinderSftpClientFactory {
  private let librarySearchPaths: [String]

  init(librarySearchPaths: [String]? = nil) {
    if let custom = librarySearchPaths {
      self.librarySearchPaths = custom
    } else {
      var paths: [String] = []
      if let frameworks = Bundle.main.privateFrameworksPath {
        paths.append("\(frameworks)/libssh2.dylib")
        paths.append("\(frameworks)/libssh2.1.dylib")
      }
      paths.append(contentsOf: [
        "/opt/homebrew/opt/libssh2/lib/libssh2.dylib",
        "/usr/local/opt/libssh2/lib/libssh2.dylib",
        "libssh2.dylib",
      ])
      self.librarySearchPaths = paths
    }
  }

  func openSession(
    authorization: FinderAuthorization,
    credential: FinderCredential
  ) throws -> FinderSftpSession {
    let api = try Libssh2DynamicAPI.load(searchPaths: librarySearchPaths)
    return try Libssh2SftpSession(api: api, authorization: authorization, credential: credential)
  }
}

private struct Libssh2SftpAttributes {
  var flags: UInt
  var filesize: UInt64
  var uid: UInt
  var gid: UInt
  var permissions: UInt
  var atime: UInt
  var mtime: UInt
}

private final class Libssh2DynamicAPI {
  typealias InitFn = @convention(c) (Int32) -> Int32
  typealias SessionInitFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?
  ) -> UnsafeMutableRawPointer?
  typealias SessionSetBlockingFn = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
  typealias SessionSetTimeoutFn = @convention(c) (UnsafeMutableRawPointer?, Int) -> Void
  typealias SessionHandshakeFn = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Int32
  typealias SessionHostkeyFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int32>?
  ) -> UnsafePointer<CChar>?
  typealias UserauthPasswordFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UInt32,
    UnsafePointer<CChar>?, UInt32, UnsafeMutableRawPointer?
  ) -> Int32
  typealias UserauthPubkeyMemFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int,
    UnsafePointer<CChar>?, Int,
    UnsafePointer<CChar>?, Int,
    UnsafePointer<CChar>?
  ) -> Int32
  typealias SessionDisconnectFn = @convention(c) (
    UnsafeMutableRawPointer?, Int32, UnsafePointer<CChar>?, UnsafePointer<CChar>?
  ) -> Int32
  typealias SessionFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Int32
  typealias SftpInitFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
  typealias SftpShutdownFn = @convention(c) (UnsafeMutableRawPointer?) -> Int32
  typealias SftpOpenExFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UInt32, UInt, Int, Int32
  ) -> UnsafeMutableRawPointer?
  typealias SftpReaddirExFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<CChar>?, Int,
    UnsafeMutablePointer<CChar>?, Int, UnsafeMutableRawPointer?
  ) -> Int32
  typealias SftpStatExFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UInt32, Int32,
    UnsafeMutableRawPointer?
  ) -> Int32
  typealias SftpReadFn = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<CChar>?, Int
  ) -> Int
  typealias SftpCloseHandleFn = @convention(c) (UnsafeMutableRawPointer?) -> Int32

  let handle: UnsafeMutableRawPointer
  let libInit: InitFn
  let sessionInitEx: SessionInitFn
  let sessionSetBlocking: SessionSetBlockingFn
  let sessionSetTimeout: SessionSetTimeoutFn
  let sessionHandshake: SessionHandshakeFn
  let sessionHostkey: SessionHostkeyFn
  let userauthPasswordEx: UserauthPasswordFn
  let userauthPubkeyFromMemory: UserauthPubkeyMemFn
  let sessionDisconnectEx: SessionDisconnectFn
  let sessionFree: SessionFreeFn
  let sftpInit: SftpInitFn
  let sftpShutdown: SftpShutdownFn
  let sftpOpenEx: SftpOpenExFn
  let sftpReaddirEx: SftpReaddirExFn
  let sftpStatEx: SftpStatExFn
  let sftpRead: SftpReadFn
  let sftpCloseHandle: SftpCloseHandleFn

  static func load(searchPaths: [String]) throws -> Libssh2DynamicAPI {
    for path in searchPaths {
      if let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) {
        if let api = try? Libssh2DynamicAPI(handle: handle) {
          _ = api.libInit(0)
          return api
        }
        dlclose(handle)
      }
    }
    throw FinderSftpError.libssh2Unavailable
  }

  private init(handle: UnsafeMutableRawPointer) throws {
    self.handle = handle
    func sym<T>(_ name: String) throws -> T {
      guard let ptr = dlsym(handle, name) else {
        throw FinderSftpError.libssh2Unavailable
      }
      return unsafeBitCast(ptr, to: T.self)
    }
    libInit = try sym("libssh2_init")
    sessionInitEx = try sym("libssh2_session_init_ex")
    sessionSetBlocking = try sym("libssh2_session_set_blocking")
    sessionSetTimeout = try sym("libssh2_session_set_timeout")
    sessionHandshake = try sym("libssh2_session_handshake")
    sessionHostkey = try sym("libssh2_session_hostkey")
    userauthPasswordEx = try sym("libssh2_userauth_password_ex")
    userauthPubkeyFromMemory = try sym("libssh2_userauth_publickey_frommemory")
    sessionDisconnectEx = try sym("libssh2_session_disconnect_ex")
    sessionFree = try sym("libssh2_session_free")
    sftpInit = try sym("libssh2_sftp_init")
    sftpShutdown = try sym("libssh2_sftp_shutdown")
    sftpOpenEx = try sym("libssh2_sftp_open_ex")
    sftpReaddirEx = try sym("libssh2_sftp_readdir_ex")
    sftpStatEx = try sym("libssh2_sftp_stat_ex")
    sftpRead = try sym("libssh2_sftp_read")
    sftpCloseHandle = try sym("libssh2_sftp_close_handle")
  }
}

private final class Libssh2SftpSession: FinderSftpSession {
  private static let fxfRead: UInt = 0x00000001
  private static let openFile: Int32 = 0
  private static let openDir: Int32 = 1
  private static let lstatCmd: Int32 = 1
  private static let modeMask: UInt = 0o170000
  private static let modeDir: UInt = 0o040000
  private static let modeLink: UInt = 0o120000

  private let api: Libssh2DynamicAPI
  private let rootPath: String
  private var sock: Int32 = -1
  private var session: UnsafeMutableRawPointer?
  private var sftp: UnsafeMutableRawPointer?

  init(
    api: Libssh2DynamicAPI,
    authorization: FinderAuthorization,
    credential: FinderCredential
  ) throws {
    self.api = api
    self.rootPath = try FinderPathPolicy.normalizeRootPath(authorization.rootPath)
    do {
      sock = try Self.connectTCP(host: authorization.host, port: authorization.port)
      guard let sess = api.sessionInitEx(nil, nil, nil, nil) else {
        throw FinderSftpError.connectionFailed
      }
      session = sess
      api.sessionSetBlocking(sess, 1)
      api.sessionSetTimeout(sess, 15_000)
      guard api.sessionHandshake(sess, sock) == 0 else {
        throw FinderSftpError.connectionFailed
      }
      try verifyHostKey(sess: sess, expected: authorization.hostKeyFingerprint)
      try authenticate(sess: sess, authorization: authorization, credential: credential)
      guard let sftpHandle = api.sftpInit(sess) else {
        throw FinderSftpError.connectionFailed
      }
      sftp = sftpHandle
    } catch {
      close()
      throw error
    }
  }

  deinit {
    close()
  }

  func listDirectory(relativePath: String) throws -> [FinderSftpEntry] {
    guard let sftp = sftp else { throw FinderSftpError.connectionFailed }
    let remote = try FinderPathPolicy.resolveRemotePath(
      rootPath: rootPath, relativePath: relativePath)
    let dirHandle: UnsafeMutableRawPointer? = remote.withCString { cPath in
      api.sftpOpenEx(sftp, cPath, UInt32(strlen(cPath)), 0, 0, Self.openDir)
    }
    guard let handle = dirHandle else { throw FinderSftpError.notFound }
    defer { _ = api.sftpCloseHandle(handle) }

    var entries: [FinderSftpEntry] = []
    var nameBuf = [CChar](repeating: 0, count: 1024)
    var attrs = Libssh2SftpAttributes(
      flags: 0, filesize: 0, uid: 0, gid: 0, permissions: 0, atime: 0, mtime: 0)
    while true {
      let rc: Int32 = withUnsafeMutableBytes(of: &attrs) { rawAttrs in
        api.sftpReaddirEx(handle, &nameBuf, nameBuf.count, nil, 0, rawAttrs.baseAddress)
      }
      if rc <= 0 { break }
      let name = String(cString: nameBuf)
      if name == "." || name == ".." { continue }
      let fileType = attrs.permissions & Self.modeMask
      if fileType == Self.modeLink { continue }
      guard let childPath = try? FinderPathPolicy.childRelativePath(
        parent: relativePath, name: name)
      else { continue }
      entries.append(
        FinderSftpEntry(
          relativePath: childPath,
          name: name,
          isDirectory: fileType == Self.modeDir,
          isSymlink: false,
          size: Int64(bitPattern: attrs.filesize),
          modifiedAt: attrs.mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(attrs.mtime)) : nil
        )
      )
    }
    return entries
  }

  func statItem(relativePath: String) throws -> FinderSftpEntry {
    guard let sftp = sftp else { throw FinderSftpError.connectionFailed }
    let remote = try FinderPathPolicy.resolveRemotePath(
      rootPath: rootPath, relativePath: relativePath)
    var attrs = Libssh2SftpAttributes(
      flags: 0, filesize: 0, uid: 0, gid: 0, permissions: 0, atime: 0, mtime: 0)
    let rc: Int32 = remote.withCString { cPath in
      withUnsafeMutableBytes(of: &attrs) { rawAttrs in
        api.sftpStatEx(sftp, cPath, UInt32(strlen(cPath)), Self.lstatCmd, rawAttrs.baseAddress)
      }
    }
    guard rc == 0 else { throw FinderSftpError.notFound }
    let fileType = attrs.permissions & Self.modeMask
    if fileType == Self.modeLink {
      throw FinderSftpError.symlinkNotSupported
    }
    let name = relativePath.isEmpty
      ? URL(fileURLWithPath: rootPath).lastPathComponent
      : URL(fileURLWithPath: relativePath).lastPathComponent
    return FinderSftpEntry(
      relativePath: relativePath,
      name: name.isEmpty ? "/" : name,
      isDirectory: fileType == Self.modeDir,
      isSymlink: false,
      size: Int64(bitPattern: attrs.filesize),
      modifiedAt: attrs.mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(attrs.mtime)) : nil
    )
  }

  func downloadFile(
    relativePath: String,
    to destinationURL: URL,
    isCancelled: @escaping () -> Bool
  ) throws {
    guard let sftp = sftp else { throw FinderSftpError.connectionFailed }
    let remote = try FinderPathPolicy.resolveRemotePath(
      rootPath: rootPath, relativePath: relativePath)
    let entry = try statItem(relativePath: relativePath)
    if entry.isDirectory || entry.isSymlink {
      throw FinderSftpError.invalidRequest
    }
    let fileHandle: UnsafeMutableRawPointer? = remote.withCString { cPath in
      api.sftpOpenEx(sftp, cPath, UInt32(strlen(cPath)), Self.fxfRead, 0, Self.openFile)
    }
    guard let handle = fileHandle else { throw FinderSftpError.notFound }
    defer { _ = api.sftpCloseHandle(handle) }

    guard FileManager.default.createFile(
      atPath: destinationURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw FinderSftpError.ioFailed }
    let output = try FileHandle(forWritingTo: destinationURL)
    defer { try? output.close() }

    var buffer = [CChar](repeating: 0, count: 64 * 1024)
    while true {
      if isCancelled() {
        throw CocoaError(.userCancelled)
      }
      let count = api.sftpRead(handle, &buffer, buffer.count)
      if count == 0 { break }
      if count < 0 { throw FinderSftpError.ioFailed }
      let data = Data(bytes: buffer, count: count)
      try output.write(contentsOf: data)
    }
  }

  func close() {
    if let sftpHandle = sftp {
      _ = api.sftpShutdown(sftpHandle)
      sftp = nil
    }
    if let sess = session {
      _ = "closing".withCString { msg in
        "".withCString { lang in
          api.sessionDisconnectEx(sess, 11, msg, lang)
        }
      }
      _ = api.sessionFree(sess)
      session = nil
    }
    if sock >= 0 {
      Darwin.close(sock)
      sock = -1
    }
  }

  private func verifyHostKey(sess: UnsafeMutableRawPointer, expected: String) throws {
    var length = 0
    var keyType: Int32 = 0
    guard let rawKey = api.sessionHostkey(sess, &length, &keyType), length > 0 else {
      throw FinderSftpError.hostKeyMismatch
    }
    let data = Data(bytes: rawKey, count: length)
    try FinderHostKeyVerifier.verify(hostKeyBytes: data, expectedFingerprint: expected)
  }

  private func authenticate(
    sess: UnsafeMutableRawPointer,
    authorization: FinderAuthorization,
    credential: FinderCredential
  ) throws {
    let rc: Int32
    switch authorization.authMethod {
    case .password:
      guard let password = credential.password else {
        throw FinderSftpError.authenticationFailed
      }
      rc = authorization.username.withCString { userPtr in
        password.withCString { passPtr in
          api.userauthPasswordEx(
            sess, userPtr, UInt32(strlen(userPtr)), passPtr, UInt32(strlen(passPtr)), nil)
        }
      }
    case .ed25519:
      guard let key = credential.privateKey else {
        throw FinderSftpError.authenticationFailed
      }
      rc = authorization.username.withCString { userPtr in
        key.withCString { keyPtr in
          api.userauthPubkeyFromMemory(
            sess, userPtr, strlen(userPtr), nil, 0, keyPtr, strlen(keyPtr), nil)
        }
      }
    }
    guard rc == 0 else {
      throw FinderSftpError.authenticationFailed
    }
  }

  private static func connectTCP(host: String, port: Int) throws -> Int32 {
    var hints = addrinfo(
      ai_flags: 0,
      ai_family: AF_UNSPEC,
      ai_socktype: SOCK_STREAM,
      ai_protocol: IPPROTO_TCP,
      ai_addrlen: 0,
      ai_canonname: nil,
      ai_addr: nil,
      ai_next: nil
    )
    var info: UnsafeMutablePointer<addrinfo>?
    let status = getaddrinfo(host, String(port), &hints, &info)
    guard status == 0, let first = info else {
      throw FinderSftpError.connectionFailed
    }
    defer { freeaddrinfo(first) }
    var current: UnsafeMutablePointer<addrinfo>? = first
    while let addr = current {
      let fd = Darwin.socket(addr.pointee.ai_family, addr.pointee.ai_socktype, addr.pointee.ai_protocol)
      if fd >= 0 {
        if Darwin.connect(fd, addr.pointee.ai_addr, addr.pointee.ai_addrlen) == 0 {
          return fd
        }
        Darwin.close(fd)
      }
      current = addr.pointee.ai_next
    }
    throw FinderSftpError.connectionFailed
  }
}
