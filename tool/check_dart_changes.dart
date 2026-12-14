// Audit changed Dart declarations without charging untouched code to a PR.
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Decisions, nesting and parameters use the inclusive limits in git-commit.
List<String> metricFindings(List<num> values) => [
  if (values[0] > 20) 'complexity ${values[0]} exceeds 20',
  if (values[1] > 5) 'nesting ${values[1]} exceeds 5',
  if (values[2] > 4) '${values[2]} parameters exceed 4',
];

/// Collect qualified names so a method on another class cannot mask a new one.
class _Symbols extends RecursiveAstVisitor<void> {
  final entries = <String, (AnnotatedNode, int)>{};

  /// Include local helper owners and distinguish accessors with the same name.
  void _add(AnnotatedNode node, String name, FormalParameterList? params) {
    final parts = [name];
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      final owner = switch (parent) {
        ClassDeclaration c => c.namePart.typeName.lexeme,
        EnumDeclaration e => e.namePart.typeName.lexeme,
        MixinDeclaration m => m.name.lexeme,
        ExtensionDeclaration e => e.name?.lexeme,
        MethodDeclaration m => m.name.lexeme,
        FunctionDeclaration f => f.name.lexeme,
        _ => null,
      };
      if (owner != null) parts.add(owner);
    }
    entries[parts.reversed.join('.')] = (node, params?.parameters.length ?? 0);
  }

  /// Visit top-level functions and nested named helpers.
  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _add(node, node.name.lexeme, node.functionExpression.parameters);
    super.visitFunctionDeclaration(node);
  }

  /// Preserve getters and setters as separate declarations.
  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _add(
      node,
      '${node.isSetter ? "set " : ""}${node.name.lexeme}',
      node.parameters,
    );
    super.visitMethodDeclaration(node);
  }

  /// Count field and super parameters even when the metrics CLI omits them.
  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _add(node, 'new:${node.name?.lexeme ?? ""}', node.parameters);
    super.visitConstructorDeclaration(node);
  }
}

/// Read metrics from the existing CLI by source line, without parsing console text.
Map<int, List<num>> _metrics(Map<String, dynamic> functions) {
  final byLine = <int, List<num>>{};
  for (final entry in functions.values) {
    final values = <String, num>{
      for (final m in entry['metrics']) m['metricsId']: m['value'] ?? 0,
    };
    byLine[entry['codeSpan']['start']['line']] = [
      values['cyclomatic-complexity'] ?? 0,
      values['maximum-nesting-level'] ?? 0,
    ];
  }
  return byLine;
}

/// Check new documentation and changed production signatures against a Git baseline.
List<String> checkSource(
  String path,
  String? before,
  String source, {
  Map<int, List<num>> scores = const {},
}) {
  final old = _Symbols();
  if (before != null)
    parseString(content: before, throwIfDiagnostics: false).unit.accept(old);
  final parsed = parseString(content: source, throwIfDiagnostics: false);
  final current = _Symbols();
  parsed.unit.accept(current);
  final issues = <String>[];
  final production = path.startsWith('lib/') || path.contains('/lib/');
  if (before == null &&
      !RegExp(r'^\s*(?://(?!\s*ignore)|/\*)').hasMatch(source)) {
    issues.add('$path:1 missing file comment');
  }
  for (final entry in current.entries.entries) {
    final (node, count) = entry.value;
    final original = old.entries[entry.key];
    if (original?.$1.toSource() == node.toSource()) continue;
    final line = parsed.lineInfo.getLocation(node.offset).lineNumber;
    final location = '$path:$line ${entry.key}';
    if (original == null &&
        node is! ConstructorDeclaration &&
        node.documentationComment == null &&
        node.beginToken.precedingComments == null) {
      issues.add('$location missing comment');
    }
    if (!production) continue;
    final result =
        scores[line] ??
        scores[parsed.lineInfo
            .getLocation(node.firstTokenAfterCommentAndMetadata.offset)
            .lineNumber];
    for (final finding in metricFindings([
      ...(result ?? [0, 0]),
      count,
    ])) {
      issues.add('$location $finding');
    }
  }
  return issues;
}

/// Keep paths as separate Git arguments and stop on invalid comparison refs.
String _git(List<String> args) {
  final run = Process.runSync('git', args);
  if (run.exitCode != 0) throw StateError(run.stderr.toString());
  return run.stdout as String;
}

/// Restrict analysis to the client's hand-written Dart and repository tooling.
bool _eligible(String path) =>
    path.endsWith('.dart') &&
    !path.endsWith('.g.dart') &&
    !path.endsWith('.freezed.dart') &&
    File(path).existsSync() &&
    !File(
      path,
    ).readAsStringSync().contains('// GENERATED CODE - DO NOT MODIFY BY HAND');

/// Compare working files, including untracked files, against HEAD or a PR base.
void main(List<String> args) {
  final base = _git([
    'rev-parse',
    '--verify',
    '--end-of-options',
    args.firstOrNull ?? 'HEAD',
  ]).trim();
  const roots = ['--', 'apps', 'packages', 'tool', 'test'];
  final paths = {
    ..._git([
      'diff',
      '--name-only',
      '-z',
      '--diff-filter=ACMRT',
      base,
      ...roots,
    ]).split('\x00'),
    ..._git([
      'ls-files',
      '--others',
      '--exclude-standard',
      '-z',
      ...roots,
    ]).split('\x00'),
  }.where(_eligible);
  final data = <String, Map<int, List<num>>>{};
  if (args.length > 1) {
    final report = jsonDecode(File(args[1]).readAsStringSync());
    for (final record in report['records']) {
      data[record['path']] = _metrics(record['functions']);
    }
  }
  final issues = <String>[];
  for (final path in paths) {
    final exists = _git([
      'ls-tree',
      '--name-only',
      base,
      '--',
      path,
    ]).isNotEmpty;
    final previous = exists ? _git(['show', '$base:$path']) : null;
    issues.addAll(
      checkSource(
        path,
        previous,
        File(path).readAsStringSync(),
        scores: data[path] ?? const {},
      ),
    );
  }
  for (final issue in issues) {
    stderr.writeln(issue);
  }
  stdout.writeln('Dart change audit: ${issues.length} findings.');
  if (issues.isNotEmpty) exitCode = 1;
}
