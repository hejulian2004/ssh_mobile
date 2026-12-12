import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Result of executing a Sandbox-local tool.
final class SandboxToolResult {
  final bool ok;
  final String output;
  final String? errorCode;

  const SandboxToolResult({
    required this.ok,
    required this.output,
    this.errorCode,
  });

  Map<String, dynamic> toJson() => {
    'ok': ok,
    'output': output,
    if (errorCode != null) 'errorCode': errorCode,
  };
}

/// Executes sandbox-local tools strictly inside [workspaceRoot].
/// Enforces workspace containment, [ToolSecretPolicy], destructive command
/// checks, bounded output, and SSRF/metadata blocks.
final class SandboxToolExecutor {
  static const int defaultMaxOutputBytes = 64 * 1024;
  static const Duration defaultShellTimeout = Duration(seconds: 30);

  static final List<RegExp> _destructivePatterns = [
    RegExp(r'(^|\s)rm\s+-[a-z]*r[a-z]*f[a-z]*\s+(/|\*|\.\.)'),
    RegExp(r'(^|\s)mkfs(\.[a-z0-9]+)?\b'),
    RegExp(r'(^|\s)dd\s+if='),
    RegExp(r':\(\)\s*\{\s*:\|:\s*&\s*\}\s*;\s*:'),
  ];

  final String workspaceRoot;
  final ToolSecretPolicy secretPolicy;
  final int maxOutputBytes;
  final http.Client? _providedClient;
  final Future<List<InternetAddress>> Function(String host) _dnsLookup;

  SandboxToolExecutor({
    required String workspaceRoot,
    this.secretPolicy = const ToolSecretPolicy(),
    http.Client? httpClient,
    Future<List<InternetAddress>> Function(String host)? dnsLookup,
    this.maxOutputBytes = defaultMaxOutputBytes,
  }) : workspaceRoot = p.canonicalize(workspaceRoot),
       _providedClient = httpClient,
       _dnsLookup = dnsLookup ?? InternetAddress.lookup;

  /// Resolves [relativeOrAbsolute] strictly inside [workspaceRoot].
  /// Throws [ArgumentError] on traversal escape or suspicious secret path.
  String resolveWorkspacePath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Path must not be empty.');
    }
    final candidate = p.isAbsolute(trimmed)
        ? p.canonicalize(trimmed)
        : p.canonicalize(p.join(workspaceRoot, trimmed));
    final inside =
        candidate == workspaceRoot || p.isWithin(workspaceRoot, candidate);
    if (!inside) {
      throw ArgumentError('Path escapes workspace boundary: $rawPath');
    }
    if (p
        .split(p.relative(candidate, from: workspaceRoot))
        .contains('.agent')) {
      throw ArgumentError('Reserved workspace path.');
    }
    final secretReason = secretPolicy.suspiciousPathReason(candidate);
    if (secretReason != null) {
      throw ArgumentError(secretReason);
    }
    return candidate;
  }

  Future<SandboxToolResult> readFile(String path) async {
    try {
      final resolved = resolveWorkspacePath(path);
      final file = File(resolved);
      if (!await file.exists()) {
        return const SandboxToolResult(
          ok: false,
          output: 'File not found.',
          errorCode: 'NOT_FOUND',
        );
      }
      final bytes = await file.readAsBytes();
      final truncated = bytes.length > maxOutputBytes
          ? bytes.sublist(0, maxOutputBytes)
          : bytes;
      final text = utf8.decode(truncated, allowMalformed: true);
      final redacted = secretPolicy.redactText(text);
      final suffix = bytes.length > maxOutputBytes ? '\n...[truncated]' : '';
      return SandboxToolResult(ok: true, output: '$redacted$suffix');
    } on ArgumentError catch (e) {
      return SandboxToolResult(
        ok: false,
        output: e.message.toString(),
        errorCode: 'POLICY_BLOCKED',
      );
    }
  }

  Future<SandboxToolResult> writeFile(String path, String content) async {
    try {
      final resolved = resolveWorkspacePath(path);
      final file = File(resolved);
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
      return SandboxToolResult(
        ok: true,
        output:
            'Wrote ${utf8.encode(content).length} bytes to ${p.relative(resolved, from: workspaceRoot)}.',
      );
    } on ArgumentError catch (e) {
      return SandboxToolResult(
        ok: false,
        output: e.message.toString(),
        errorCode: 'POLICY_BLOCKED',
      );
    }
  }

  Future<SandboxToolResult> listDirectory([String path = '.']) async {
    try {
      final resolved = resolveWorkspacePath(path);
      final dir = Directory(resolved);
      if (!await dir.exists()) {
        return const SandboxToolResult(
          ok: false,
          output: 'Directory not found.',
          errorCode: 'NOT_FOUND',
        );
      }
      final entries = <String>[];
      await for (final entity in dir.list(followLinks: false)) {
        final rel = p.relative(entity.path, from: workspaceRoot);
        if (rel == '.agent' || secretPolicy.isSuspiciousPath(rel)) continue;
        if (entries.length >= 256) break;
        final kind = entity is Directory ? 'dir' : 'file';
        entries.add('$kind:$rel');
      }
      entries.sort();
      return SandboxToolResult(ok: true, output: entries.join('\n'));
    } on ArgumentError catch (e) {
      return SandboxToolResult(
        ok: false,
        output: e.message.toString(),
        errorCode: 'POLICY_BLOCKED',
      );
    }
  }

  Future<SandboxToolResult> runShell(
    String command, {
    Duration timeout = defaultShellTimeout,
  }) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      return const SandboxToolResult(
        ok: false,
        output: 'Command must not be empty.',
        errorCode: 'INVALID_ARGUMENT',
      );
    }
    final blockedReason = secretPolicy.blockedCommandReason(trimmed);
    if (blockedReason != null) {
      return SandboxToolResult(
        ok: false,
        output: blockedReason,
        errorCode: 'POLICY_BLOCKED',
      );
    }
    for (final pattern in _destructivePatterns) {
      if (pattern.hasMatch(trimmed)) {
        return const SandboxToolResult(
          ok: false,
          output: 'Destructive shell command is blocked inside sandbox.',
          errorCode: 'POLICY_BLOCKED',
        );
      }
    }

    final executable = Platform.isWindows ? 'cmd' : '/bin/sh';
    final args = Platform.isWindows ? ['/c', trimmed] : ['-c', trimmed];
    try {
      final result = await Process.run(
        executable,
        args,
        workingDirectory: workspaceRoot,
      ).timeout(timeout);
      final combined = '${result.stdout}${result.stderr}';
      final redacted = secretPolicy.redactText(combined);
      final bounded = redacted.length > maxOutputBytes
          ? '${redacted.substring(0, maxOutputBytes)}\n...[truncated]'
          : redacted;
      return SandboxToolResult(
        ok: result.exitCode == 0,
        output: bounded,
        errorCode: result.exitCode == 0 ? null : 'EXIT_${result.exitCode}',
      );
    } on TimeoutException {
      return const SandboxToolResult(
        ok: false,
        output: 'Shell command timed out.',
        errorCode: 'TIMEOUT',
      );
    }
  }

  /// Fetches a public HTTP(S) URL while blocking loopback, RFC1918,
  /// link-local, and cloud metadata targets.
  Future<SandboxToolResult> webFetch(
    String rawUrl, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const SandboxToolResult(
        ok: false,
        output: 'Only http and https URLs are allowed.',
        errorCode: 'POLICY_BLOCKED',
      );
    }
    if (isBlockedHost(uri.host)) {
      return SandboxToolResult(
        ok: false,
        output: 'Host ${uri.host} is blocked by sandbox SSRF egress policy.',
        errorCode: 'SSRF_BLOCKED',
      );
    }

    // Prevent DNS rebinding to loopback, RFC1918, or cloud metadata IPs.
    if (InternetAddress.tryParse(uri.host) == null) {
      try {
        final resolved = await _dnsLookup(uri.host).timeout(timeout);
        if (resolved.isEmpty || resolved.any(isBlockedAddress)) {
          return SandboxToolResult(
            ok: false,
            output:
                'Resolved IP for ${uri.host} is blocked by sandbox SSRF egress policy.',
            errorCode: 'SSRF_BLOCKED',
          );
        }
      } catch (_) {
        return SandboxToolResult(
          ok: false,
          output: 'DNS resolution failed for ${uri.host} (fail closed).',
          errorCode: 'SSRF_BLOCKED',
        );
      }
    }

    final client = _providedClient ?? http.Client();
    final ownsClient = _providedClient == null;
    try {
      final response = await client.get(uri).timeout(timeout);
      final body = response.body;
      final bounded = body.length > maxOutputBytes
          ? '${body.substring(0, maxOutputBytes)}\n...[truncated]'
          : body;
      return SandboxToolResult(
        ok: response.statusCode >= 200 && response.statusCode < 300,
        output: secretPolicy.redactText(bounded),
        errorCode: response.statusCode >= 200 && response.statusCode < 300
            ? null
            : 'HTTP_${response.statusCode}',
      );
    } on TimeoutException {
      return const SandboxToolResult(
        ok: false,
        output: 'web.fetch timed out.',
        errorCode: 'TIMEOUT',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Checks whether [host] points to loopback, private RFC1918, link-local,
  /// or cloud metadata endpoints.
  static bool isBlockedHost(String host) {
    final lower = host.trim().toLowerCase();
    if (lower.isEmpty ||
        lower == 'localhost' ||
        lower.endsWith('.local') ||
        lower.endsWith('.internal') ||
        lower == 'metadata.google.internal' ||
        lower == '::1' ||
        lower == '0:0:0:0:0:0:0:1') {
      return true;
    }
    final ip = InternetAddress.tryParse(lower);
    if (ip == null) return false;
    return isBlockedAddress(ip);
  }

  /// Checks whether a resolved [InternetAddress] points to loopback, private
  /// RFC1918/CGNAT, link-local, multicast, or cloud metadata ranges.
  static bool isBlockedAddress(InternetAddress ip) {
    if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) return true;
    if (ip.type == InternetAddressType.IPv4) {
      final b = ip.rawAddress;
      if (b[0] == 10) return true;
      if (b[0] == 127) return true;
      if (b[0] == 169 && b[1] == 254) return true;
      if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
      if (b[0] == 192 && b[1] == 168) return true;
      if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true;
      if (b[0] == 0) return true;
    }
    return false;
  }
}
