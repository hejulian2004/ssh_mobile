// Verifies Flow Link's dependency manifest and Dart source files exclude all
// SSH, terminal, AI, SFTP, monitoring, WebView, and screen-share packages.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _forbiddenPackages = <String>[
  'ssh_core',
  'dartssh2',
  'feature_terminal',
  'feature_connection',
  'feature_sftp',
  'feature_ai',
  'feature_rag',
  'feature_mcp',
  'feature_monitoring',
  'feature_system_admin',
  'feature_playbook',
  'feature_webview',
  'feature_screen_share',
  'realtime_media',
  'realtime_media_android',
  'realtime_media_windows',
  'nearby_bluetooth',
  'android_server_widgets',
  'ssh_mobile',
];

/// Runs the test suite.
void main() {
  test('pubspec and lib exclude all forbidden workspace packages', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final forbidden in _forbiddenPackages) {
      expect(
        RegExp('^\\s+$forbidden:', multiLine: true).hasMatch(pubspec),
        isFalse,
        reason: 'Flow Link pubspec must not depend on $forbidden',
      );
    }

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final forbidden in _forbiddenPackages) {
        expect(
          source.contains("package:$forbidden/"),
          isFalse,
          reason: '${entity.path} must not import $forbidden',
        );
      }
      expect(
        source.contains('/src/'),
        isFalse,
        reason: '${entity.path} must not import another package /src/',
      );
    }
  });
}
