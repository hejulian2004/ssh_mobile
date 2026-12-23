// Unit tests for Style-A automatic SemVer release version resolution.
import 'dart:io';

import 'package:test/test.dart';

import '../../tool/next_release_version.dart';

/// Verifies pubspec parsing, SemVer auto-increment, override validation, and CLI output.
void main() {
  group('parsePubspecVersion', () {
    test('extracts major, minor, and patch from pubspec version line', () {
      const content = '''
name: ssh_mobile
version: 1.0.0+1
''';
      final parsed = parsePubspecVersion(content);
      expect(parsed, equals((major: 1, minor: 0, patch: 0)));
    });

    test('accepts version without build metadata', () {
      final parsed = parsePubspecVersion('version: 2.3.4\n');
      expect(parsed, equals((major: 2, minor: 3, patch: 4)));
    });

    test('fails closed when version line is missing or malformed', () {
      expect(
        () => parsePubspecVersion('name: ssh_mobile\n'),
        throwsFormatException,
      );
      expect(
        () => parsePubspecVersion('version: 1.0\n'),
        throwsFormatException,
      );
    });
  });

  group('resolveNextReleaseVersion', () {
    test('starts at v1.0.1 when pubspec is 1.0.0 and no tags exist', () {
      final resolved = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.0.0+1\n',
        existingTags: const [],
        buildNumber: 7,
      );
      expect(resolved.tag, 'v1.0.1');
      expect(resolved.version, '1.0.1');
      expect(resolved.buildNumber, 7);
    });

    test('increments numerically past v1.0.10 and ignores unrelated tags', () {
      final resolved = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.0.0+1\n',
        existingTags: const [
          'v1.0.1',
          'v1.0.2',
          'v1.0.9',
          'v1.0.10',
          'v1.0.99-rc.1',
          'v1.0.foo',
          'v0.9.50',
          'v2.0.5',
          'nightly',
        ],
        buildNumber: 42,
      );
      expect(resolved.tag, 'v1.0.11');
      expect(resolved.version, '1.0.11');
      expect(resolved.buildNumber, 42);
    });

    test('resets patch line cleanly when pubspec major.minor advances', () {
      final resolved = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.1.0+1\n',
        existingTags: const ['v1.0.1', 'v1.0.25'],
        buildNumber: 3,
      );
      expect(resolved.tag, 'v1.1.1');
      expect(resolved.version, '1.1.1');
    });

    test('stays above pubspec base patch when existing tags are lower', () {
      final resolved = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.2.5+1\n',
        existingTags: const ['v1.2.1'],
        buildNumber: 9,
      );
      expect(resolved.tag, 'v1.2.6');
      expect(resolved.version, '1.2.6');
    });

    test('normalizes valid explicit override with or without leading v', () {
      final withoutV = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.0.0+1\n',
        existingTags: const ['v1.0.1'],
        buildNumber: 15,
        overrideVersion: ' 1.2.0 ',
      );
      expect(withoutV.tag, 'v1.2.0');
      expect(withoutV.version, '1.2.0');

      final withV = resolveNextReleaseVersion(
        pubspecContent: 'version: 1.0.0+1\n',
        existingTags: const ['v1.0.1'],
        buildNumber: 16,
        overrideVersion: 'v2.0.0',
      );
      expect(withV.tag, 'v2.0.0');
      expect(withV.version, '2.0.0');
    });

    test('rejects duplicate, malformed, or invalid build inputs', () {
      expect(
        () => resolveNextReleaseVersion(
          pubspecContent: 'version: 1.0.0+1\n',
          existingTags: const ['v1.0.2'],
          buildNumber: 5,
          overrideVersion: '1.0.2',
        ),
        throwsArgumentError,
      );
      for (final bad in const ['1.2', 'v01.0.0', 'v1.0.0-beta', 'v1.0.0;id']) {
        expect(
          () => resolveNextReleaseVersion(
            pubspecContent: 'version: 1.0.0+1\n',
            existingTags: const [],
            buildNumber: 5,
            overrideVersion: bad,
          ),
          throwsFormatException,
          reason: 'Expected malformed override $bad to throw',
        );
      }
      expect(
        () => resolveNextReleaseVersion(
          pubspecContent: 'version: 1.0.0+1\n',
          existingTags: const [],
          buildNumber: 0,
        ),
        throwsRangeError,
      );
    });
  });

  group('runNextReleaseVersionCli', () {
    test('writes resolved outputs to github-output file and stdout', () {
      final tempDir = Directory.systemTemp.createTempSync('release-ver-test-');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final pubspecFile = File('${tempDir.path}/pubspec.yaml')
        ..writeAsStringSync('name: ssh_mobile\nversion: 1.0.0+1\n');
      final tagsFile = File('${tempDir.path}/tags.txt')
        ..writeAsStringSync('v1.0.1\nv1.0.2\n');
      final outputFile = File('${tempDir.path}/github_output.txt');

      final lines = <String>[];
      final exitCode = runNextReleaseVersionCli([
        '--pubspec=${pubspecFile.path}',
        '--tags-file=${tagsFile.path}',
        '--build-number=18',
        '--github-output=${outputFile.path}',
      ], writeLine: lines.add);

      expect(exitCode, 0);
      expect(lines, ['tag=v1.0.3', 'version=1.0.3', 'build_number=18']);
      expect(outputFile.readAsStringSync().trim().split('\n'), [
        'tag=v1.0.3',
        'version=1.0.3',
        'build_number=18',
      ]);
    });

    test('returns usage exit code on unknown arguments', () {
      final errors = <String>[];
      final exitCode = runNextReleaseVersionCli(const [
        '--unknown',
      ], writeError: errors.add);
      expect(exitCode, 64);
      expect(errors.single, contains('Unknown argument'));
    });

    test(
      'returns non-zero exit code when override duplicates an existing tag',
      () {
        final tempDir = Directory.systemTemp.createTempSync('release-ver-dup-');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final pubspecFile = File('${tempDir.path}/pubspec.yaml')
          ..writeAsStringSync('name: ssh_mobile\nversion: 1.0.0+1\n');
        final tagsFile = File('${tempDir.path}/tags.txt')
          ..writeAsStringSync('v1.0.4\n');
        final errors = <String>[];

        final exitCode = runNextReleaseVersionCli([
          '--pubspec=${pubspecFile.path}',
          '--tags-file=${tagsFile.path}',
          '--override=v1.0.4',
        ], writeError: errors.add);

        expect(exitCode, 1);
        expect(errors.single, contains('v1.0.4'));
      },
    );

    test('reads git tags directly when no tags file is specified', () {
      final tempDir = Directory.systemTemp.createTempSync('release-ver-git-');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final pubspecFile = File('${tempDir.path}/pubspec.yaml')
        ..writeAsStringSync('name: ssh_mobile\nversion: 99.0.0+1\n');
      final lines = <String>[];

      final exitCode = runNextReleaseVersionCli([
        '--pubspec=${pubspecFile.path}',
        '--build-number=2',
      ], writeLine: lines.add);

      expect(exitCode, 0);
      expect(lines, ['tag=v99.0.1', 'version=99.0.1', 'build_number=2']);
    });
  });
}
