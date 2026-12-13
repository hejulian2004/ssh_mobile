// Exercises gateway persistence and per-origin credential isolation with fakes.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/services/cloud_agent/cloud_agent_gateway.dart';
import 'package:ssh_mobile/services/network/network_identity_service.dart';

/// Verify session replacement without contacting an external gateway.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  // Every load starts from the same fallback so overrides remain observable.
  Future<AppCloudAgentGateway> load() => AppCloudAgentGateway.load(
    NetworkIdentityService(),
    defaultUrl: 'https://default.example.test',
  );

  test(
    'user gateway overrides the default, replaces the session and can be disabled persistently',
    () async {
      final gateway = await load();
      addTearDown(gateway.dispose);
      final original = gateway.session;
      expect(original!.host, 'default.example.test');
      var changes = 0;
      gateway.addListener(() => changes++);
      await gateway.save(' https://New.example.test:8443/ ');
      expect(gateway.origin, 'https://new.example.test:8443');
      final current = gateway.session;
      expect(current, isNot(same(original)));
      await gateway.save(gateway.origin);
      expect(gateway.session, same(current));
      expect(changes, 1);
      final restored = await load();
      addTearDown(restored.dispose);
      expect(restored.origin, gateway.origin);
      await gateway.save('');
      expect(gateway.session, isNull);
      expect(changes, 2);
      final disabled = await load();
      expect(disabled.session, isNull);
      disabled.dispose();
      await expectLater(
        disabled.save('https://new.example.test'),
        throwsStateError,
      );
    },
  );

  test(
    'tokens are isolated by HTTPS origin including non-default port',
    () async {
      final gateway = await load();
      addTearDown(gateway.dispose);
      final key = base64Url.encode(utf8.encode(gateway.origin));
      FlutterSecureStorage.setMockInitialValues({
        'agent.access.$key': 'a.b.4102444800.c',
      });
      expect(await gateway.session!.hasSession(), isTrue);
      await gateway.save('https://default.example.test:9443');
      expect(await gateway.session!.hasSession(), isFalse);
      await gateway.save('https://second.example.test');
      expect(await gateway.session!.hasSession(), isFalse);
      await gateway.save('https://default.example.test:443/');
      expect(await gateway.session!.hasSession(), isTrue);
    },
  );

  test('invalid origins leave the previous gateway intact', () async {
    final gateway = await load();
    addTearDown(gateway.dispose);
    for (final address in [
      'http://example.test',
      'wss://example.test',
      'https://a:b@example.test',
      'https://example.test/v3',
      'https://example.test?x',
      'https://example.test#x',
      'https://',
      'https://bad host',
      'https://example.test:65536',
      'https://example.test:0',
      'https://example.test/a/..',
    ]) {
      await expectLater(
        gateway.save(address),
        throwsFormatException,
        reason: address,
      );
    }
    expect(gateway.origin, 'https://default.example.test');
    final invalid = await AppCloudAgentGateway.load(
      NetworkIdentityService(),
      defaultUrl: 'invalid',
    );
    expect(invalid.session, isNull);
    invalid.dispose();
  });
}
