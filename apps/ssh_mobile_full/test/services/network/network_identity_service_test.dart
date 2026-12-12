import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/services/network/network_identity_service.dart';

final class _MemorySecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  int readCount = 0;
  int writeCount = 0;
  Completer<void>? readBarrier;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        readCount++;
        return () async {
          await readBarrier?.future;
          return key == null ? null : values[key];
        }();
      case #write:
        writeCount++;
        final value = invocation.namedArguments[#value] as String?;
        if (key == null) return Future<void>.value();
        if (value == null) {
          values.remove(key);
        } else {
          values[key] = value;
        }
        return Future<void>.value();
      case #delete:
        if (key != null) values.remove(key);
        return Future<void>.value();
      default:
        throw UnimplementedError('Unexpected secure-storage call: $invocation');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'macOS local builds can persist and reload the network identity',
    () async {
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final values = <String, String>{};
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = previousPlatform;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        final arguments = call.arguments as Map<Object?, Object?>;
        final options = arguments['options'] as Map<Object?, Object?>;
        if (options['usesDataProtectionKeychain'] != 'false') {
          throw PlatformException(code: '-34018');
        }
        final key = arguments['key'] as String;
        switch (call.method) {
          case 'read':
            return values[key];
          case 'write':
            values[key] = arguments['value'] as String;
            return null;
          default:
            throw UnimplementedError(call.method);
        }
      });

      final original = await NetworkIdentityService().loadOrCreate();
      final restored = await NetworkIdentityService().loadOrCreate();

      expect(values, hasLength(1));
      expect(values.keys.single, NetworkIdentityService.bundleStorageKey);
      expect(restored.ed25519PublicKey, original.ed25519PublicKey);
      expect(restored.x25519PublicKey, original.x25519PublicKey);
    },
  );

  test(
    'restoring an existing bundle performs only one secure-store read',
    () async {
      final storage = _MemorySecureStorage();
      final original = await NetworkIdentityService(
        secureStorage: storage,
      ).loadOrCreate();
      final readsAfterCreate = storage.readCount;
      final writesAfterCreate = storage.writeCount;

      final restored = await NetworkIdentityService(
        secureStorage: storage,
      ).loadOrCreate();

      expect(restored.ed25519PublicKey, original.ed25519PublicKey);
      expect(restored.x25519PublicKey, original.x25519PublicKey);
      expect(storage.readCount - readsAfterCreate, 1);
      expect(storage.writeCount, writesAfterCreate);
    },
  );

  test(
    'migrates legacy dual-key seeds into one combined bundle entry',
    () async {
      final legacyEd = List<int>.generate(32, (i) => i + 1);
      final legacyX = List<int>.generate(32, (i) => i + 41);
      final storage = _MemorySecureStorage()
        ..values['network_quic_ed25519_seed_v1'] = base64UrlEncode(legacyEd)
        ..values['network_x25519_seed_v1'] = base64UrlEncode(legacyX);

      final migrated = await NetworkIdentityService(
        secureStorage: storage,
      ).loadOrCreate();
      final reloaded = await NetworkIdentityService(
        secureStorage: storage,
      ).loadOrCreate();

      expect(migrated.ed25519PrivateSeed, legacyEd);
      expect(reloaded.ed25519PublicKey, migrated.ed25519PublicKey);
      expect(reloaded.x25519PublicKey, migrated.x25519PublicKey);
      expect(
        storage.values.containsKey(NetworkIdentityService.bundleStorageKey),
        isTrue,
      );
      expect(
        storage.values.containsKey('network_quic_ed25519_seed_v1'),
        isFalse,
      );
      expect(storage.values.containsKey('network_x25519_seed_v1'), isFalse);
    },
  );

  test(
    'concurrent callers share one generated Ed25519/X25519 identity',
    () async {
      final storage = _MemorySecureStorage();
      final service = NetworkIdentityService(secureStorage: storage);

      final first = service.loadOrCreate();
      final second = service.loadOrCreate();
      final identities = await Future.wait(<Future<NetworkIdentityBundle>>[
        first,
        second,
      ]);

      expect(identities[0], same(identities[1]));
      expect(identities[0].ed25519PrivateSeed, hasLength(32));
      expect(identities[0].ed25519PublicKey, hasLength(32));
      expect(identities[0].x25519PrivateSeed, hasLength(32));
      expect(identities[0].x25519PublicKey, hasLength(32));
      expect(storage.writeCount, 1);
    },
  );

  test('a new service reconstructs the persisted identity exactly', () async {
    final storage = _MemorySecureStorage();
    final original = await NetworkIdentityService(
      secureStorage: storage,
    ).loadOrCreate();

    final restored = await NetworkIdentityService(
      secureStorage: storage,
    ).loadOrCreate();

    expect(restored.ed25519PrivateSeed, original.ed25519PrivateSeed);
    expect(restored.ed25519PublicKey, original.ed25519PublicKey);
    expect(restored.x25519PrivateSeed, original.x25519PrivateSeed);
    expect(restored.x25519PublicKey, original.x25519PublicKey);
    expect(storage.writeCount, 1);
  });

  test(
    'invalid persisted seed fails closed and can be corrected explicitly',
    () async {
      final storage = _MemorySecureStorage()
        ..values['network_quic_ed25519_seed_v1'] = base64UrlEncode(<int>[
          1,
          2,
          3,
        ]);
      final service = NetworkIdentityService(secureStorage: storage);

      await expectLater(
        service.loadOrCreate(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('QUIC Ed25519'),
          ),
        ),
      );

      storage.values.remove('network_quic_ed25519_seed_v1');
      final corrected = await service.loadOrCreate();
      expect(corrected.ed25519PrivateSeed, hasLength(32));
      expect(corrected.x25519PrivateSeed, hasLength(32));
    },
  );
}
