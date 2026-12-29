// Parameterized Ed25519/X25519 identity bundle persistence stored in platform
// secure storage under caller-owned key names.

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// App-scoped Ed25519 and X25519 identity keys used by Network Protocol V2.
class NetworkIdentityBundle {
  /// Creates an immutable identity bundle containing 32-byte key seeds and
  /// corresponding public keys.
  const NetworkIdentityBundle({
    required this.ed25519PrivateSeed,
    required this.ed25519PublicKey,
    required this.x25519PrivateSeed,
    required this.x25519PublicKey,
  });

  /// Raw 32-byte Ed25519 private seed.
  final Uint8List ed25519PrivateSeed;

  /// Raw 32-byte Ed25519 public key.
  final Uint8List ed25519PublicKey;

  /// Raw 32-byte X25519 private seed.
  final Uint8List x25519PrivateSeed;

  /// Raw 32-byte X25519 public key.
  final Uint8List x25519PublicKey;
}

/// Loads, migrates, or creates a Network V2 identity bundle under explicit
/// secure-storage keys owned by the calling application.
class KeyedNetworkIdentityService {
  /// Creates an identity service persisted under [bundleStorageKey].
  ///
  /// When [legacyIdentitySeedKey] and [legacyX25519SeedKey] are supplied,
  /// existing split keys are migrated once into [bundleStorageKey] and then
  /// deleted on a best-effort basis.
  KeyedNetworkIdentityService({
    required this.bundleStorageKey,
    this.legacyIdentitySeedKey,
    this.legacyX25519SeedKey,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             mOptions: MacOsOptions(usesDataProtectionKeychain: false),
           );

  /// Primary single-entry secure-storage key storing both seeds as JSON.
  final String bundleStorageKey;

  /// Optional legacy Ed25519 seed key migrated on first read.
  final String? legacyIdentitySeedKey;

  /// Optional legacy X25519 seed key migrated on first read.
  final String? legacyX25519SeedKey;

  final FlutterSecureStorage _secureStorage;
  NetworkIdentityBundle? _cached;
  Future<NetworkIdentityBundle>? _loadFuture;

  /// Returns the cached identity bundle or loads/creates it single-flight.
  ///
  /// Failed reads or writes clear the in-flight slot so callers can retry.
  Future<NetworkIdentityBundle> loadOrCreate() async {
    final cached = _cached;
    if (cached != null) return cached;
    final inFlight = _loadFuture;
    if (inFlight != null) return inFlight;

    final future = _loadAndCreate();
    _loadFuture = future;
    // Clear only this generation so concurrent callers share the active load
    // while failed attempts remain retryable.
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

  /// Reads [bundleStorageKey], migrates optional legacy keys, or generates a
  /// fresh bundle in a background isolate.
  Future<NetworkIdentityBundle> _loadAndCreate() async {
    final storedBundle = await _secureStorage.read(key: bundleStorageKey);
    if (storedBundle != null) {
      final seeds = _decodeBundle(storedBundle);
      final material = await Isolate.run(() => _deriveIdentity(seeds));
      _cached = material;
      return material;
    }

    final legacySeeds = await _readLegacySeeds();
    final material = await Isolate.run(() => _deriveIdentity(legacySeeds));
    await _secureStorage.write(
      key: bundleStorageKey,
      value: _encodeBundle(
        ed25519Seed: material.ed25519PrivateSeed,
        x25519Seed: material.x25519PrivateSeed,
      ),
    );
    await _deleteLegacyKeys(legacySeeds);
    _cached = material;
    return material;
  }

  /// Reads optional legacy split keys when configured by the caller.
  Future<List<String?>> _readLegacySeeds() async {
    final edKey = legacyIdentitySeedKey;
    final xKey = legacyX25519SeedKey;
    if (edKey == null || xKey == null) return const <String?>[null, null];
    return Future.wait<String?>([
      _secureStorage.read(key: edKey),
      _secureStorage.read(key: xKey),
    ]);
  }

  /// Best-effort deletion of migrated legacy keys after the bundle is saved.
  Future<void> _deleteLegacyKeys(List<String?> legacySeeds) async {
    final edKey = legacyIdentitySeedKey;
    final xKey = legacyX25519SeedKey;
    if (edKey != null && legacySeeds[0] != null) {
      try {
        await _secureStorage.delete(key: edKey);
      } catch (_) {}
    }
    if (xKey != null && legacySeeds[1] != null) {
      try {
        await _secureStorage.delete(key: xKey);
      } catch (_) {}
    }
  }

  /// Serializes both 32-byte seeds into a compact JSON payload.
  static String _encodeBundle({
    required Uint8List ed25519Seed,
    required Uint8List x25519Seed,
  }) {
    return jsonEncode(<String, String>{
      'ed25519': base64UrlEncode(ed25519Seed).replaceAll('=', ''),
      'x25519': base64UrlEncode(x25519Seed).replaceAll('=', ''),
    });
  }

  /// Parses and validates a previously encoded identity bundle.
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

  /// Derives Ed25519 and X25519 key pairs from [storedSeeds] or fresh entropy.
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

    return NetworkIdentityBundle(
      ed25519PrivateSeed: Uint8List.fromList(ed25519Private),
      ed25519PublicKey: Uint8List.fromList(ed25519Public.bytes),
      x25519PrivateSeed: Uint8List.fromList(x25519Private),
      x25519PublicKey: Uint8List.fromList(x25519Public.bytes),
    );
  }

  /// Generates a new key pair when [stored] is null or restores from seed.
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

  /// Decodes a base64url-encoded 32-byte seed, rejecting invalid lengths.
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
