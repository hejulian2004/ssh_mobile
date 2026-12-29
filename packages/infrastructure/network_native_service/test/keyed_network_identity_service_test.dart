// Unit tests for KeyedNetworkIdentityService verifying caller-owned key
// isolation, single-read restore, concurrent load deduplication, and optional
// legacy dual-key migration.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_native_service/network_native_service.dart';

/// In-memory FlutterSecureStorage double tracking read/write counts.
final class _MemorySecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  int readCount = 0;
  int writeCount = 0;

  /// Emulates `read`, `write`, and `delete` secure-storage operations in memory.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        readCount++;
        return Future<String?>.value(key == null ? null : values[key]);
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

/// Registers unit tests for [KeyedNetworkIdentityService].
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'uses caller-owned storage keys without colliding across apps',
    () async {
      final storage = _MemorySecureStorage();
      final fullIdentity = await KeyedNetworkIdentityService(
        bundleStorageKey: 'full_bundle_v2',
        secureStorage: storage,
      ).loadOrCreate();
      final inputIdentity = await KeyedNetworkIdentityService(
        bundleStorageKey: 'input_bundle_v1',
        secureStorage: storage,
      ).loadOrCreate();

      expect(
        storage.values.keys,
        unorderedEquals(['full_bundle_v2', 'input_bundle_v1']),
      );
      expect(
        inputIdentity.ed25519PublicKey,
        isNot(equals(fullIdentity.ed25519PublicKey)),
      );
      expect(
        inputIdentity.x25519PublicKey,
        isNot(equals(fullIdentity.x25519PublicKey)),
      );
    },
  );

  test('macOS default storage disables data-protection keychain', () async {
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
      return switch (call.method) {
        'read' => values[key],
        'write' => (() {
          values[key] = arguments['value'] as String;
          return null;
        })(),
        _ => throw UnimplementedError(call.method),
      };
    });

    final original = await KeyedNetworkIdentityService(
      bundleStorageKey: 'input_app_identity_bundle_v1',
    ).loadOrCreate();
    final restored = await KeyedNetworkIdentityService(
      bundleStorageKey: 'input_app_identity_bundle_v1',
    ).loadOrCreate();

    expect(values.keys, ['input_app_identity_bundle_v1']);
    expect(restored.ed25519PublicKey, original.ed25519PublicKey);
    expect(restored.x25519PublicKey, original.x25519PublicKey);
  });

  test(
    'restoring an existing bundle performs one read and zero writes',
    () async {
      final storage = _MemorySecureStorage();
      final original = await KeyedNetworkIdentityService(
        bundleStorageKey: 'bundle_v1',
        secureStorage: storage,
      ).loadOrCreate();
      final readsAfterCreate = storage.readCount;
      final writesAfterCreate = storage.writeCount;

      final restored = await KeyedNetworkIdentityService(
        bundleStorageKey: 'bundle_v1',
        secureStorage: storage,
      ).loadOrCreate();

      expect(restored.ed25519PublicKey, original.ed25519PublicKey);
      expect(restored.x25519PublicKey, original.x25519PublicKey);
      expect(storage.readCount - readsAfterCreate, 1);
      expect(storage.writeCount, writesAfterCreate);
    },
  );

  test('migrates optional legacy dual-key seeds into the bundle key', () async {
    final legacyEd = List<int>.generate(32, (i) => i + 1);
    final legacyX = List<int>.generate(32, (i) => i + 41);
    final storage = _MemorySecureStorage()
      ..values['legacy_ed'] = base64UrlEncode(legacyEd)
      ..values['legacy_x'] = base64UrlEncode(legacyX);

    final migrated = await KeyedNetworkIdentityService(
      bundleStorageKey: 'bundle_v2',
      legacyIdentitySeedKey: 'legacy_ed',
      legacyX25519SeedKey: 'legacy_x',
      secureStorage: storage,
    ).loadOrCreate();

    expect(migrated.ed25519PrivateSeed, legacyEd);
    expect(storage.values.containsKey('bundle_v2'), isTrue);
    expect(storage.values.containsKey('legacy_ed'), isFalse);
    expect(storage.values.containsKey('legacy_x'), isFalse);
  });

  test('concurrent callers share one generated identity', () async {
    final storage = _MemorySecureStorage();
    final service = KeyedNetworkIdentityService(
      bundleStorageKey: 'bundle_v1',
      secureStorage: storage,
    );

    final identities = await Future.wait([
      service.loadOrCreate(),
      service.loadOrCreate(),
    ]);

    expect(identities[0], same(identities[1]));
    expect(storage.writeCount, 1);
  });

  test('rejects invalid persisted bundle JSON', () async {
    final storage = _MemorySecureStorage()..values['bundle_v1'] = '{bad-json';
    final service = KeyedNetworkIdentityService(
      bundleStorageKey: 'bundle_v1',
      secureStorage: storage,
    );

    await expectLater(service.loadOrCreate(), throwsStateError);
  });
}
