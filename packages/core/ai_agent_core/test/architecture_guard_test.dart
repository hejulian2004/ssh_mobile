import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('ai_agent_core stays pure Dart without Flutter or feature imports', () {
    final forbiddenImports = [
      'package:flutter/',
      'package:app_core/',
      'package:ssh_core/',
      'package:connection_core/',
      'package:feature_',
      'package:drift/',
      'package:drift_flutter/',
    ];

    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('sdk: flutter')));
    expect(pubspec, isNot(contains('flutter_test')));

    final libDir = Directory('lib');
    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(dartFiles, isNotEmpty);

    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      for (final forbidden in forbiddenImports) {
        expect(
          content,
          isNot(contains(forbidden)),
          reason: '${file.path} must not depend on $forbidden',
        );
      }
      // protoc owns the layout of the generated V1 bindings. All dependency
      // constraints above still apply to these files.
      if (content.startsWith('// This is a generated file - do not edit.') &&
          RegExp(
            r'/cloud_agent\.pb(enum|json)?\.dart$',
          ).hasMatch(file.uri.path)) {
        continue;
      }
      final lineCount = content.split('\n').length;
      expect(
        lineCount,
        lessThanOrEqualTo(500),
        reason: '${file.path} exceeds 500 lines ($lineCount)',
      );
    }
  });
}
