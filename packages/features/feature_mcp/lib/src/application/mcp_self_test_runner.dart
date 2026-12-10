// MCP loopback 协议自检及其短生命周期 HTTP transport。

import 'dart:async';
import 'dart:io';

import '../domain/mcp_activity.dart';
import 'mcp_lifecycle_handler.dart';

/// MCP 自检结果。
class McpSelfTestResult {
  const McpSelfTestResult({
    required this.serverReachable,
    required this.authenticated,
    required this.initialized,
    required this.toolsListed,
    required this.durationMs,
    this.failureCode,
  });

  final bool serverReachable;
  final bool authenticated;
  final bool initialized;
  final bool toolsListed;
  final int durationMs;
  final String? failureCode;

  bool get succeeded =>
      serverReachable && authenticated && initialized && toolsListed;
}

/// 自检 transport 单次请求的稳定结果。
final class McpSelfTestResponse {
  const McpSelfTestResponse({
    required this.reachable,
    required this.statusCode,
    required this.succeeded,
  });

  final bool reachable;
  final int? statusCode;
  final bool succeeded;
}

/// MCP 自检使用的最小请求边界。
abstract interface class McpSelfTestTransport {
  Future<McpSelfTestResponse> postJson({
    required Uri url,
    required String token,
    required Map<String, dynamic> body,
  });
}

/// 编排 MCP initialize 与 tools/list，并只记录稳定协议结果。
final class McpSelfTestRunner {
  const McpSelfTestRunner({
    required this.transport,
    required this.activityRecorder,
  });

  final McpSelfTestTransport transport;
  final McpActivityRecorder activityRecorder;

  Future<McpSelfTestResult> run({
    required bool serverRunning,
    required Uri url,
    required Future<String> Function() loadToken,
  }) async {
    final watch = Stopwatch()..start();
    if (!serverRunning) {
      return _failure(
        watch,
        const _SelfTestChecks(
          code: 'server_not_running',
          serverReachable: false,
          authenticated: false,
        ),
      );
    }

    final token = await loadToken();
    final initialize = await transport.postJson(
      url: url,
      token: token,
      body: const {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': McpLifecycleHandler.protocolVersion},
      },
    );
    if (!initialize.reachable) {
      return _failure(
        watch,
        const _SelfTestChecks(
          code: 'connection_failed',
          serverReachable: false,
          authenticated: false,
        ),
      );
    }
    if (initialize.statusCode == HttpStatus.unauthorized ||
        initialize.statusCode == HttpStatus.forbidden) {
      return _failure(
        watch,
        const _SelfTestChecks(
          code: 'authentication_failed',
          serverReachable: true,
          authenticated: false,
        ),
      );
    }
    if (!initialize.succeeded) {
      return _failure(
        watch,
        const _SelfTestChecks(
          code: 'initialize_failed',
          serverReachable: true,
          authenticated: true,
        ),
      );
    }

    final toolsListed = await transport.postJson(
      url: url,
      token: token,
      body: const {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
    );
    if (!toolsListed.succeeded) {
      return _failure(
        watch,
        _SelfTestChecks(
          code: 'tools_list_failed',
          serverReachable: toolsListed.reachable,
          authenticated: toolsListed.reachable,
          initialized: true,
        ),
      );
    }

    watch.stop();
    final result = McpSelfTestResult(
      serverReachable: true,
      authenticated: true,
      initialized: true,
      toolsListed: true,
      durationMs: watch.elapsedMilliseconds,
    );
    unawaited(
      activityRecorder.record(
        McpActivityRequest(
          identity: const McpActivityIdentity(
            kind: McpActivityKind.protocol,
            method: 'self_test',
          ),
          outcome: McpActivityOutcome.success,
          durationMs: result.durationMs,
        ),
      ),
    );
    return result;
  }

  McpSelfTestResult _failure(Stopwatch watch, _SelfTestChecks checks) {
    watch.stop();
    final result = McpSelfTestResult(
      serverReachable: checks.serverReachable,
      authenticated: checks.authenticated,
      initialized: checks.initialized,
      toolsListed: false,
      durationMs: watch.elapsedMilliseconds,
      failureCode: checks.code,
    );
    unawaited(
      activityRecorder.record(
        McpActivityRequest(
          identity: const McpActivityIdentity(
            kind: McpActivityKind.protocol,
            method: 'self_test',
          ),
          outcome: McpActivityOutcome.failed,
          policyReason: checks.code,
          durationMs: result.durationMs,
        ),
      ),
    );
    return result;
  }
}

final class _SelfTestChecks {
  const _SelfTestChecks({
    required this.code,
    required this.serverReachable,
    required this.authenticated,
    this.initialized = false,
  });

  final String code;
  final bool serverReachable;
  final bool authenticated;
  final bool initialized;
}
