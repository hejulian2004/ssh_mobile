// Client support for page smoke.
import 'dart:io';

const _usage = 'Usage: dart run tool/page_smoke.dart [--list]';
const _separateSuites = {
  'android',
  'device',
  'golden',
  'integration',
  'manual',
  'windows',
};
final _widgetTest = RegExp(r'\btestWidgets\s*\(');

/// Discover and run the requested page smoke tests.
Future<void> main(List<String> args) async {
  if (args.length > 1 ||
      (args.isNotEmpty && args.single != '--list' && args.single != '--help')) {
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }
  if (args.contains('--help')) {
    stdout.writeln(_usage);
    return;
  }

  final root = Directory.fromUri(Platform.script.resolve('../'));
  final app = Directory.fromUri(root.uri.resolve('apps/ssh_mobile_full/'));
  final features = Directory.fromUri(root.uri.resolve('packages/features/'));
  if (!app.existsSync() || !features.existsSync()) {
    stderr.writeln('The Full App or Feature directories are missing.');
    exitCode = 66;
    return;
  }

  final packages =
      features
          .listSync(followLinks: false)
          .whereType<Directory>()
          .where(
            (directory) => directory.uri.pathSegments
                .where((segment) => segment.isNotEmpty)
                .last
                .startsWith('feature_'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final discovered = [
    for (final package in [app, ...packages])
      (directory: package, tests: _discover(package)),
  ];
  if (discovered.first.tests.isEmpty) {
    stderr.writeln('No Full App widget tests were discovered.');
    exitCode = 66;
    return;
  }

  final suites = discovered.where((suite) => suite.tests.isNotEmpty).toList();
  final count = suites.fold(0, (total, suite) => total + suite.tests.length);
  stdout.writeln(
    'Page smoke: $count widget test files in ${suites.length} packages.',
  );
  stdout.writeln(
    'Separate checks: real devices, OS pickers, live services, and goldens.',
  );
  final withoutSuites = discovered
      .where((suite) => suite.tests.isEmpty)
      .map((suite) => _relative(root, suite.directory))
      .toList();
  if (withoutSuites.isNotEmpty) {
    stdout.writeln('No standalone widget suites: ${withoutSuites.join(', ')}');
  }
  if (args.contains('--list')) {
    for (final suite in suites) {
      stdout.writeln(_relative(root, suite.directory));
      for (final test in suite.tests) {
        stdout.writeln('  $test');
      }
    }
    return;
  }

  final failed = <String>[];
  for (final suite in suites) {
    final package = _relative(root, suite.directory);
    stdout.writeln('\nRunning $package (${suite.tests.length} files)');
    try {
      final running = await Process.start(
        Platform.isWindows ? 'flutter.bat' : 'flutter',
        ['test', '--no-pub', '--reporter=expanded', ...suite.tests],
        workingDirectory: suite.directory.path,
        runInShell: Platform.isWindows,
        mode: ProcessStartMode.inheritStdio,
      );
      final result = await running.exitCode;
      if (result == 0) {
        stdout.writeln('PASS $package');
      } else {
        failed.add(package);
        stdout.writeln('FAIL $package (exit $result)');
      }
    } on ProcessException {
      stderr.writeln(
        'Could not launch Flutter for $package. Check the Flutter SDK and PATH.',
      );
      exitCode = 69;
      return;
    }
  }
  stdout.writeln(
    '\nPage smoke: ${suites.length - failed.length} passed, ${failed.length} failed.',
  );
  if (failed.isNotEmpty) {
    stdout.writeln('Failed packages: ${failed.join(', ')}');
    exitCode = 1;
  }
}

/// Collect runnable widget smoke tests from the selected roots.
List<String> _discover(Directory package) {
  final directory = Directory.fromUri(package.uri.resolve('test/'));
  if (!directory.existsSync()) return [];
  final tests = <String>[];

  /// Inspect a nested test entry during discovery.
  void visit(Directory folder) {
    for (final entry in folder.listSync(followLinks: false)) {
      final path = _relative(package, entry);
      if (entry is Directory) {
        if (!_separateSuites.contains(path.split('/').last)) visit(entry);
      } else if (entry is File &&
          path.endsWith('_test.dart') &&
          _widgetTest.hasMatch(entry.readAsStringSync())) {
        tests.add(path);
      }
    }
  }

  visit(directory);
  return tests..sort();
}

/// Report a path relative to the checkout.
String _relative(Directory base, FileSystemEntity item) {
  return item.path
      .substring(base.path.length)
      .replaceAll(Platform.pathSeparator, '/')
      .replaceFirst(RegExp(r'^/'), '')
      .replaceFirst(RegExp(r'/$'), '');
}
