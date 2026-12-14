import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class NetworkIdentityBundle {
  const NetworkIdentityBundle({
    required this.ed25519PrivateSeed,
    required this.ed25519PublicKey,
    required this.x25519PrivateSeed,
    required this.x25519PublicKey,
  });

  final Uint8List ed25519PrivateSeed;
  final Uint8List ed25519PublicKey;
  final Uint8List x25519PrivateSeed;
  final Uint8List x25519PublicKey;
}

/// Owns the App Scope Network V2 Ed25519 and X25519 identity bundle.
///
/// Relay signing credentials remain a separate control-plane concern; this
/// service is the only owner of the native data-plane identity material.
class NetworkIdentityService {
  NetworkIdentityService({FlutterSecureStorage? secureStorage})
    : _secureStorage =
          secureStorage ??
          const FlutterSecureStorage(
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  /// 合并后的单条安全存储键名，减少 macOS Keychain 多次访问弹窗与启动 I/O。
  static const bundleStorageKey = 'network_identity_bundle_v2';
  static const _legacyIdentitySeedKey = 'network_quic_ed25519_seed_v1';
  static const _legacyX25519SeedKey = 'network_x25519_seed_v1';
  final FlutterSecureStorage _secureStorage;
  NetworkIdentityBundle? _cached;
  Future<NetworkIdentityBundle>? _loadFuture;

  Future<NetworkIdentityBundle> loadOrCreate() async {
    final cached = _cached;
    if (cached != null) return cached;
    final inFlight = _loadFuture;
    if (inFlight != null) return inFlight;

    final future = _loadAndCreate();
    _loadFuture = future;
    // Clear only this generation. A failed read/write must be retryable, while
    // concurrent callers continue sharing the same in-flight operation.
    unawaited(
      future.then<void>(
        (_) {
          if (identical(_loadFuture, future)) _loadFuture = null;
        },
        onError: (Object _, StackTrace _) {
          if (identical(_loadFuture, future)) _loadFuture = null;
        },
      ),
    );
    return future;
  }

  Future<NetworkIdentityBundle> _loadAndCreate() async {
    // 优先只读取单条合并后的 bundle 键，避免在 macOS Legacy Keychain 上触发多次密码弹窗。
    final storedBundle = await _secureStorage.read(key: bundleStorageKey);
    if (storedBundle != null) {
      final seeds = _decodeBundle(storedBundle);
      final material = await Isolate.run(() => _deriveIdentity(seeds));
      _cached = material;
      return material;
    }

    // 兼容迁移旧版双键存储；迁移写入单键后清理旧键。
    final legacySeeds = await Future.wait<String?>([
      _secureStorage.read(key: _legacyIdentitySeedKey),
      _secureStorage.read(key: _legacyX25519SeedKey),
    ]);
    final material = await Isolate.run(() => _deriveIdentity(legacySeeds));
    await _secureStorage.write(
      key: bundleStorageKey,
      value: _encodeBundle(
        ed25519Seed: material.ed25519PrivateSeed,
        x25519Seed: material.x25519PrivateSeed,
      ),
    );
    if (legacySeeds[0] != null) {
      try {
        await _secureStorage.delete(key: _legacyIdentitySeedKey);
      } catch (_) {}
    }
    if (legacySeeds[1] != null) {
      try {
        await _secureStorage.delete(key: _legacyX25519SeedKey);
      } catch (_) {}
    }
    _cached = material;
    return material;
  }

  /// Serialize the network identity for secure storage.
  static String _encodeBundle({
    required Uint8List ed25519Seed,
    required Uint8List x25519Seed,
  }) {
    return jsonEncode(<String, String>{
      'ed25519': base64UrlEncode(ed25519Seed).replaceAll('=', ''),
      'x25519': base64UrlEncode(x25519Seed).replaceAll('=', ''),
    });
  }

  /// Restore a network identity from its stored representation.
  static List<String?> _decodeBundle(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw StateError('Stored Network identity bundle is invalid.');
      }
      final ed = decoded['ed25519'];
      final x = decoded['x25519'];
      if (ed is! String || x is! String || ed.isEmpty || x.isEmpty) {
        throw StateError('Stored Network identity bundle is invalid.');
      }
      return <String?>[ed, x];
    } on FormatException {
      throw StateError('Stored Network identity bundle is invalid.');
    }
  }

  static Future<NetworkIdentityBundle> _deriveIdentity(
    List<String?> storedSeeds,
  ) async {
    final ed25519 = Ed25519();
    final ed25519Pair = await _loadOrCreateKeyPair(
      newKeyPair: ed25519.newKeyPair,
      newKeyPairFromSeed: ed25519.newKeyPairFromSeed,
      description: 'QUIC Ed25519',
      stored: storedSeeds[0],
    );
    final ed25519Private = await ed25519Pair.extractPrivateKeyBytes();
    final ed25519Public = await ed25519Pair.extractPublicKey();

    final x25519 = X25519();
    final x25519Pair = await _loadOrCreateKeyPair(
      newKeyPair: x25519.newKeyPair,
      newKeyPairFromSeed: x25519.newKeyPairFromSeed,
      description: 'Network X25519',
      stored: storedSeeds[1],
    );
    final x25519Private = await x25519Pair.extractPrivateKeyBytes();
    final x25519Public = await x25519Pair.extractPublicKey();

    if (ed25519Private.length != 32 || ed25519Public.bytes.length != 32) {
      throw StateError('Generated QUIC Ed25519 identity is invalid.');
    }
    if (x25519Private.length != 32 || x25519Public.bytes.length != 32) {
      throw StateError('Generated Network X25519 identity is invalid.');
    }

    final material = NetworkIdentityBundle(
      ed25519PrivateSeed: Uint8List.fromList(ed25519Private),
      ed25519PublicKey: Uint8List.fromList(ed25519Public.bytes),
      x25519PrivateSeed: Uint8List.fromList(x25519Private),
      x25519PublicKey: Uint8List.fromList(x25519Public.bytes),
    );
    return material;
  }

  static Future<SimpleKeyPair> _loadOrCreateKeyPair({
    required Future<SimpleKeyPair> Function() newKeyPair,
    required Future<SimpleKeyPair> Function(List<int>) newKeyPairFromSeed,
    required String description,
    required String? stored,
  }) async {
    if (stored == null) {
      final pair = await newKeyPair();
      final seed = await pair.extractPrivateKeyBytes();
      if (seed.length != 32) {
        throw StateError('Generated $description identity seed is invalid.');
      }
      return pair;
    }

    final seed = _decodeSeed(stored, description);
    return newKeyPairFromSeed(seed);
  }

  static Uint8List _decodeSeed(String encoded, String description) {
    try {
      final seed = base64Url.decode(base64Url.normalize(encoded));
      if (seed.length != 32) {
        throw StateError('Stored $description identity seed is invalid.');
      }
      return Uint8List.fromList(seed);
    } on FormatException {
      throw StateError('Stored $description identity seed is invalid.');
    }
  }
}
