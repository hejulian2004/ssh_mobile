// Client support for macOS single keychain vault.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// macOS 单主密钥加密 Vault 适配层。
///
/// 在 macOS 上，将全应用的 `FlutterSecureStorage` 键值统一存放在应用沙盒内的
/// AES-256-GCM 加密文件 `secure_vault.enc` 中，仅把唯一的 256 位主密钥存入
/// macOS 钥匙串（`ssh_mobile_macos_vault_master_key_v1`）。
///
/// 效果：
/// 1. 无论应用内有多少条凭据、TLS 证书、网络身份或配对密钥，整个进程最多只触发
///    **1 次** macOS 钥匙串解锁弹窗；
/// 2. 避免 `flutter_secure_storage_darwin` 的 `delete` 探测 `synchronizable=true`
///    在无签名本地构建上触发 `-34018`。
final class MacosSingleKeychainVaultPlatform
    extends FlutterSecureStoragePlatform {
  MacosSingleKeychainVaultPlatform({
    required FlutterSecureStoragePlatform delegate,
    Future<Directory> Function()? supportDirectoryProvider,
    this._readMasterKey,
  }) : _keychain = delegate,
       _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory;

  static const masterKeyAccount = 'ssh_mobile_macos_vault_master_key_v1';
  static const _vaultFileName = 'secure_vault.enc';
  static const _macosKeychainOptions = <String, String>{
    'accountName': 'flutter_secure_storage_service',
    'accessibility': 'unlocked',
    'synchronizable': 'false',
    'usesDataProtectionKeychain': 'false',
    'useSecureEnclave': 'false',
  };

  final FlutterSecureStoragePlatform _keychain;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<String?> Function()? _readMasterKey;
  static const _channel = MethodChannel('ssh_mobile/macos_vault_key');
  final AesGcm _aesGcm = AesGcm.with256bits();

  Future<void> _queue = Future<void>.value();
  SecretKey? _masterKey;
  Map<String, String>? _entries;
  File? _vaultFile;

  /// 在 macOS 生产启动阶段安装单主密钥 Vault；非 macOS 或已安装时跳过。
  static void installIfNeeded() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    final current = FlutterSecureStoragePlatform.instance;
    if (current is MacosSingleKeychainVaultPlatform) return;
    FlutterSecureStoragePlatform.instance = MacosSingleKeychainVaultPlatform(
      delegate: current,
      readMasterKey: _readNativeMasterKey,
    );
  }

  /// One native lookup. The plugin's existence check queries the keychain twice.
  static Future<String?> _readNativeMasterKey() =>
      _channel.invokeMethod<String>('readOrCreate');

  /// Order vault operations to prevent overlapping updates.
  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _queue;
    final completer = Completer<void>();
    _queue = completer.future;
    return (() async {
      await previous;
      try {
        return await action();
      } finally {
        completer.complete();
      }
    })();
  }

  /// Load encrypted entries before serving a vault request.
  Future<Map<String, String>> _ensureLoaded() async {
    final existing = _entries;
    if (existing != null) return existing;

    final file = await _resolveVaultFile();
    if (!await file.exists()) {
      final fresh = <String, String>{};
      _entries = fresh;
      return fresh;
    }

    final raw = await file.readAsBytes();
    if (raw.isEmpty) {
      final fresh = <String, String>{};
      _entries = fresh;
      return fresh;
    }
    final masterKey = await _ensureMasterKey();
    final decoded = await _decryptEntries(raw, masterKey);
    _entries = decoded;
    return decoded;
  }

  /// Resolve the single Keychain key used by this vault.
  Future<SecretKey> _ensureMasterKey() async {
    final cached = _masterKey;
    if (cached != null) return cached;

    final stored = _readMasterKey == null
        ? await _keychain.read(
            key: masterKeyAccount,
            options: _macosKeychainOptions,
          )
        : await _readMasterKey();
    if (stored != null && stored.isNotEmpty) {
      final bytes = base64Url.decode(base64Url.normalize(stored));
      if (bytes.length != 32) {
        throw StateError('Stored macOS vault master key has invalid length.');
      }
      final key = SecretKey(bytes);
      _masterKey = key;
      return key;
    }

    if (_readMasterKey != null) {
      throw StateError('macOS vault master key is unavailable.');
    }
    final generated = await _aesGcm.newSecretKey();
    final keyBytes = await generated.extractBytes();
    final encoded = base64UrlEncode(keyBytes).replaceAll('=', '');
    await _keychain.write(
      key: masterKeyAccount,
      value: encoded,
      options: _macosKeychainOptions,
    );
    _masterKey = generated;
    return generated;
  }

  /// Locate the encrypted backing file in application storage.
  Future<File> _resolveVaultFile() async {
    final existing = _vaultFile;
    if (existing != null) return existing;
    final dir = await _supportDirectoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(dir.path, _vaultFileName));
    _vaultFile = file;
    return file;
  }

  /// Write the encrypted vault snapshot.
  Future<void> _persist(Map<String, String> entries) async {
    final masterKey = await _ensureMasterKey();
    final file = await _resolveVaultFile();
    final plaintext = utf8.encode(jsonEncode(entries));
    final nonce = _aesGcm.newNonce();
    final box = await _aesGcm.encrypt(
      plaintext,
      secretKey: masterKey,
      nonce: nonce,
    );
    final payload = Uint8List(
      box.nonce.length + box.cipherText.length + box.mac.bytes.length,
    );
    payload.setRange(0, box.nonce.length, box.nonce);
    payload.setRange(
      box.nonce.length,
      box.nonce.length + box.cipherText.length,
      box.cipherText,
    );
    payload.setRange(
      box.nonce.length + box.cipherText.length,
      payload.length,
      box.mac.bytes,
    );

    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(payload, flush: true);
    await tmp.rename(file.path);
  }

  /// Authenticate and decode the stored entries.
  Future<Map<String, String>> _decryptEntries(
    Uint8List payload,
    SecretKey masterKey,
  ) async {
    const nonceLength = 12;
    const macLength = 16;
    if (payload.length < nonceLength + macLength) {
      throw StateError('Encrypted macOS secure vault is corrupted.');
    }
    final nonce = payload.sublist(0, nonceLength);
    final macOffset = payload.length - macLength;
    final cipherText = payload.sublist(nonceLength, macOffset);
    final mac = Mac(payload.sublist(macOffset));
    final clearBytes = await _aesGcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: masterKey,
    );
    final decoded = jsonDecode(utf8.decode(clearBytes));
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Encrypted macOS secure vault payload is invalid.');
    }
    return <String, String>{
      for (final entry in decoded.entries)
        if (entry.value is String) entry.key: entry.value as String,
    };
  }

  /// Store an entry under its vault key.
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    if (entries[key] == value) return;
    entries[key] = value;
    await _persist(entries);
  });

  /// Read a single entry by key.
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    return entries[key];
  });

  /// Check whether the vault contains this key.
  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    return entries.containsKey(key);
  });

  /// Remove one entry without disturbing other keys.
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    if (!entries.containsKey(key)) return;
    entries.remove(key);
    await _persist(entries);
  });

  /// Read the current vault contents.
  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _serialized(() async {
        final entries = await _ensureLoaded();
        return Map<String, String>.from(entries);
      });

  /// Clear vault entries as one operation.
  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _serialized(() async {
        final entries = await _ensureLoaded();
        if (entries.isEmpty) return;
        entries.clear();
        await _persist(entries);
      });
}
