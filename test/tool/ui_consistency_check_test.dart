import 'dart:io';

import '../../tool/check_ui_consistency.dart';

void main() {
  _testViolationsAreDetected();
  _testInlineIgnoresAreRespected();
  _testAppUiAndGeneratedFilesAreExcluded();
  _testCleanWorkspacePasses();
  _testStrictModeFailsOnViolations();
  stdout.writeln('UI consistency checker tests passed.');
}

/// Verify strict mode reports a failing exit status for violations.
void _testStrictModeFailsOnViolations() {
  final root = Directory.systemTemp.createTempSync('ssh_mobile_ui_check_');
  try {
    _writeFile(
      root,
      'apps/example/lib/page.dart',
      "final label = Text('Title');",
    );
    final checker = Platform.script
        .resolve('../../tool/check_ui_consistency.dart')
        .toFilePath();
    final report = Process.runSync(Platform.resolvedExecutable, [
      checker,
      '--report-only',
    ], workingDirectory: root.path);
    _expect(report.exitCode == 0, 'Report mode should remain informational');
    final strict = Process.runSync(Platform.resolvedExecutable, [
      checker,
      '--strict',
    ], workingDirectory: root.path);
    _expect(strict.exitCode == 1, 'Strict mode should fail on violations');
    final strictValues = Process.runSync(Platform.resolvedExecutable, [
      checker,
      '--strict-values',
    ], workingDirectory: root.path);
    _expect(
      strictValues.exitCode == 1,
      'Strict value mode should reject raw copy',
    );
    _writeFile(
      root,
      'apps/other/lib/page.dart',
      "// ui-consistency: allow raw-ui-copy: Fixed fixture label.\n"
          "final label = Text('Fixture', style: TextStyle(fontSize: 18));",
    );
    final scoped = runUiConsistencyCheck(repositoryRoot: root);
    _expect(
      scoped.violations
              .where((v) => v.file.startsWith('apps/other/'))
              .single
              .rule ==
          'disallowed-raw-font-size',
      'A copy exception must leave typography checks active',
    );
    File('${root.path}/apps/other/lib/page.dart').deleteSync();

    _writeFile(root, 'tool/ui_consistency_baseline.json', '{}');
    final added = Process.runSync(Platform.resolvedExecutable, [
      checker,
      '--check-baseline',
    ], workingDirectory: root.path);
    _expect(added.exitCode == 1, 'Baseline mode should reject a new finding');
    _writeFile(
      root,
      'tool/ui_consistency_baseline.json',
      '{"apps/example/lib/page.dart:raw-ui-copy": 1}',
    );
    final recorded = Process.runSync(Platform.resolvedExecutable, [
      checker,
      '--check-baseline',
    ], workingDirectory: root.path);
    _expect(
      recorded.exitCode == 0,
      'Baseline mode should accept recorded findings',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}

void _testViolationsAreDetected() {
  final root = Directory.systemTemp.createTempSync('ssh_mobile_ui_check_');
  try {
    _writeFile(root, 'packages/features/feature_foo/lib/bad_widget.dart', '''
import 'package:flutter/material.dart';

class BadWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircularProgressIndicator(strokeWidth: 2),
        AlertDialog(title: Text('Hi')),
        Icon(Icons.error, color: Colors.red),
        ColoredBox(color: Color(0xFF123456)),
        Padding(padding: EdgeInsets.all(13), child: Text('Test', style: TextStyle(fontSize: 18))),
      ],
    );
  }
}
''');

    final report = runUiConsistencyCheck(repositoryRoot: root);
    _expect(report.scannedFiles == 1, 'Should scan 1 file');
    _expect(report.hasViolations, 'Should detect violations');
    _expect(
      report.violations.length >= 4,
      'Should detect at least 4 violations',
    );

    final rules = report.violations.map((v) => v.rule).toSet();
    _expect(rules.contains('raw-ui-copy'), 'Should detect inline UI copy');
    _expect(
      report.violations.where((v) => v.rule == 'raw-ui-color').length == 2,
      'Should detect Material and hexadecimal colors',
    );
    _expect(
      rules.contains('disallowed-circular-progress'),
      'Should detect circular progress',
    );
    _expect(
      rules.contains('disallowed-alert-dialog'),
      'Should detect alert dialog',
    );
    _expect(
      rules.contains('disallowed-magic-spacing'),
      'Should detect magic spacing 13',
    );
    _expect(
      rules.contains('disallowed-raw-font-size'),
      'Should detect raw font size 18',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}

void _testInlineIgnoresAreRespected() {
  final root = Directory.systemTemp.createTempSync('ssh_mobile_ui_check_');
  try {
    _writeFile(
      root,
      'packages/features/feature_foo/lib/ignored_widget.dart',
      '''
import 'package:flutter/material.dart';

class IgnoredWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ui-consistency: allow
        CircularProgressIndicator(),
        // ignore: ui_consistency
        AlertDialog(title: Text('Allowed')),
      ],
    );
  }
}
''',
    );

    final report = runUiConsistencyCheck(repositoryRoot: root);
    _expect(report.scannedFiles == 1, 'Should scan 1 file');
    _expect(
      !report.hasViolations,
      'Violations with inline ignore comments should be skipped',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}

void _testAppUiAndGeneratedFilesAreExcluded() {
  final root = Directory.systemTemp.createTempSync('ssh_mobile_ui_check_');
  try {
    // In app_ui, standard primitives like CircularProgressIndicator are allowed
    _writeFile(
      root,
      'packages/core/app_ui/lib/src/widgets/app_loading.dart',
      '''
import 'package:flutter/material.dart';
class AppLoadingIndicator extends StatelessWidget {
  Widget build(BuildContext context) => CircularProgressIndicator();
}
''',
    );

    // Generated files are excluded
    _writeFile(root, 'packages/features/feature_foo/lib/gen.g.dart', '''
import 'package:flutter/material.dart';
final x = CircularProgressIndicator();
''');

    // Test files are excluded from product consistency check
    _writeFile(root, 'packages/features/feature_foo/test/widget_test.dart', '''
import 'package:flutter/material.dart';
void main() { final x = CircularProgressIndicator(); }
''');

    final report = runUiConsistencyCheck(repositoryRoot: root);
    _expect(
      report.violations.isEmpty,
      'app_ui, generated and test files should be excluded',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}

void _testCleanWorkspacePasses() {
  final root = Directory.systemTemp.createTempSync('ssh_mobile_ui_check_');
  try {
    _writeFile(root, 'packages/features/feature_foo/lib/clean_widget.dart', '''
import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';

class CleanWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final typography = context.typography;
    final spacing = context.spacing;

    return AppPageSurface(
      child: Column(
        children: [
          AppLoadingIndicator(),
          Text(strings.title, style: typography.pageTitle),
          SizedBox(height: spacing.md),
        ],
      ),
    );
  }
}
''');

    final report = runUiConsistencyCheck(repositoryRoot: root);
    _expect(report.scannedFiles == 1, 'Should scan 1 file');
    _expect(
      !report.hasViolations,
      'Clean widget adhering to app_ui should pass',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}

void _writeFile(Directory root, String relativePath, String content) {
  final file = File(
    '${root.path}${Platform.pathSeparator}${relativePath.replaceAll('/', Platform.pathSeparator)}',
  );
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
