// Persists a desktop input-sharing authorization grant in secure storage with
// a non-secret presence hint so empty cold starts skip keychain unlocks.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores one serialized peer grant under caller-provided storage keys.
final class DesktopInputSharingGrantStore {
  /// Creates a grant store bound to [storageKey] and [presencePrefKey].
  const DesktopInputSharingGrantStore({
    this.storageKey = 'desktop_input_sharing_grant_v1',
    this.presencePrefKey = 'desktop_input_sharing.has_grant',
    this._storage = const FlutterSecureStorage(),
  });

  /// Secure-storage key holding the serialized grant payload.
  final String storageKey;

  /// Non-secret SharedPreferences key caching whether a grant is present.
  final String presencePrefKey;

  final FlutterSecureStorage _storage;

  /// Reads the saved grant, skipping secure storage when absence is cached.
  Future<String?> load() async {
    final prefs = await _readPreferences();
    if (prefs?.getBool(presencePrefKey) == false) return null;
    final value = await _storage.read(key: storageKey);
    if (value == null || value.isEmpty) {
      await _writePresenceHint(prefs, false);
    }
    return value;
  }

  /// Writes [value] to secure storage or clears it when `null`.
  Future<void> save(String? value) async {
    final prefs = await _readPreferences();
    if (value == null) {
      if (prefs?.getBool(presencePrefKey) == false) return;
      await _storage.delete(key: storageKey);
      await _writePresenceHint(prefs, false);
      return;
    }
    await _storage.write(key: storageKey, value: value);
    await _writePresenceHint(prefs, true);
  }

  /// Returns SharedPreferences when available, or `null` if unavailable.
  Future<SharedPreferences?> _readPreferences() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  /// Updates the best-effort presence hint without failing grant mutations.
  Future<void> _writePresenceHint(
    SharedPreferences? prefs,
    bool present,
  ) async {
    if (prefs == null) return;
    try {
      await prefs.setBool(presencePrefKey, present);
    } on Object {
      // Presence hint is best-effort; secure storage remains authoritative.
    }
  }
}
