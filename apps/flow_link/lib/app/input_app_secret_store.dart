// Secret-storage boundary allowing deterministic in-memory doubles in tests.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal key-value secure-storage contract used by the input-sharing app.
abstract interface class InputSecretStore {
  /// Reads the stored string for [key], or `null` when absent.
  Future<String?> read(String key);

  /// Persists [value] under [key].
  Future<void> write(String key, String value);

  /// Removes any value stored under [key].
  Future<void> delete(String key);
}

/// Platform implementation forwarding directly to [FlutterSecureStorage].
// coverage:ignore-start
final class FlutterInputSecretStore implements InputSecretStore {
  /// Creates a platform secret store avoiding macOS data-protection keychain
  /// entitlements unavailable to unsigned local builds.
  const FlutterInputSecretStore([
    this._storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  ]);

  final FlutterSecureStorage _storage;

  /// Reads [key] from platform secure storage.
  @override
  Future<String?> read(String key) => _storage.read(key: key);

  /// Writes [value] under [key] in platform secure storage.
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  /// Deletes [key] from platform secure storage.
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
// coverage:ignore-end
