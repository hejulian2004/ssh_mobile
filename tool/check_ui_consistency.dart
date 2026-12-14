import 'dart:convert';
import 'dart:io';

/// UI 一致性违规条目。
final class UiConsistencyViolation {
  const UiConsistencyViolation({
    required this.file,
    required this.line,
    required this.rule,
    required this.snippet,
    required this.suggestion,
  });

  final String file;
  final int line;
  final String rule;
  final String snippet;
  final String suggestion;

  @override
  String toString() => '$file:$line: [$rule] $snippet -> $suggestion';
}

/// UI 一致性扫描结果报告。
final class UiConsistencyReport {
  const UiConsistencyReport({
    required this.scannedFiles,
    required this.violations,
  });

  final int scannedFiles;
  final List<UiConsistencyViolation> violations;

  bool get hasViolations => violations.isNotEmpty;

  Map<String, int> get violationCountsByRule {
    final counts = <String, int>{};
    for (final v in violations) {
      counts[v.rule] = (counts[v.rule] ?? 0) + 1;
    }
    return counts;
  }
}

/// UI 一致性规则定义。
final class UiConsistencyRule {
  const UiConsistencyRule({
    required this.id,
    required this.pattern,
    required this.suggestion,
  });

  final String id;
  final Pattern pattern;
  final String suggestion;
}

/// 默认启用的 Design System 违规模式规则集。
final List<UiConsistencyRule> standardUiConsistencyRules = [
  UiConsistencyRule(
    id: 'raw-ui-copy',
    pattern: RegExp(
      r'''\b(?:(?:Text|Text\.rich|TextSpan)\s*\(\s*|(?:tooltip|labelText|hintText|semanticsLabel|helperText|errorText)\s*:\s*)['"][^'"]*[A-Za-z\u3400-\u9fff]''',
    ),
    suggestion: 'Use the owning App or Feature localization catalog',
  ),
  UiConsistencyRule(
    id: 'raw-ui-color',
    pattern: RegExp(
      r'\b(?:Color\s*\(\s*0x[0-9a-fA-F]+|Colors\.(?!transparent\b)\w+)',
    ),
    suggestion: 'Use ColorScheme or the applicable app_ui semantic color',
  ),
  UiConsistencyRule(
    id: 'disallowed-alert-dialog',
    pattern: RegExp(r'\bAlertDialog\s*\('),
    suggestion:
        'Use AppDialog / AppConfirmDialog / AppErrorDialog instead of raw AlertDialog',
  ),
  UiConsistencyRule(
    id: 'disallowed-show-dialog',
    pattern: RegExp(
      r'(?<!AppConfirmDialog\.)(?<!AppErrorDialog\.)(?<!AppDialog\.)\bshowDialog\s*\(',
    ),
    suggestion:
        'Use AppDialog.show / AppConfirmDialog.show / AppErrorDialog.show instead of raw showDialog',
  ),
  UiConsistencyRule(
    id: 'disallowed-circular-progress',
    pattern: RegExp(r'\bCircularProgressIndicator\s*\('),
    suggestion:
        'Use AppLoadingIndicator / AppInlineProgress / AppSkeletonizer instead of raw CircularProgressIndicator',
  ),
  UiConsistencyRule(
    id: 'disallowed-magic-spacing',
    pattern: RegExp(
      r'\bEdgeInsets\.all\s*\(\s*(?:7|9|11|13|15|17|19|21|23|25|27|29)\s*\)',
    ),
    suggestion:
        'Use AppSpacing / context.spacing standard spacing tokens instead of arbitrary padding values',
  ),
  UiConsistencyRule(
    id: 'disallowed-raw-font-size',
    pattern: RegExp(
      r'\bTextStyle\s*\([^)]*fontSize\s*:\s*(?:1[0-9]|2[0-9]|3[0-9])',
    ),
    suggestion:
        'Use context.typography / AppTypography tokens instead of hardcoded fontSize in TextStyle',
  ),
];

/// 扫描指定目录下的 Feature 与 App 代码，检测是否绕过 app_ui Design System。
UiConsistencyReport runUiConsistencyCheck({
  required Directory repositoryRoot,
  List<UiConsistencyRule>? customRules,
  bool allowAppUi = true,
}) {
  final rules = customRules ?? standardUiConsistencyRules;
  final violations = <UiConsistencyViolation>[];
  var scannedCount = 0;

  final root = repositoryRoot.absolute;
  final targetDirs = [
    Directory(_join(root.path, 'packages/features')),
    Directory(_join(root.path, 'apps')),
  ];

  for (final dir in targetDirs) {
    if (!dir.existsSync()) continue;
    for (final file in _findDartSourceFiles(dir)) {
      final relativePath = _relativePath(root.path, file.path);
      if (allowAppUi && relativePath.startsWith('packages/core/app_ui/')) {
        continue;
      }

      scannedCount++;
      violations.addAll(_scanUiFile(file, relativePath, rules));
    }
  }

  violations.sort((a, b) {
    final fileCmp = a.file.compareTo(b.file);
    if (fileCmp != 0) return fileCmp;
    return a.line.compareTo(b.line);
  });

  return UiConsistencyReport(
    scannedFiles: scannedCount,
    violations: List.unmodifiable(violations),
  );
}

/// Collect design system violations in one source file.
Iterable<UiConsistencyViolation> _scanUiFile(
  File file,
  String relativePath,
  List<UiConsistencyRule> rules,
) sync* {
  final lines = file.readAsLinesSync();
  for (var i = 0; i < lines.length; i++) {
    final lineText = lines[i];
    final trimmed = lineText.trim();
    if (trimmed.startsWith('//') || trimmed.startsWith('/*')) continue;

    final prevLine = i > 0 ? lines[i - 1] : '';
    for (final rule in rules) {
      if (_hasIgnoreComment(lineText, rule.id) ||
          _hasIgnoreComment(prevLine, rule.id)) {
        continue;
      }
      // ANSI, media overlays, and charts own fixed color palettes.
      if (rule.id == 'raw-ui-color' &&
          (relativePath ==
                  'packages/features/feature_terminal/lib/src/presentation/terminal_palette.dart' ||
              relativePath ==
                  'packages/features/feature_screen_share/lib/src/screen_share_annotation_palette.dart' ||
              relativePath ==
                  'packages/features/feature_system_admin/lib/src/presentation/views/monitor_series_palette.dart')) {
        continue;
      }

      if (rule.pattern.allMatches(lineText).isNotEmpty) {
        yield UiConsistencyViolation(
          file: relativePath,
          line: i + 1,
          snippet: trimmed,
          rule: rule.id,
          suggestion: rule.suggestion,
        );
      }
    }
  }
}

final _uiRuleException = RegExp(r'ui-consistency: allow ([a-z][a-z-]*): \S');

bool _hasIgnoreComment(String line, String rule) {
  final scoped = _uiRuleException.firstMatch(line);
  if (scoped != null) return scoped.group(1) == rule;
  return line.contains('ui-consistency: allow') ||
      line.contains('ignore: ui_consistency');
}

void writeUiConsistencyReport(UiConsistencyReport report, {IOSink? output}) {
  final sink = output ?? stdout;
  sink.writeln('UI Design System Consistency Audit');
  sink.writeln('Scanned files: ${report.scannedFiles}');
  sink.writeln('Total violations: ${report.violations.length}');

  if (report.hasViolations) {
    sink.writeln('\nViolations by rule:');
    for (final entry in report.violationCountsByRule.entries) {
      sink.writeln('  - ${entry.key}: ${entry.value}');
    }

    sink.writeln('\nDetailed findings:');
    for (final v in report.violations) {
      sink.writeln('  ${v.file}:${v.line} [${v.rule}]');
      sink.writeln('    Code: ${v.snippet}');
      sink.writeln('    Fix:  ${v.suggestion}');
    }
  } else {
    sink.writeln(
      'All UI components adhere strictly to app_ui Design System standards.',
    );
  }
}

Iterable<File> _findDartSourceFiles(Directory directory) sync* {
  for (final entity in directory.listSync(followLinks: false)) {
    if (entity is Directory) {
      final name = _basename(entity.path).toLowerCase();
      if (name.startsWith('.') ||
          name == 'build' ||
          name == 'coverage' ||
          name == 'test' ||
          name == 'tests' ||
          name == 'node_modules' ||
          name == 'third_party') {
        continue;
      }
      yield* _findDartSourceFiles(entity);
    } else if (entity is File &&
        entity.path.toLowerCase().endsWith('.dart') &&
        !entity.path.toLowerCase().endsWith('.g.dart') &&
        !entity.path.toLowerCase().endsWith('.freezed.dart') &&
        !entity.path.toLowerCase().endsWith('_test.dart')) {
      yield entity;
    }
  }
}

String _relativePath(String root, String path) {
  final normRoot = root.replaceAll('\\', '/').toLowerCase();
  final normPath = path.replaceAll('\\', '/').toLowerCase();
  return normPath.startsWith('$normRoot/')
      ? normPath.substring(normRoot.length + 1)
      : normPath;
}

String _join(String parent, String child) =>
    '$parent${Platform.pathSeparator}$child';

String _basename(String path) => path.split(RegExp(r'[\\/]')).last;

/// Groups outstanding findings by owner file and rule for the incremental gate.
Map<String, int> uiFindingCounts(UiConsistencyReport report) {
  final counts = <String, int>{};
  for (final violation in report.violations) {
    final key = '${violation.file}:${violation.rule}';
    counts.update(key, (count) => count + 1, ifAbsent: () => 1);
  }
  return counts;
}

void main(List<String> args) {
  final strict = args.contains('--strict') && !args.contains('--report-only');
  final report = runUiConsistencyCheck(repositoryRoot: Directory.current);
  if (args.contains('--strict-values')) {
    final findings = report.violations.where(
      (finding) =>
          finding.rule == 'raw-ui-color' || finding.rule == 'raw-ui-copy',
    );
    for (final finding in findings) {
      stderr.writeln(finding);
    }
    if (findings.isEmpty) {
      stdout.writeln('Strict UI color and copy checks passed.');
    } else {
      exitCode = 1;
    }
    return;
  }
  if (args.contains('--check-baseline')) {
    final source = File('tool/ui_consistency_baseline.json').readAsStringSync();
    final baseline = (jsonDecode(source) as Map<String, dynamic>)
        .cast<String, int>();
    final counts = uiFindingCounts(report);
    final keys = {...baseline.keys, ...counts.keys}.toList()..sort();
    for (final key in keys) {
      final actual = counts[key] ?? 0;
      final expected = baseline[key] ?? 0;
      if (actual != expected) {
        stderr.writeln('$key: found $actual, recorded $expected');
        exitCode = 1;
      }
    }
    if (exitCode == 0) stdout.writeln('UI consistency baseline matches.');
    return;
  }
  writeUiConsistencyReport(report);

  if (strict && report.hasViolations) {
    exitCode = 1;
  }
}
