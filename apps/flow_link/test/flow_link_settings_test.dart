// Unit tests for Flow Link's isolated settings, keys, protection, and strings.

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flow_link/app/input_app_keys.dart';
import 'package:flow_link/app/input_app_protection.dart';
import 'package:flow_link/app/input_app_secret_store.dart';
import 'package:flow_link/app/input_app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Deterministic in-memory secret store for Flow Link tests.
final class MemoryInputSecretStore implements InputSecretStore {
  final Map<String, String> values = <String, String>{};

  /// Test helper for `read`.
  @override
  Future<String?> read(String key) async => values[key];

  /// Test helper for `write`.
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  /// Test helper for `delete`.
  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

/// Runs the test suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keys stay namespaced under flow_link_ and flow_link.', () {
    expect(InputAppKeys.identityBundle, startsWith('flow_link_'));
    expect(InputAppKeys.dataProtection, startsWith('flow_link_'));
    expect(InputAppKeys.inputGrant, startsWith('flow_link_'));
    expect(InputAppKeys.inputGrantPresent, startsWith('flow_link.'));
    expect(InputAppKeys.deviceId, startsWith('flow_link_'));
    expect(InputAppKeys.deviceAlias, startsWith('flow_link_'));
    expect(InputAppKeys.autoConnectPref, startsWith('flow_link.'));
    expect(InputAppKeys.routePriorityPref, startsWith('flow_link.'));
    expect(InputAppKeys.languagePref, startsWith('flow_link.'));
  });

  test(
    'persists identity, route priority, auto-connect, language, and CIDRs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final secrets = MemoryInputSecretStore();
      final settings = InputAppSettings(secrets: secrets);
      addTearDown(settings.dispose);

      await settings.ensureLanIdentity();
      expect(settings.lanDeviceId, startsWith('input-'));
      expect(settings.lanDeviceAlias, isNotEmpty);
      expect(settings.autoConnect, isTrue);
      expect(settings.routePriority, dis.InputSharingRoute.lanFirst);
      expect(settings.strings.appTitle, 'Flow Link');

      await settings.setAutoConnect(false);
      await settings.setRoutePriority(dis.InputSharingRoute.lanOnly);
      await settings.setLanguage(LanShareLanguage.en);
      await settings.setLanDeviceAlias('Studio Mac');
      expect(
        await settings.setAllowedNetworks([
          LanAllowedNetwork.tryParse('10.0.0.0/8')!,
        ]),
        isTrue,
      );

      final reloaded = InputAppSettings(secrets: secrets);
      addTearDown(reloaded.dispose);
      await reloaded.ensureLanIdentity();
      expect(reloaded.lanDeviceId, settings.lanDeviceId);
      expect(reloaded.lanDeviceAlias, 'Studio Mac');
      expect(reloaded.autoConnect, isFalse);
      expect(reloaded.routePriority, dis.InputSharingRoute.lanOnly);
      expect(reloaded.language, LanShareLanguage.en);
      expect(reloaded.allowedNetworks.map((n) => n.cidr), ['10.0.0.0/8']);
      expect(reloaded.relayEndpoint, isEmpty);
      await expectLater(
        reloaded.setRelayEndpoint('https://relay.example.test'),
        throwsUnsupportedError,
      );
      await expectLater(
        reloaded.setRelayServer(host: 'relay.example.test', port: 443),
        throwsUnsupportedError,
      );
    },
  );

  test('InputAppProtection round-trips values with Flow Link prefix', () async {
    final secrets = MemoryInputSecretStore();
    final protection = InputAppProtection(secrets);

    final encrypted = await protection.encryptString('sample-metadata');
    expect(protection.isEncrypted(encrypted), isTrue);
    expect(encrypted, startsWith(InputAppProtection.prefix));
    expect(await protection.decryptString(encrypted), 'sample-metadata');

    final empty = await protection.encryptString('');
    expect(await protection.decryptString(empty), '');
    expect(await protection.decryptString('plain'), 'plain');
  });
}
