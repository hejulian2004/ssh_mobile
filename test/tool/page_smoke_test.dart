// Regression coverage for page smoke.
import 'dart:io';

import 'package:test/test.dart';

/// Exercise page smoke behavior and failure cases.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('page-smoke-test-');
    final source = File.fromUri(
      Directory.current.uri.resolve('tool/page_smoke.dart'),
    );
    final tools = Directory.fromUri(root.uri.resolve('tool/'));
    await tools.create();
    await source.copy(File.fromUri(tools.uri.resolve('page_smoke.dart')).path);
    await _write(
      root,
      'apps/ssh_mobile_full/test/app/shell_test.dart',
      _widget,
    );
    await _write(
      root,
      'apps/ssh_mobile_full/test/golden/image_test.dart',
      _widget,
    );
    await _write(
      root,
      'apps/ssh_mobile_full/test/app/golden/nested_image_test.dart',
      _widget,
    );
    await _write(
      root,
      'apps/ssh_mobile_full/test/device/device_test.dart',
      _widget,
    );
    await _write(
      root,
      'packages/features/feature_sftp/test/browser_test.dart',
      _widget,
    );
    await _write(
      root,
      'packages/features/feature_sftp/test/parser_test.dart',
      'void main() { test("parse", () {}); }',
    );
    await Directory.fromUri(
      root.uri.resolve('packages/features/feature_without_widgets/'),
    ).create();
  });

  tearDown(() => root.delete(recursive: true));

  test('lists widget suites without launching Flutter', () async {
    final result = await _run(root, ['--list']);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('test/app/shell_test.dart'));
    expect(result.stdout, contains('test/browser_test.dart'));
    expect(result.stdout, isNot(contains('image_test.dart')));
    expect(result.stdout, isNot(contains('nested_image_test.dart')));
    expect(result.stdout, isNot(contains('device_test.dart')));
    expect(result.stdout, isNot(contains('parser_test.dart')));
    expect(
      result.stdout,
      contains(
        'No standalone widget suites: packages/features/feature_without_widgets',
      ),
    );
  });

  test('a failing package still allows later packages to be tested', () async {
    final bin = Directory.fromUri(root.uri.resolve('bin/'));
    await bin.create();
    final flutter = await _write(
      root,
      Platform.isWindows ? 'bin/flutter.bat' : 'bin/flutter',
      Platform.isWindows
          ? '@echo off\necho %*\nif exist test\\app exit /b 5\nexit /b 0\n'
          : '#!/bin/sh\nprintf "%s\\n" "\$*"\nif [ -d test/app ]; then exit 5; fi\nexit 0\n',
    );
    if (!Platform.isWindows) {
      expect((await Process.run('chmod', ['+x', flutter.path])).exitCode, 0);
    }
    final result = await _run(root, [], path: bin.path);
    expect(result.exitCode, 1);
    expect(result.stdout, contains('FAIL apps/ssh_mobile_full'));
    expect(result.stdout, contains('PASS packages/features/feature_sftp'));
    expect(result.stdout, contains('--no-pub'));
  });

  test('rejects unknown options', () async {
    final result = await _run(root, ['--unknown']);
    expect(result.exitCode, 64);
    expect(result.stderr, contains('--list'));
  });
}

const _widget = 'void main() { testWidgets("opens page", (tester) async {}); }';

/// Create a smoke-test fixture in the temporary workspace.
Future<File> _write(Directory root, String path, String content) async {
  final file = File.fromUri(root.uri.resolve(path));
  await file.parent.create(recursive: true);
  return file.writeAsString(content);
}

/// Run the smoke tool against the isolated fixture workspace.
Future<ProcessResult> _run(
  Directory root,
  List<String> arguments, {
  String? path,
}) => Process.run(Platform.resolvedExecutable, [
  File.fromUri(root.uri.resolve('tool/page_smoke.dart')).path,
  ...arguments,
], environment: path == null ? null : {'PATH': path});
