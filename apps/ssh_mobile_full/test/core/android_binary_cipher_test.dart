import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/core/services/android_binary_cipher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('ssh_mobile/binary_data_cipher');
  const cipher = AndroidBinaryCipher();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final keyBytes = Uint8List.fromList(List<int>.filled(32, 7));
  final key = SecretKey(keyBytes);
  final plaintext = Uint8List.fromList([1, 2, 3]);
  final algorithm = AesGcm.with256bits();
  late SecretBox box;

  setUp(() async {
    box = await algorithm.encrypt(plaintext, secretKey: key);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('seal passes bytes and splits the native ciphertext and tag', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'seal');
      expect(call.arguments, {'key': keyBytes, 'bytes': plaintext});
      return {
        'combined': Uint8List.fromList([...box.cipherText, ...box.mac.bytes]),
        'nonce': Uint8List.fromList(box.nonce),
      };
    });

    final sealed = await cipher.seal(plaintext, key);
    expect(await algorithm.decrypt(sealed!, secretKey: key), plaintext);
  });

  test('open supplies the authenticated envelope components', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      expect(call.arguments, {
        'key': keyBytes,
        'bytes': box.cipherText,
        'nonce': box.nonce,
        'tag': box.mac.bytes,
      });
      return plaintext;
    });

    expect(await cipher.open(box, key), plaintext);
  });

  test('an unregistered accelerator permits fallback', () async {
    expect(await cipher.seal(plaintext, key), isNull);
    expect(await cipher.open(box, key), isNull);
  });

  test('seal rejects missing or malformed ciphertext and nonce', () async {
    final combined = Uint8List(plaintext.length + 16);
    for (final response in <Object?>[
      null,
      {'combined': Uint8List(1), 'nonce': Uint8List(12)},
      {'combined': combined},
      {'combined': combined, 'nonce': Uint8List(11)},
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => response);
      await expectLater(cipher.seal(plaintext, key), throwsStateError);
    }
  });

  test('open fails closed on invalid results and platform errors', () async {
    for (final response in [null, Uint8List(1)]) {
      messenger.setMockMethodCallHandler(channel, (_) async => response);
      await expectLater(cipher.open(box, key), throwsStateError);
    }
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'authentication_failed'),
    );
    final authenticationFailure = throwsA(
      isA<PlatformException>().having(
        (error) => error.code,
        'code',
        'authentication_failed',
      ),
    );
    await expectLater(cipher.open(box, key), authenticationFailure);
    await expectLater(cipher.seal(plaintext, key), authenticationFailure);
  });
}
