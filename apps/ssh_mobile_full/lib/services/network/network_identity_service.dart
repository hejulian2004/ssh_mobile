// Full App wrapper delegating Ed25519/X25519 identity persistence to
// KeyedNetworkIdentityService while preserving legacy secure-storage keys.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:network_native_service/network_native_service.dart';

export 'package:network_native_service/network_native_service.dart'
    show NetworkIdentityBundle;

/// Owns the Full App Network V2 Ed25519 and X25519 identity bundle using its
/// historical storage keys so existing installs never lose pairing identity.
class NetworkIdentityService {
  /// Creates a Full App identity service backed by [secureStorage].
  NetworkIdentityService({FlutterSecureStorage? secureStorage})
    : _delegate = KeyedNetworkIdentityService(
        bundleStorageKey: bundleStorageKey,
        legacyIdentitySeedKey: _legacyIdentitySeedKey,
        legacyX25519SeedKey: _legacyX25519SeedKey,
        secureStorage: secureStorage,
      );

  /// Primary merged secure-storage key retained for Full App compatibility.
  static const bundleStorageKey = 'network_identity_bundle_v2';
  static const _legacyIdentitySeedKey = 'network_quic_ed25519_seed_v1';
  static const _legacyX25519SeedKey = 'network_x25519_seed_v1';

  final KeyedNetworkIdentityService _delegate;

  /// Loads, migrates legacy split keys, or generates the identity bundle once.
  Future<NetworkIdentityBundle> loadOrCreate() => _delegate.loadOrCreate();
}
