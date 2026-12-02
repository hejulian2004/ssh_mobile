import 'dart:async';

import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/android_credential_crypto.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ssh_mobile/credential_protection');
  late AndroidCredentialCrypto crypto;
  late List<MethodCall> calls;
  Object? reply;
  String? errorCode;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls = [];
    reply = true;
    errorCode = null;
    crypto = AndroidCredentialCrypto(channel: channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (errorCode != null) {
            throw PlatformException(
              code: errorCode!,
              message: 'untrusted-private-detail',
            );
          }
          return reply;
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'capability initialization is single flight and unsupported platforms stay cold',
    () async {
      await Future.wait([crypto.initialize(), crypto.initialize()]);
      expect(crypto.supportsProtection, isTrue);
      expect(calls.map((call) => call.method), ['capability']);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final unsupported = AndroidCredentialCrypto(channel: channel);
      await unsupported.initialize();
      expect(unsupported.supportsProtection, isFalse);
      expect(calls, hasLength(1));
      await expectLater(
        unsupported.seal(
          connectionId: 'fixture',
          revision: 'revision',
          plaintext: Uint8List(1),
        ),
        throwsA(isA<CredentialProtectionException>()),
      );
    },
  );

  test(
    'ciphertext and authenticated plaintext cross only the native bridge',
    () async {
      await crypto.initialize();
      reply = {'iv': Uint8List(12), 'ciphertext': Uint8List(17)};
      final sealed = await crypto.seal(
        connectionId: 'fixture',
        revision: 'fresh-revision',
        plaintext: Uint8List.fromList([7]),
      );
      expect(sealed.iv, Uint8List(12));
      expect(sealed.ciphertext.length, 17);
      final sealedCall = calls.last;
      expect(sealedCall.method, 'seal');
      expect((sealedCall.arguments as Map)['connectionId'], 'fixture');
      expect((sealedCall.arguments as Map)['revision'], 'fresh-revision');
      expect((sealedCall.arguments as Map)['operationId'], isA<String>());
      reply = Uint8List.fromList([7]);
      expect(
        await crypto.open(
          connectionId: 'fixture',
          revision: 'fresh-revision',
          ciphertext: sealed,
        ),
        [7],
      );
      expect(calls.last.method, 'open');
      expect((calls.last.arguments as Map)['ciphertext'], sealed.ciphertext);
      reply = true;
      await crypto.removeKey(
        connectionId: 'fixture',
        revision: 'fresh-revision',
      );
      expect(calls.last.method, 'removeKey');
    },
  );

  test(
    'native errors are typed and never reveal provider exception text',
    () async {
      await crypto.initialize();
      final expected = {
        'CREDENTIAL_CANCELLED': CredentialProtectionError.cancelled,
        'CREDENTIAL_UNAVAILABLE': CredentialProtectionError.unsupported,
        'CREDENTIAL_INVALIDATED': CredentialProtectionError.keyInvalidated,
        'CREDENTIAL_MISSING': CredentialProtectionError.keyInvalidated,
        'CREDENTIAL_BUSY': CredentialProtectionError.locked,
        'CREDENTIAL_INVALID_ARGUMENT': CredentialProtectionError.corrupt,
        'CREDENTIAL_CRYPTO': CredentialProtectionError.authenticationFailed,
        'UNKNOWN': CredentialProtectionError.authenticationFailed,
      };
      for (final entry in expected.entries) {
        errorCode = entry.key;
        await expectLater(
          crypto.seal(
            connectionId: 'fixture',
            revision: 'revision',
            plaintext: Uint8List(1),
          ),
          throwsA(
            isA<CredentialProtectionException>()
                .having((error) => error.code, 'code', entry.value)
                .having(
                  (error) => error.toString(),
                  'message',
                  isNot(contains('private-detail')),
                ),
          ),
        );
      }
    },
  );

  test(
    'missing native plugin disables protection without preventing App startup',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await crypto.initialize();
      expect(crypto.supportsProtection, isFalse);
    },
  );

  test('malformed responses fail closed', () async {
    await crypto.initialize();
    for (final raw in [
      null,
      {'iv': Uint8List(0), 'ciphertext': Uint8List(16)},
      {'iv': Uint8List(12), 'ciphertext': Uint8List(1)},
    ]) {
      reply = raw;
      await expectLater(
        crypto.seal(
          connectionId: 'fixture',
          revision: 'revision',
          plaintext: Uint8List(1),
        ),
        throwsA(isA<CredentialProtectionException>()),
      );
    }
    reply = 'invalid-plaintext';
    await expectLater(
      crypto.open(
        connectionId: 'fixture',
        revision: 'revision',
        ciphertext: CredentialCiphertext(
          iv: Uint8List(12),
          ciphertext: Uint8List(16),
        ),
      ),
      throwsA(isA<CredentialProtectionException>()),
    );
  });

  test(
    'oversized input and invalid envelopes never reach the platform',
    () async {
      await crypto.initialize();
      await expectLater(
        crypto.seal(
          connectionId: 'fixture',
          revision: 'revision',
          plaintext: Uint8List(512 * 1024 + 1),
        ),
        throwsA(isA<CredentialProtectionException>()),
      );
      await expectLater(
        crypto.open(
          connectionId: 'fixture',
          revision: 'revision',
          ciphertext: CredentialCiphertext(
            iv: Uint8List(0),
            ciphertext: Uint8List(16),
          ),
        ),
        throwsA(isA<CredentialProtectionException>()),
      );
      expect(calls.map((c) => c.method), ['capability']);
      reply = false;
      await expectLater(
        crypto.removeKey(connectionId: 'fixture', revision: 'revision'),
        throwsA(isA<CredentialProtectionException>()),
      );
    },
  );
  testWidgets('a stalled native capability cannot keep App startup waiting', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => pending.future);
    var completed = false;
    final initializing = crypto.initialize().then((_) => completed = true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    final completedWithinDeadline = completed;
    pending.complete(true);
    await tester.pump();
    await initializing;
    expect(completedWithinDeadline, isTrue);
    expect(crypto.supportsProtection, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  group('能力结果落盘缓存（移交不再等原生探测）', () {
    test('播种让移交前的同步判定拿到上次结果，且不等原生往返', () async {
      final cache = _CapabilityCacheFake(cached: true);
      final pending = Completer<Object?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return pending.future;
          });
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      final revalidating = seeded.initialize();
      await seeded.seedCapabilityFromCache();
      // 这就是移交点：原生探测一次都还没定值。
      expect(calls.map((call) => call.method), ['capability']);
      expect(seeded.supportsProtection, isTrue);
      pending.complete(false);
      await revalidating;
      // 原生复校是权威值：覆盖播种结果并回写缓存。
      expect(seeded.supportsProtection, isFalse);
      expect(cache.written, [false]);
    });

    test('无缓存的首启保持 fail-closed，查询成功后写入缓存', () async {
      final cache = _CapabilityCacheFake(cached: null);
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      await seeded.seedCapabilityFromCache();
      expect(seeded.supportsProtection, isFalse);
      expect(cache.written, isEmpty);
      await seeded.initialize();
      expect(seeded.supportsProtection, isTrue);
      expect(cache.written, [true]);
    });

    test('原生往返失败只在本次进程降级，不污染已缓存的结果', () async {
      final cache = _CapabilityCacheFake(cached: true);
      errorCode = 'CREDENTIAL_UNAVAILABLE';
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      await seeded.initialize();
      // 本次仍按不支持处理（操作路径 fail-closed），但不把抖动固化进缓存。
      expect(seeded.supportsProtection, isFalse);
      expect(cache.written, isEmpty);
      expect(cache.cached, isTrue);
    });

    test('播种晚于权威结果时不得覆盖原生判定', () async {
      final cache = _CapabilityCacheFake(cached: true)
        ..readDelay = const Duration(milliseconds: 20);
      reply = false;
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      final seeding = seeded.seedCapabilityFromCache();
      await seeded.initialize();
      expect(seeded.supportsProtection, isFalse);
      await seeding;
      expect(seeded.supportsProtection, isFalse);
      expect(cache.written, [false]);
    });

    test('缓存读写异常不影响播种与凭据操作', () async {
      final cache = _CapabilityCacheFake(cached: true)
        ..failReads = true
        ..failWrites = true;
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      await seeded.seedCapabilityFromCache();
      expect(seeded.supportsProtection, isFalse);
      await seeded.initialize();
      expect(seeded.supportsProtection, isTrue);
      reply = {'iv': Uint8List(12), 'ciphertext': Uint8List(17)};
      final sealed = await seeded.seal(
        connectionId: 'fixture',
        revision: 'revision',
        plaintext: Uint8List.fromList([7]),
      );
      expect(sealed.ciphertext, hasLength(17));
      expect(cache.written, isEmpty);
    });

    test('非 Android 平台不播种也不查询能力', () async {
      final cache = _CapabilityCacheFake(cached: true);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final seeded = AndroidCredentialCrypto(
        channel: channel,
        capabilityCache: cache,
      );
      await seeded.seedCapabilityFromCache();
      await seeded.initialize();
      expect(seeded.supportsProtection, isFalse);
      expect(calls, isEmpty);
      expect(cache.written, isEmpty);
    });
  });
}

/// 能力结果缓存的测试替身；只记录写回值，不含任何真实存储。
final class _CapabilityCacheFake implements CredentialCapabilityCache {
  _CapabilityCacheFake({this.cached});

  bool? cached;
  Duration? readDelay;
  bool failReads = false;
  bool failWrites = false;
  final List<bool> written = [];

  @override
  Future<bool?> read() async {
    if (failReads) throw StateError('untrusted-storage-detail');
    if (readDelay != null) await Future<void>.delayed(readDelay!);
    return cached;
  }

  @override
  Future<void> write(bool value) async {
    if (failWrites) throw StateError('untrusted-storage-detail');
    written.add(value);
  }
}
