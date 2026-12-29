// Unit tests for DesktopInputSharingChannel identity configuration, platform
// key maps (including Linux X11 evdev+8 offset), and grant key isolation.

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory secure-storage double tracking reads and writes per key.
final class _MemorySecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  int readCount = 0;

  /// Handles `read`, `write`, and `delete` calls against the in-memory map.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        readCount++;
        return Future<String?>.value(key == null ? null : values[key]);
      case #write:
        final value = invocation.namedArguments[#value] as String?;
        if (key != null && value != null) values[key] = value;
        return Future<void>.value();
      case #delete:
        if (key != null) values.remove(key);
        return Future<void>.value();
      default:
        throw UnimplementedError('Unexpected call: $invocation');
    }
  }
}

/// Registers unit tests for channel identity, key maps, grants, and displays.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('configureIdentity sends host app English and Chinese labels', () async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(DesktopInputSharingChannel.channel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        DesktopInputSharingChannel.channel,
        null,
      ),
    );

    await DesktopInputSharingChannel.configureIdentity(
      const InputSharingAppIdentity(
        names: (en: 'Input Share', zh: '键鼠共享'),
        grantKeys: (
          storageKey: 'input_app_grant_v1',
          presencePrefKey: 'input_app.has_grant',
        ),
      ),
    );

    expect(calls, hasLength(1));
    expect(calls.single.method, 'configure');
    expect(calls.single.arguments, {
      'appName': 'Input Share',
      'appNameZh': '键鼠共享',
    });
  });

  test('Linux physical key map preserves X11 keycodes (evdev + 8)', () {
    final linuxWords = DesktopInputSharingChannel.physicalKeyMap(
      platform: TargetPlatform.linux,
    );
    expect(linuxWords.length, greaterThan(0));
    expect(linuxWords.length.isEven, isTrue);

    final byCode = <int, int>{};
    for (var i = 0; i < linuxWords.length; i += 2) {
      byCode[linuxWords[i]] = linuxWords[i + 1];
    }
    // Linux evdev KEY_ESC (1) -> X11 keycode 9 -> USB HID usage 0x29.
    expect(byCode[9], 0x29);
    // Linux evdev KEY_A (30) -> X11 keycode 38 -> USB HID usage 0x04.
    expect(byCode[38], 0x04);
  });

  test('grant stores isolate keys across full and input-only apps', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = _MemorySecureStorage();
    final fullStore = DesktopInputSharingGrantStore(
      storageKey: 'desktop_input_sharing_grant_v1',
      presencePrefKey: 'desktop_input_sharing.has_grant',
      storage: storage,
    );
    final inputStore = DesktopInputSharingGrantStore(
      storageKey: 'input_app_grant_v1',
      presencePrefKey: 'input_app.has_grant',
      storage: storage,
    );

    await fullStore.save('full-grant');
    await inputStore.save('input-grant');
    expect(await fullStore.load(), 'full-grant');
    expect(await inputStore.load(), 'input-grant');

    await inputStore.save(null);
    expect(await fullStore.load(), 'full-grant');
    expect(await inputStore.load(), isNull);
    final readsBeforeCachedMiss = storage.readCount;
    expect(await inputStore.load(), isNull);
    expect(storage.readCount, readsBeforeCachedMiss);
  });

  test(
    'display arrangement channel wrappers encode and decode outcomes',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(DesktopInputSharingChannel.channel, (
        call,
      ) async {
        calls.add(call);
        return switch (call.method) {
          'displays' => [
            {
              'id': 'builtin',
              'label': 'Built-in',
              'x': 0,
              'y': 0,
              'width': 1470,
              'height': 956,
              'widthMm': 291,
              'heightMm': 189,
              'isPrimary': true,
            },
            {
              'id': 'u27',
              'label': 'U27',
              'x': 1470,
              'y': 0,
              'width': 1920,
              'height': 1080,
            },
          ],
          'canArrangeDisplays' => true,
          'applyDisplayArrangement' => 'ok',
          'confirmDisplayArrangement' => true,
          'revertDisplayArrangement' => 'stale',
          _ => null,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          DesktopInputSharingChannel.channel,
          null,
        ),
      );

      final displays = await DesktopInputSharingChannel.displays();
      expect(displays[0].isPrimary, isTrue);
      expect(displays[1].isPrimary, isFalse);
      expect(await DesktopInputSharingChannel.canArrangeDisplays(), isTrue);
      expect(
        await DesktopInputSharingChannel.applyDisplayArrangement(const [
          (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
          (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
        ]),
        DisplayArrangementOutcome.ok,
      );
      expect(
        await DesktopInputSharingChannel.confirmDisplayArrangement(),
        isTrue,
      );
      expect(
        await DesktopInputSharingChannel.revertDisplayArrangement(),
        DisplayArrangementOutcome.stale,
      );
      expect(calls.map((c) => c.method).toList(), [
        'displays',
        'canArrangeDisplays',
        'applyDisplayArrangement',
        'confirmDisplayArrangement',
        'revertDisplayArrangement',
      ]);
    },
  );
}
