// Resolves the next monotonically increasing SemVer tag for GitHub Releases.
import 'dart:io';

/// Resolved SemVer release coordinates exported to CI jobs.
typedef ReleaseVersion = ({String tag, String version, int buildNumber});

/// Parsed base SemVer triplet from pubspec.yaml.
typedef SemVerTriplet = ({int major, int minor, int patch});

final _pubspecVersionPattern = RegExp(
  r'^\s*version:\s*(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:\+[0-9]+)?\s*$',
  multiLine: true,
);

final _strictSemVerPattern = RegExp(
  r'^v?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$',
);

/// Parses the base `major.minor.patch` triplet from a Flutter `pubspec.yaml`.
SemVerTriplet parsePubspecVersion(String pubspecContent) {
  final match = _pubspecVersionPattern.firstMatch(pubspecContent);
  if (match == null) {
    throw const FormatException(
      'Missing or invalid semantic version line in pubspec.yaml.',
    );
  }
  return (
    major: int.parse(match.group(1)!),
    minor: int.parse(match.group(2)!),
    patch: int.parse(match.group(3)!),
  );
}

/// Computes the next `v<major>.<minor>.<patch>` release version (Style A).
ReleaseVersion resolveNextReleaseVersion({
  required String pubspecContent,
  required Iterable<String> existingTags,
  int buildNumber = 1,
  String? overrideVersion,
}) {
  if (buildNumber < 1) {
    throw RangeError.value(buildNumber, 'buildNumber', 'Must be at least 1.');
  }
  final trimmedTags = existingTags.map((tag) => tag.trim()).toSet();
  final trimmedOverride = overrideVersion?.trim() ?? '';
  if (trimmedOverride.isNotEmpty) {
    return _resolveOverride(trimmedOverride, trimmedTags, buildNumber);
  }
  final base = parsePubspecVersion(pubspecContent);
  final linePattern = RegExp(
    '^v${base.major}\\.${base.minor}\\.(0|[1-9][0-9]*)\$',
  );
  var highestPatch = base.patch;
  for (final tag in trimmedTags) {
    final match = linePattern.firstMatch(tag);
    if (match == null) continue;
    final candidate = int.parse(match.group(1)!);
    if (candidate > highestPatch) highestPatch = candidate;
  }
  final version = '${base.major}.${base.minor}.${highestPatch + 1}';
  return (tag: 'v$version', version: version, buildNumber: buildNumber);
}

/// Validates and normalizes a manual SemVer override against existing tags.
ReleaseVersion _resolveOverride(
  String rawOverride,
  Set<String> existingTags,
  int buildNumber,
) {
  final match = _strictSemVerPattern.firstMatch(rawOverride);
  if (match == null) {
    throw FormatException('Invalid SemVer override: "$rawOverride".');
  }
  final version = '${match.group(1)}.${match.group(2)}.${match.group(3)}';
  final tag = 'v$version';
  if (existingTags.contains(tag)) {
    throw ArgumentError('Release tag $tag already exists.');
  }
  return (tag: tag, version: version, buildNumber: buildNumber);
}

/// Parses CLI options for the release version helper.
({
  String pubspecPath,
  String? tagsFilePath,
  int buildNumber,
  String? overrideVersion,
  String? githubOutputPath,
})
_parseArgs(List<String> args) {
  var pubspecPath = 'apps/ssh_mobile_full/pubspec.yaml';
  String? tagsFilePath;
  var buildNumber = 1;
  String? overrideVersion;
  String? githubOutputPath;

  for (final arg in args) {
    if (arg.startsWith('--pubspec=')) {
      pubspecPath = arg.substring('--pubspec='.length);
    } else if (arg.startsWith('--tags-file=')) {
      tagsFilePath = arg.substring('--tags-file='.length);
    } else if (arg.startsWith('--build-number=')) {
      buildNumber = int.parse(arg.substring('--build-number='.length));
    } else if (arg.startsWith('--override=')) {
      overrideVersion = arg.substring('--override='.length);
    } else if (arg.startsWith('--github-output=')) {
      githubOutputPath = arg.substring('--github-output='.length);
    } else {
      throw FormatException('Unknown argument: $arg');
    }
  }
  return (
    pubspecPath: pubspecPath,
    tagsFilePath: tagsFilePath,
    buildNumber: buildNumber,
    overrideVersion: overrideVersion,
    githubOutputPath: githubOutputPath,
  );
}

/// Reads existing `v*` Git tags from a file or from `git tag -l v*`.
List<String> _loadExistingTags(String? tagsFilePath) {
  if (tagsFilePath != null) {
    return File(tagsFilePath).readAsLinesSync();
  }
  final result = Process.runSync('git', const ['tag', '-l', 'v*']);
  if (result.exitCode != 0) {
    throw ProcessException(
      'git',
      const ['tag', '-l', 'v*'],
      '${result.stderr}',
      result.exitCode,
    );
  }
  return (result.stdout as String).split('\n');
}

/// Executes the CLI entrypoint and returns a POSIX exit code.
int runNextReleaseVersionCli(
  List<String> args, {
  void Function(String line)? writeLine,
  void Function(String line)? writeError,
}) {
  final out = writeLine ?? stdout.writeln;
  final err = writeError ?? stderr.writeln;
  try {
    final options = _parseArgs(args);
    final pubspecContent = File(options.pubspecPath).readAsStringSync();
    final tags = _loadExistingTags(options.tagsFilePath);
    final resolved = resolveNextReleaseVersion(
      pubspecContent: pubspecContent,
      existingTags: tags,
      buildNumber: options.buildNumber,
      overrideVersion: options.overrideVersion,
    );
    final lines = [
      'tag=${resolved.tag}',
      'version=${resolved.version}',
      'build_number=${resolved.buildNumber}',
    ];
    for (final line in lines) {
      out(line);
    }
    if (options.githubOutputPath != null &&
        options.githubOutputPath!.isNotEmpty) {
      File(
        options.githubOutputPath!,
      ).writeAsStringSync('${lines.join('\n')}\n', mode: FileMode.append);
    }
    return 0;
  } on FormatException catch (error) {
    err(error.message);
    return 64;
  } on Object catch (error) {
    err('$error');
    return 1;
  }
}

/// CLI entrypoint used by `.github/workflows/release.yml`.
void main(List<String> args) {
  exitCode = runNextReleaseVersionCli(args);
}
