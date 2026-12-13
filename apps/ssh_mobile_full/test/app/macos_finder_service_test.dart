// Regression coverage for macOS finder service.
import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/macos_finder_service.dart';

/// Exercise macOS finder service behavior and failure cases.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ssh_mobile/macos_finder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Build a representative Finder server configuration.
  ConnectionConfig sampleConfig({
    String? jumpHost,
    AuthMethod authMethod = AuthMethod.password,
    String? hostKeyFingerprint = 'SHA256:abc123',
  }) {
    return ConnectionConfig(
        id: 'srv-1',
        name: 'Prod Mac',
        host: '10.0.0.10',
        username: 'deploy',
      )
      ..port = 22
      ..authMethod = authMethod
      ..jumpHost = jumpHost
      ..hostKeyAlgorithm = 'ssh-ed25519'
      ..hostKeyFingerprint = hostKeyFingerprint;
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('checkEligibility enforces direct SFTP, auth method, and host key', () {
    expect(MacosFinderService.checkEligibility(sampleConfig()), isNull);
    expect(
      MacosFinderService.checkEligibility(sampleConfig(jumpHost: 'bastion')),
      MacosFinderIneligibility.jumpHost,
    );
    expect(
      MacosFinderService.checkEligibility(
        sampleConfig(hostKeyFingerprint: null),
      ),
      MacosFinderIneligibility.missingHostKey,
    );
    expect(
      MacosFinderService.checkEligibility(
        sampleConfig(authMethod: AuthMethod.privateKey),
      ),
      isNull,
    );
  });

  test('isValidRootPath rejects relative, traversal, and null byte paths', () {
    expect(MacosFinderService.isValidRootPath('/'), isTrue);
    expect(MacosFinderService.isValidRootPath('/srv/app/logs'), isTrue);
    expect(MacosFinderService.isValidRootPath('srv/app'), isFalse);
    expect(MacosFinderService.isValidRootPath('/srv/../etc'), isFalse);
    expect(MacosFinderService.isValidRootPath('/srv/./etc'), isFalse);
    expect(MacosFinderService.isValidRootPath('/srv/\x00bad'), isFalse);
    expect(MacosFinderService.isValidRootPath('   '), isFalse);
  });

  test(
    'service delegates add, list, open, refresh, remove, and revoke',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'addLocation':
            return <String, Object?>{
              'domainId': 'sftp-srv-1-v1',
              'serverId': 'srv-1',
              'displayName': 'Prod Mac',
              'rootPath': '/srv/app',
            };
          case 'listLocations':
            return <Object?>[
              <String, Object?>{
                'domainId': 'sftp-srv-1-v1',
                'serverId': 'srv-1',
                'displayName': 'Prod Mac',
                'rootPath': '/srv/app',
              },
            ];
          case 'openInFinder':
          case 'refreshLocation':
          case 'removeLocation':
          case 'revokeServer':
            return true;
        }
        return null;
      });

      const service = MacosFinderService();
      final created = await service.enable(
        MacosFinderEnableRequest(
          config: sampleConfig(),
          rootPath: '/srv/app',
          password: 'pw',
        ),
      );
      expect(created.domainId, 'sftp-srv-1-v1');
      expect(created.rootPath, '/srv/app');

      final found = await service.locationForServer('srv-1');
      expect(found?.domainId, 'sftp-srv-1-v1');
      expect(await service.locationForServer('missing'), isNull);
      expect(await service.openInFinder('srv-1'), isTrue);
      expect(await service.refresh('srv-1'), isTrue);
      expect(await service.remove('srv-1'), isTrue);

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await service.revokeServerQuietly('srv-1');
      expect(calls.map((c) => c.method), [
        'addLocation',
        'listLocations',
        'listLocations',
        'openInFinder',
        'refreshLocation',
        'removeLocation',
        'revokeServer',
      ]);
    },
  );

  test('malformed platform location throws PlatformException', () {
    expect(
      () => MacosFinderLocation.fromPlatform({'domainId': 123}),
      throwsA(isA<PlatformException>()),
    );
  });
}
