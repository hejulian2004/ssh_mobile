import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

/// Bridges the App's Android AES-GCM accelerator to the portable envelope.
final class AndroidBinaryCipher {
  const AndroidBinaryCipher();

  static const _channel = MethodChannel('ssh_mobile/binary_data_cipher');
  static const maxBytes = 32 * 1024 * 1024;
  static const tagBytes = 16;
  static const nonceBytes = 12;

  /// Returns null when the current engine has no accelerator.
  Future<SecretBox?> seal(Uint8List bytes, SecretKey key) async {
    try {
      final sealed = await _channel.invokeMapMethod<String, Uint8List>('seal', {
        'key': _asBytes(await key.extractBytes()),
        'bytes': bytes,
      });
      final combined = sealed?['combined'];
      final nonce = sealed?['nonce'];
      if (combined == null ||
          combined.length != bytes.length + tagBytes ||
          nonce == null ||
          nonce.length != nonceBytes) {
        throw StateError('Invalid binary cipher result.');
      }
      return SecretBox(
        Uint8List.sublistView(combined, 0, bytes.length),
        nonce: nonce,
        mac: Mac(Uint8List.sublistView(combined, bytes.length)),
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Returns null when the current engine has no accelerator.
  Future<Uint8List?> open(SecretBox box, SecretKey key) async {
    try {
      final plaintext = await _channel.invokeMethod<Uint8List>('open', {
        'key': _asBytes(await key.extractBytes()),
        'nonce': _asBytes(box.nonce),
        'bytes': _asBytes(box.cipherText),
        'tag': _asBytes(box.mac.bytes),
      });
      if (plaintext == null || plaintext.length != box.cipherText.length) {
        throw StateError('Invalid binary cipher result.');
      }
      return plaintext;
    } on MissingPluginException {
      return null;
    }
  }

  Uint8List _asBytes(List<int> bytes) =>
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
}
