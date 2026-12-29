// Flow Link isolated macOS single-keychain encrypted vault.
//
// Keeps every FlutterSecureStorage entry in `secure_vault.enc` encrypted with
// AES-256-GCM while storing only a single 256-bit master key in macOS
// Keychain under `flow_link_macos_vault_master_key_v1`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores all Flow Link secure-storage entries inside an AES-256-GCM file so
/// macOS Keychain is queried at most once per process launch.
final class MacosSingleKeychainVaultPlatform
    extends FlutterSecureStoragePlatform {
  /// Creates a vault backed by [delegate] or an optional native key lookup.
  MacosSingleKeychainVaultPlatform({
    required FlutterSecureStoragePlatform delegate,
    Future<Directory> Function()? supportDirectoryProvider,
    this._readMasterKey,
  }) : _keychain = delegate,
       _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory;

  /// Isolated macOS Keychain account holding Flow Link's sole master key.
  static const masterKeyAccount = 'flow_link_macos_vault_master_key_v1';
  static const _vaultFileName = 'secure_vault.enc';
  static const _macosKeychainOptions = <String, String>{
    'accountName': 'flow_link_secure_storage_service',
    'accessibility': 'unlocked',
    'synchronizable': 'false',
    'usesDataProtectionKeychain': 'false',
    'useSecureEnclave': 'false',
  };
  static const _channel = MethodChannel('flow_link/macos_vault_key');

  final FlutterSecureStoragePlatform _keychain;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<String?> Function()? _readMasterKey;
  final AesGcm _aesGcm = AesGcm.with256bits();

  Future<void> _queue = Future<void>.value();
  SecretKey? _masterKey;
  Map<String, String>? _entries;
  File? _vaultFile;

  /// Installs the single-keychain vault on macOS before any secret is read.
  static void installIfNeeded() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    final current = FlutterSecureStoragePlatform.instance;
    if (current is MacosSingleKeychainVaultPlatform) return;
    FlutterSecureStoragePlatform.instance = MacosSingleKeychainVaultPlatform(
      delegate: current,
      readMasterKey: _readNativeMasterKey,
    );
  }

  /// Performs one native Keychain lookup instead of plugin existence probing.
  static Future<String?> _readNativeMasterKey() =>
      _channel.invokeMethod<String>('readOrCreate');

  /// Serializes vault operations so read/modify/write cycles never overlap.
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

  /// Lazily loads and decrypts the vault snapshot into memory.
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

  /// Resolves and caches Flow Link's sole 256-bit Keychain master key.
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

  /// Locates `secure_vault.enc` inside Flow Link's Application Support folder.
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

  /// Atomically encrypts and replaces the backing vault snapshot on disk.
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

  /// Authenticates and decodes the persisted AES-256-GCM vault payload.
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

  /// Encrypts and persists [value] under [key] when it changes.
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

  /// Returns the decrypted value stored under [key], or `null` if absent.
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    return entries[key];
  });

  /// Returns whether [key] exists in the encrypted vault snapshot.
  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => _serialized(() async {
    final entries = await _ensureLoaded();
    return entries.containsKey(key);
  });

  /// Removes [key] from the vault snapshot and rewrites the file if present.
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

  /// Returns a shallow copy of every decrypted entry in the vault.
  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _serialized(() async {
        final entries = await _ensureLoaded();
        return Map<String, String>.from(entries);
      });

  /// Clears every entry from the vault snapshot and persists if non-empty.
  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _serialized(() async {
        final entries = await _ensureLoaded();
        if (entries.isEmpty) return;
        entries.clear();
        await _persist(entries);
      });
}
