import CryptoKit
import Foundation

enum FinderSftpError: String, Error, Equatable {
  case unavailable = "UNAVAILABLE"
  case invalidRequest = "INVALID_REQUEST"
  case unsupportedConnection = "UNSUPPORTED_CONNECTION"
  case missingHostKey = "MISSING_HOST_KEY"
  case hostKeyMismatch = "HOST_KEY_MISMATCH"
  case authenticationFailed = "AUTH_FAILED"
  case pathOutsideRoot = "PATH_OUTSIDE_ROOT"
  case symlinkNotSupported = "SYMLINK_NOT_SUPPORTED"
  case revoked = "REVOKED"
  case readOnly = "READ_ONLY"
  case notFound = "NOT_FOUND"
  case connectionFailed = "CONNECTION_FAILED"
  case ioFailed = "IO_FAILED"
  case libssh2Unavailable = "LIBSSH2_UNAVAILABLE"
}

enum FinderAuthMethod: String, Codable, Equatable {
  case password
  case ed25519
}

struct FinderAuthorization: Codable, Equatable {
  let domainId: String
  let serverId: String
  let displayName: String
  let host: String
  let port: Int
  let username: String
  let authMethod: FinderAuthMethod
  let rootPath: String
  let connectionVersion: Int
  let hostKeyAlgorithm: String
  let hostKeyFingerprint: String
  var revoked: Bool
}

struct FinderCredential: Codable, Equatable {
  let password: String?
  let privateKey: String?
}

struct FinderSftpEntry: Equatable {
  let relativePath: String
  let name: String
  let isDirectory: Bool
  let isSymlink: Bool
  let size: Int64
  let modifiedAt: Date?
}

enum FinderPathPolicy {
  /// Validates and normalizes an authorized remote root directory path.
  static func normalizeRootPath(_ raw: String) throws -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains("\0"), trimmed.hasPrefix("/") else {
      throw FinderSftpError.invalidRequest
    }
    let parts = trimmed.split(separator: "/", omittingEmptySubsequences: true)
    for part in parts {
      if part == "." || part == ".." {
        throw FinderSftpError.pathOutsideRoot
      }
    }
    if parts.isEmpty {
      return "/"
    }
    return "/" + parts.joined(separator: "/")
  }

  /// Resolves a relative item identifier strictly inside `rootPath`.
  /// Empty string represents the authorized root directory itself.
  static func resolveRemotePath(rootPath: String, relativePath: String) throws -> String {
    let cleanRoot = try normalizeRootPath(rootPath)
    if relativePath.isEmpty {
      return cleanRoot
    }
    guard !relativePath.contains("\0"), !relativePath.hasPrefix("/") else {
      throw FinderSftpError.pathOutsideRoot
    }
    let segments = relativePath.split(separator: "/", omittingEmptySubsequences: false)
    for segment in segments {
      if segment.isEmpty || segment == "." || segment == ".." {
        throw FinderSftpError.pathOutsideRoot
      }
    }
    let joined = segments.joined(separator: "/")
    return cleanRoot == "/" ? "/\(joined)" : "\(cleanRoot)/\(joined)"
  }

  /// Computes a child relative path from parent relative path and entry name.
  static func childRelativePath(parent: String, name: String) throws -> String {
    guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
      throw FinderSftpError.pathOutsideRoot
    }
    return parent.isEmpty ? name : "\(parent)/\(name)"
  }
}

enum FinderHostKeyVerifier {
  /// Computes the canonical `SHA256:<base64-no-padding>` host key fingerprint
  /// and compares it with the stored expected fingerprint.
  static func sha256Fingerprint(for hostKeyBytes: Data) -> String {
    let digest = SHA256.hash(data: hostKeyBytes)
    let encoded = Data(digest).base64EncodedString().replacingOccurrences(of: "=", with: "")
    return "SHA256:\(encoded)"
  }

  static func verify(hostKeyBytes: Data, expectedFingerprint: String) throws {
    let normalizedExpected = expectedFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedExpected.isEmpty else {
      throw FinderSftpError.missingHostKey
    }
    let actual = sha256Fingerprint(for: hostKeyBytes)
    if actual != normalizedExpected {
      throw FinderSftpError.hostKeyMismatch
    }
  }
}
