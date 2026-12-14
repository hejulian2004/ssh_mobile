// Verify Bluetooth channel errors are redacted before Feature delivery.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:ssh_mobile/app/lan_nearby_adapter.dart';

/// Simulates permission denial without invoking radios.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final os in ['android', 'windows', 'ios', 'macos', 'linux', 'unknown']) {
    test('nearby registration respects both feature flags on $os', () async {
      for (final enabled in [false, true]) {
        for (final hotspot in [false, true]) {
          final ports = createLanNearbyPorts(
            operatingSystem: os,
            enabled: enabled,
            hotspotEnabled: hotspot,
          );
          final discovery = ports[LanShareNearbyDiscoveryPort];
          final canDiscover =
              enabled && {'android', 'windows', 'ios', 'macos'}.contains(os);
          final canHost =
              canDiscover && hotspot && {'android', 'windows'}.contains(os);
          expect(ports, hasLength((canDiscover ? 1 : 0) + (canHost ? 1 : 0)));
          expect(
            discovery,
            canDiscover ? isA<LanShareNearbyDiscoveryPort>() : isNull,
          );
          expect(
            ports[LanShareNearbyNetworkPort],
            canHost ? isA<LanShareNearbyNetworkPort>() : isNull,
          );
          if (discovery is LanShareNearbyDiscoveryPort) await discovery.close();
        }
      }
    });
  }

  test(
    'platform hotspot loss is associated with the correct reservation',
    () async {
      const channel = MethodChannel('ssh_mobile/nearby_network');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final released = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          return {'ssid': 'fixture', 'password': 'test-only'};
        }
        released.add(call.arguments);
        return null;
      });
      final adapter = AppNearbyNetwork();
      final loss = adapter.interruptions.first;
      final lease = await adapter.create(12);
      expect(lease.id, 12);
      expect(lease.ssid, 'fixture');
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('lost', 12)),
        (_) {},
      );
      expect(await loss, 12);
      await adapter.release(12);
      expect(released, [12]);
      messenger.setMockMethodCallHandler(channel, null);
    },
  );
  test('async native errors only expose stable classifications', () async {
    const channel = MethodChannel('ssh_mobile/nearby');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    int? generation;
    messenger.setMockMethodCallHandler(channel, (call) async {
      generation = (call.arguments as Map)['generation'] as int;
      return null;
    });
    final adapter = AppLanNearbyAdapter();
    await adapter.start(Uint8List(1));
    for (final entry in {
      'disabled': NearbyIssue.disabled,
      'unsupported': NearbyIssue.unsupported,
      'unknown': NearbyIssue.unavailable,
    }.entries) {
      final event = expectLater(adapter.events.first, throwsA(entry.value));
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('error', {'generation': generation, 'value': entry.key}),
        ),
        (_) {},
      );
      await event;
    }
    await adapter.close();
    messenger.setMockMethodCallHandler(channel, null);
  });
  test('denied permission is a stable issue', () async {
    const channel = MethodChannel('ssh_mobile/nearby');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') throw PlatformException(code: 'denied');
      return null;
    });
    final adapter = AppLanNearbyAdapter();
    await expectLater(adapter.start(Uint8List(1)), throwsA(NearbyIssue.denied));
    await adapter.stop();
    await adapter.close();
    messenger.setMockMethodCallHandler(channel, null);
  });
}
