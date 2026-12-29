// AES-256-GCM field protection for the standalone input-sharing app's
// `lan_share.db` metadata using an isolated secure-storage key.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:feature_lan_share/feature_lan_share.dart';

import 'input_app_keys.dart';
import 'input_app_secret_store.dart';

/// Encrypts and decrypts LAN metadata fields with an app-isolated AES-256-GCM key.
final class InputAppProtection implements LanShareDataProtectionPort {
  /// Creates field protection backed by [_secrets].
  InputAppProtection(this._secrets);

  /// Ciphertext prefix identifying payloads created by this app.
  static const prefix = 'flow-link-v1:';

  final InputSecretStore _secrets;
  final AesGcm _algorithm = AesGcm.with256bits();
  SecretKey? _cachedKey;

  /// Returns true when [value] carries Flow Link's ciphertext prefix.
  @override
  bool isEncrypted(String value) => value.startsWith(prefix);

  /// Encrypts [value] with AES-256-GCM under Flow Link's isolated key.
  @override
  Future<String> encryptString(String value) async {
    if (value.isEmpty) return '$prefix.';
    final box = await _algorithm.encryptString(value, secretKey: await _key());
    final payload = jsonEncode({
      'n': base64Encode(box.nonce),
      'm': base64Encode(box.mac.bytes),
      'c': base64Encode(box.cipherText),
    });
    return '$prefix${base64Encode(utf8.encode(payload))}';
  }

  /// Decrypts a prefixed payload, passing plaintext values through unchanged.
  @override
  Future<String> decryptString(String value) async {
    if (!isEncrypted(value)) return value;
    final body = value.substring(prefix.length);
    if (body == '.') return '';
    final decoded = jsonDecode(utf8.decode(base64Decode(body)));
    if (decoded is! Map) {
      throw StateError('Stored input app field is invalid.');
    }
    final box = SecretBox(
      base64Decode(decoded['c'] as String),
      nonce: base64Decode(decoded['n'] as String),
      mac: Mac(base64Decode(decoded['m'] as String)),
    );
    return _algorithm.decryptString(box, secretKey: await _key());
  }

  /// Loads or creates the 256-bit AES key in secure storage and caches it.
  Future<SecretKey> _key() async {
    final cached = _cachedKey;
    if (cached != null) return cached;
    final stored = await _secrets.read(InputAppKeys.dataProtection);
    if (stored != null && stored.isNotEmpty) {
      final bytes = base64Decode(stored);
      if (bytes.length != 32) {
        throw StateError('Stored input app protection key is invalid.');
      }
      final key = SecretKey(Uint8List.fromList(bytes));
      _cachedKey = key;
      return key;
    }
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    await _secrets.write(InputAppKeys.dataProtection, base64Encode(bytes));
    final key = SecretKey(bytes);
    _cachedKey = key;
    return key;
  }
}
