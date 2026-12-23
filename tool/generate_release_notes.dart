// Generates structured Chinese GitHub Release Notes from Git commit history.
import 'dart:io';

/// Single commit summary included in release notes.
typedef ReleaseCommit = ({String sha, String subject});

/// Metadata describing a release to summarize.
typedef ReleaseNotesMetadata = ({
  String tag,
  String version,
  int buildNumber,
  String targetSha,
  String? previousTag,
  String? prNumber,
  String? prTitle,
});

/// Semantic change bucket rendered in release notes.
enum ReleaseChangeKind { added, fixed, other }

final _conventionalPattern = RegExp(r'^([a-zA-Z]+)(?:\(([^)]+)\))?!?:\s*(.+)$');

/// Classifies a commit subject into added, fixed, or other release buckets.
({ReleaseChangeKind kind, String label}) classifyReleaseCommit(String subject) {
  final trimmed = subject.trim();
  final match = _conventionalPattern.firstMatch(trimmed);
  if (match == null) {
    return (kind: ReleaseChangeKind.other, label: trimmed);
  }
  final type = match.group(1)!.toLowerCase();
  final scope = match.group(2)?.trim() ?? '';
  final summary = match.group(3)!.trim();
  final label = scope.isEmpty ? summary : '**$scope**: $summary';
  final kind = switch (type) {
    'feat' => ReleaseChangeKind.added,
    'fix' => ReleaseChangeKind.fixed,
    _ => ReleaseChangeKind.other,
  };
  return (kind: kind, label: label);
}

/// Formats explicit Chinese release notes highlighting new features and fixes.
String buildReleaseNotes(
  ReleaseNotesMetadata meta,
  Iterable<ReleaseCommit> commits,
) {
  final added = <String>[];
  final fixed = <String>[];
  final other = <String>[];
  final seen = <String>{};

  /// Classifies and deduplicates one non-merge commit into its target bucket.
  void record(ReleaseCommit commit) {
    final subject = commit.subject.trim();
    if (subject.isEmpty || _isMergeSubject(subject) || !seen.add(subject)) {
      return;
    }
    final shortSha = commit.sha.length > 8
        ? commit.sha.substring(0, 8)
        : commit.sha;
    final classified = classifyReleaseCommit(subject);
    final bullet = '- ${classified.label} (`$shortSha`)';
    switch (classified.kind) {
      case ReleaseChangeKind.added:
        added.add(bullet);
      case ReleaseChangeKind.fixed:
        fixed.add(bullet);
      case ReleaseChangeKind.other:
        other.add(bullet);
    }
  }

  for (final commit in commits) {
    record(commit);
  }
  if (added.isEmpty && fixed.isEmpty && other.isEmpty) {
    final fallbackTitle = meta.prTitle?.trim() ?? '';
    if (fallbackTitle.isNotEmpty) {
      record((sha: meta.targetSha, subject: fallbackTitle));
    }
  }

  final out = StringBuffer()..writeln('## SSH Mobile ${meta.tag}');
  _appendSection(out, '### 新增内容', added);
  _appendSection(out, '### 问题修复', fixed);
  _appendSection(out, '### 其他变更', other);

  final prNumber = meta.prNumber?.trim() ?? '';
  final prTitle = meta.prTitle?.trim() ?? '';
  if (prNumber.isNotEmpty && prTitle.isNotEmpty) {
    _appendSection(out, '### 关联 PR', ['- #$prNumber $prTitle']);
  }

  final infoLines = <String>[
    '- 版本：`${meta.version}+${meta.buildNumber}`',
    '- 提交：`${meta.targetSha}`',
    if ((meta.previousTag?.trim() ?? '').isNotEmpty)
      '- 基线版本：`${meta.previousTag!.trim()}`',
    '- Windows：直接运行 `ssh-mobile-${meta.tag}-windows-x64.msi` 安装或覆盖升级。',
    '- macOS：打开 `ssh-mobile-${meta.tag}-macos.dmg` 将 `ssh_mobile.app` 拖入 `Applications`；未公证包首次运行如被 Gatekeeper 提示，可执行 `xattr -dr com.apple.quarantine /Applications/ssh_mobile.app`。',
  ];
  _appendSection(out, '### 构建与安装说明', infoLines);
  return out.toString();
}

/// Returns true for Git-generated merge commit titles that add no user value.
bool _isMergeSubject(String subject) =>
    subject.startsWith('Merge pull request #') ||
    subject.startsWith('Merge branch ');

/// Appends a Markdown section when [items] is non-empty.
void _appendSection(StringBuffer out, String heading, List<String> items) {
  if (items.isEmpty) return;
  out
    ..writeln()
    ..writeln(heading);
  for (final item in items) {
    out.writeln(item);
  }
}

/// Parsed CLI options for release notes generation.
typedef _CliOptions = ({
  String tag,
  String version,
  int buildNumber,
  String targetSha,
  String? prNumber,
  String? prTitle,
  String? prBaseSha,
  String? commitsFile,
  String? outputPath,
});

/// Parses required and optional flags for the release notes CLI.
_CliOptions _parseArgs(List<String> args) {
  String? tag;
  String? version;
  int? buildNumber;
  String? targetSha;
  String? prNumber;
  String? prTitle;
  String? prBaseSha;
  String? commitsFile;
  String? outputPath;

  for (final arg in args) {
    if (arg.startsWith('--tag=')) {
      tag = arg.substring('--tag='.length);
    } else if (arg.startsWith('--version=')) {
      version = arg.substring('--version='.length);
    } else if (arg.startsWith('--build-number=')) {
      buildNumber = int.parse(arg.substring('--build-number='.length));
    } else if (arg.startsWith('--target-sha=')) {
      targetSha = arg.substring('--target-sha='.length);
    } else if (arg.startsWith('--pr-number=')) {
      prNumber = arg.substring('--pr-number='.length);
    } else if (arg.startsWith('--pr-title=')) {
      prTitle = arg.substring('--pr-title='.length);
    } else if (arg.startsWith('--pr-base-sha=')) {
      prBaseSha = arg.substring('--pr-base-sha='.length);
    } else if (arg.startsWith('--commits-file=')) {
      commitsFile = arg.substring('--commits-file='.length);
    } else if (arg.startsWith('--output=')) {
      outputPath = arg.substring('--output='.length);
    } else {
      throw FormatException('Unknown argument: $arg');
    }
  }
  if (tag == null ||
      tag.isEmpty ||
      version == null ||
      version.isEmpty ||
      buildNumber == null ||
      targetSha == null ||
      targetSha.isEmpty) {
    throw const FormatException(
      'Missing required --tag, --version, --build-number, or --target-sha.',
    );
  }
  return (
    tag: tag,
    version: version,
    buildNumber: buildNumber,
    targetSha: targetSha,
    prNumber: prNumber,
    prTitle: prTitle,
    prBaseSha: prBaseSha,
    commitsFile: commitsFile,
    outputPath: outputPath,
  );
}

/// Finds the latest reachable `v*` tag before [targetSha], if one exists.
String? _findPreviousReleaseTag(String targetSha) {
  final result = Process.runSync('git', [
    'describe',
    '--tags',
    '--abbrev=0',
    '--match',
    'v*',
    '$targetSha^',
  ]);
  if (result.exitCode != 0) return null;
  final tag = (result.stdout as String).trim();
  return tag.isEmpty ? null : tag;
}

/// Parses tab-separated `<sha>\t<subject>` commit lines.
List<ReleaseCommit> _parseCommitLines(Iterable<String> lines) {
  final commits = <ReleaseCommit>[];
  for (final raw in lines) {
    final line = raw.trimRight();
    final tab = line.indexOf('\t');
    if (tab <= 0) continue;
    commits.add((
      sha: line.substring(0, tab),
      subject: line.substring(tab + 1),
    ));
  }
  return commits;
}

/// Loads release commits either from a fixture file or from Git history.
({String? previousTag, List<ReleaseCommit> commits}) _loadCommits(
  _CliOptions options,
) {
  if (options.commitsFile != null && options.commitsFile!.isNotEmpty) {
    return (
      previousTag: null,
      commits: _parseCommitLines(File(options.commitsFile!).readAsLinesSync()),
    );
  }
  final previousTag = _findPreviousReleaseTag(options.targetSha);
  final base = previousTag ?? (options.prBaseSha?.trim() ?? '');
  final gitArgs = base.isNotEmpty
      ? ['log', '--no-merges', '--format=%H\t%s', '$base..${options.targetSha}']
      : [
          'log',
          '--no-merges',
          '-n',
          '20',
          '--format=%H\t%s',
          options.targetSha,
        ];
  final result = Process.runSync('git', gitArgs);
  if (result.exitCode != 0) {
    throw ProcessException('git', gitArgs, '${result.stderr}', result.exitCode);
  }
  return (
    previousTag: previousTag,
    commits: _parseCommitLines((result.stdout as String).split('\n')),
  );
}

/// Runs the release notes CLI and returns a POSIX exit code.
int runGenerateReleaseNotesCli(
  List<String> args, {
  void Function(String content)? writeOutput,
  void Function(String line)? writeError,
}) {
  final err = writeError ?? stderr.writeln;
  try {
    final options = _parseArgs(args);
    final loaded = _loadCommits(options);
    final notes = buildReleaseNotes((
      tag: options.tag,
      version: options.version,
      buildNumber: options.buildNumber,
      targetSha: options.targetSha,
      previousTag: loaded.previousTag,
      prNumber: options.prNumber,
      prTitle: options.prTitle,
    ), loaded.commits);
    if (options.outputPath != null && options.outputPath!.isNotEmpty) {
      File(options.outputPath!).writeAsStringSync(notes);
    } else if (writeOutput != null) {
      writeOutput(notes);
    } else {
      stdout.write(notes);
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

/// CLI entrypoint invoked by `.github/workflows/release.yml`.
void main(List<String> args) {
  exitCode = runGenerateReleaseNotesCli(args);
}
