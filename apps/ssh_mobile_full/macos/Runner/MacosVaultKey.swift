// Native macOS keychain bridge for the single vault master key.
import FlutterMacOS
import Foundation
import Security

/// Reads or creates the one vault master key, preferring the Data Protection
/// Keychain (zero ACL prompts on signed builds) and falling back to the legacy
/// file-based keychain when entitlements are absent (-34018).
enum MacosVaultKey {
  static let channelName = "ssh_mobile/macos_vault_key"
  private static let account = "ssh_mobile_macos_vault_master_key_v1"
  private static let service = "flutter_secure_storage_service"

  /// Registers the method channel handler for `ssh_mobile/macos_vault_key`.
  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "readOrCreate" else {
          result(FlutterMethodNotImplemented)
          return
        }
        switch readOrCreate() {
        case let .value(value):
          result(value)
        case let .failed(status):
          result(
            FlutterError(
              code: "keychain",
              message: "Vault master key lookup failed",
              details: status
            )
          )
        }
      }
  }

  private enum Lookup {
    case value(String)
    case failed(OSStatus)
  }

  /// Prefers Data Protection Keychain; migrates a legacy key once if present;
  /// falls back to the legacy keychain only when entitlements are missing.
  private static func readOrCreate() -> Lookup {
    switch findDataProtection() {
    case let .value(value):
      return .value(value)
    case let .failed(status) where status == errSecMissingEntitlement:
      return readOrCreateLegacy()
    case let .failed(status) where status != errSecItemNotFound:
      return .failed(status)
    case .failed:
      switch findLegacy() {
      case let .value(legacy):
        let added = SecItemAdd(
          addQuery(legacy, dataProtection: true) as CFDictionary,
          nil
        )
        // Non-sandboxed signed builds without a keychain-access-groups
        // entitlement return errSecItemNotFound on lookup and -34018 on add.
        if added == errSecMissingEntitlement {
          return .value(legacy)
        }
        guard added == errSecSuccess || added == errSecDuplicateItem else {
          return .failed(added)
        }
        return .value(legacy)
      case let .failed(status) where status != errSecItemNotFound:
        return .failed(status)
      case .failed:
        guard case let .value(encoded) = generateEncodedKey() else {
          return .failed(errSecAllocate)
        }
        let added = SecItemAdd(
          addQuery(encoded, dataProtection: true) as CFDictionary,
          nil
        )
        if added == errSecSuccess { return .value(encoded) }
        if added == errSecDuplicateItem { return findDataProtection() }
        if added == errSecMissingEntitlement { return readOrCreateLegacy() }
        return .failed(added)
      }
    }
  }

  /// Single lookup in the legacy file-based keychain for unsigned local builds.
  private static func readOrCreateLegacy() -> Lookup {
    switch findLegacy() {
    case let .value(value):
      return .value(value)
    case let .failed(status) where status != errSecItemNotFound:
      return .failed(status)
    case .failed:
      guard case let .value(encoded) = generateEncodedKey() else {
        return .failed(errSecAllocate)
      }
      let added = SecItemAdd(
        addQuery(encoded, dataProtection: false) as CFDictionary,
        nil
      )
      if added == errSecSuccess { return .value(encoded) }
      if added == errSecDuplicateItem { return findLegacy() }
      return .failed(added)
    }
  }

  /// Reads the master key from the macOS Data Protection Keychain.
  private static func findDataProtection() -> Lookup {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrAccount: account,
      kSecAttrService: service,
      kSecUseDataProtectionKeychain: true,
      kSecReturnData: true,
      kSecMatchLimit: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess else { return .failed(status) }
    guard let data = item as? Data,
      let value = String(data: data, encoding: .utf8),
      !value.isEmpty
    else {
      return .failed(errSecDecode)
    }
    return .value(value)
  }

  /// Reads the master key from the legacy login keychain in a single call.
  private static func findLegacy() -> Lookup {
    let found = service.withCString { serviceBytes in
      account.withCString { accountBytes in
        var length: UInt32 = 0
        var buffer: UnsafeMutableRawPointer?
        let status = SecKeychainFindGenericPassword(
          nil,
          UInt32(strlen(serviceBytes)),
          serviceBytes,
          UInt32(strlen(accountBytes)),
          accountBytes,
          &length,
          &buffer,
          nil
        )
        return (status, length, buffer)
      }
    }
    defer {
      if found.2 != nil { SecKeychainItemFreeContent(nil, found.2) }
    }
    guard found.0 == errSecSuccess, let buffer = found.2, found.1 > 0 else {
      return .failed(found.0)
    }
    let data = Data(bytes: buffer, count: Int(found.1))
    guard let value = String(data: data, encoding: .utf8), !value.isEmpty else {
      return .failed(errSecDecode)
    }
    return .value(value)
  }

  /// Generates a 256-bit random master key encoded as unpadded base64url.
  private static func generateEncodedKey() -> Lookup {
    var bytes = [UInt8](repeating: 0, count: 32)
    let random = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    guard random == errSecSuccess else { return .failed(random) }
    let encoded = Data(bytes)
      .base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    return .value(encoded)
  }

  /// Builds the SecItemAdd query for either Data Protection or legacy keychain.
  private static func addQuery(_ value: String, dataProtection: Bool) -> [CFString: Any] {
    var query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrAccount: account,
      kSecAttrService: service,
      kSecValueData: Data(value.utf8),
      kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked,
    ]
    if dataProtection {
      query[kSecUseDataProtectionKeychain] = true
    }
    return query
  }
}
