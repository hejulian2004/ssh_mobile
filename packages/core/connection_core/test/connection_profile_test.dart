import 'package:connection_core/connection_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Connection IDs reject non-canonical whitespace variants', () {
    expect(
      () => ConnectionConfig(
        id: ' server-1 ',
        name: 'Server',
        host: 'example.com',
        username: 'root',
      ),
      throwsArgumentError,
    );
  });

  test(
    'ConnectionConfig JSON and copyWith keep credentials out of structure',
    () {
      final source =
          ConnectionConfig(
              id: 'server-1',
              name: 'Production',
              host: 'example.com',
              username: 'gary',
            )
            ..password = 'not-for-json'
            ..privateKey = 'not-for-json-either'
            ..hostKeyFingerprint = 'SHA256:fingerprint';

      final json = source.toJson();
      expect(json, isNot(contains('password')));
      expect(json, isNot(contains('privateKey')));

      final restored = ConnectionConfig.fromJson(json);
      expect(restored.password, isNull);
      expect(restored.privateKey, isNull);
      expect(restored.hostKeyFingerprint, source.hostKeyFingerprint);

      final moved = source.copyWith(host: 'other.example.com');
      expect(moved.hostKeyFingerprint, isNull);
      expect(moved.password, source.password);
      expect(moved.privateKey, source.privateKey);
    },
  );

  test('routing edits preserve trust only for the original endpoint', () {
    final original =
        ConnectionConfig(
            id: 'sample',
            name: 'Sample',
            host: 'sample.example',
            username: 'user',
          )
          ..hostKeyFingerprint = 'SHA256:fixture'
          ..hostKeyAlgorithm = 'ssh-ed25519'
          ..hostKeyTrustedAt = DateTime.utc(2026);

    final routed = original.copyWith(
      edit: (changes) {
        changes.outboundNetworkMode = SshOutboundNetworkMode.specificInterface;
        changes.outboundInterfaceName = 'fixture-interface';
      },
    );
    expect(original.outboundNetworkMode, SshOutboundNetworkMode.followGlobal);
    expect(routed.hostKeyFingerprint, original.hostKeyFingerprint);
    expect(routed.hostKeyTrustedAt, original.hostKeyTrustedAt);
    final restored = ConnectionConfig.fromJson(routed.toJson());
    expect(restored.outboundInterfaceName, routed.outboundInterfaceName);
    expect(restored.outboundNetworkMode, routed.outboundNetworkMode);
    final moved = restored.copyWith(edit: (changes) => changes.port = 2222);
    expect(moved.hostKeyAlgorithm, isNull);
    expect(moved.hostKeyTrustedAt, isNull);
    expect(moved.hostKeyFingerprint, isNull);
    expect(moved.outboundInterfaceName, routed.outboundInterfaceName);
  });

  test('Windows profile cannot retain tmux launch mode', () {
    final profile =
        ConnectionProfile(
            id: 'server-2',
            name: 'Windows',
            host: 'win.example.com',
            username: 'administrator',
          )
          ..serverPlatform = ServerPlatform.windows
          ..launchMode = TerminalLaunchMode.tmux;

    expect(profile.launchMode, TerminalLaunchMode.tmux);
    final restored = ConnectionProfile.fromJson(profile.toJson());
    expect(restored.launchMode, TerminalLaunchMode.ssh);
  });
}
