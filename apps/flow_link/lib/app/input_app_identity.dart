// App-owned Network V2 Ed25519/X25519 identity backed by isolated storage keys.

import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:network_native_service/network_native_service.dart';

import 'input_app_keys.dart';

/// Adapts [KeyedNetworkIdentityService] to [LanShareNetworkIdentityPort] using
/// storage keys disjoint from the Full App.
final class InputAppIdentity implements LanShareNetworkIdentityPort {
  /// Creates an identity owner persisted under [InputAppKeys.identityBundle].
  InputAppIdentity({FlutterSecureStorage? secureStorage})
    : _service = KeyedNetworkIdentityService(
        bundleStorageKey: InputAppKeys.identityBundle,
        secureStorage: secureStorage,
      );

  final KeyedNetworkIdentityService _service;

  /// Loads or creates the raw Ed25519/X25519 bundle for native runtime config.
  Future<NetworkIdentityBundle> loadBundle() => _service.loadOrCreate();

  /// Returns the LAN Share view of Flow Link's persisted Ed25519/X25519 keys.
  @override
  Future<LanShareNetworkIdentityMaterial> loadOrCreate() async {
    final material = await loadBundle();
    return LanShareNetworkIdentityMaterial(
      privateSeed: material.ed25519PrivateSeed,
      publicKey: material.ed25519PublicKey,
      x25519PrivateSeed: material.x25519PrivateSeed,
      x25519PublicKey: material.x25519PublicKey,
    );
  }
}
