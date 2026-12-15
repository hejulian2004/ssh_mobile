import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:flutter/foundation.dart' show Listenable;

/// Runtime selection owned by the host app. An empty origin disables cloud runs.
abstract interface class CloudAgentGateway implements Listenable {
  /// 当前 HTTPS 源，未启用时为空字符串。
  String get origin;

  /// 调用方借用当前会话，生命周期由网关管理。
  CloudAgentSession? get session;

  /// 保存经过验证的源，写入失败时保留当前会话。
  Future<void> save(String address);

  /// 释放网关持有的会话和监听资源。
  void dispose();

  /// 仅允许无凭据的 HTTPS 源，空输入表示关闭网关。
  static Uri? parse(String address) {
    final input = address.trim();
    if (input.isEmpty) return null;
    final uri = Uri.tryParse(input);
    if (uri == null ||
        uri.scheme != 'https' ||
        !RegExp(
          r'^https://(?:[a-zA-Z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?/?$',
          caseSensitive: false,
        ).hasMatch(input) ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException('Expected HTTPS origin');
    }
    return Uri.parse(uri.origin);
  }
}

/// Outgoing parameters for starting a cloud run over /v3/agent/ws.
/// [ephemeralApiKey] is transmitted over TLS and held only in Sandbox RAM.
final class CloudAgentRunStartParams {
  final AgentRunRequest request;
  final String providerBaseUrl;
  final LlmApiFormat apiFormat;
  final String ephemeralApiKey;

  const CloudAgentRunStartParams({
    required this.request,
    required this.providerBaseUrl,
    required this.apiFormat,
    required this.ephemeralApiKey,
  });
}

/// Server-initiated request asking the client to execute a client-owned tool
/// (SSH, SFTP, device, monitor, WebView, Playbook) locally so credentials
/// never leave the client.
final class CloudAgentToolCallbackRequest {
  final String runId;
  final String callId;
  final String toolName;
  final String argumentsJson;
  final AgentTargetSnapshot? targetSnapshot;

  const CloudAgentToolCallbackRequest({
    required this.runId,
    required this.callId,
    required this.toolName,
    required this.argumentsJson,
    this.targetSnapshot,
  });
}

/// Redacted tool execution outcome returned from client to Sandbox.
final class CloudAgentToolCallbackResponse {
  final String runId;
  final String callId;
  final bool ok;
  final String redactedOutput;
  final String errorCode;
  final String errorMessage;

  const CloudAgentToolCallbackResponse({
    required this.runId,
    required this.callId,
    required this.ok,
    required this.redactedOutput,
    this.errorCode = '',
    this.errorMessage = '',
  });
}

/// Incoming frame decoded from the Cloud Agent gateway stream.
sealed class CloudAgentServerMessage {
  final String runId;
  final int seq;
  final DateTime timestamp;

  const CloudAgentServerMessage({
    required this.runId,
    required this.seq,
    required this.timestamp,
  });
}

final class CloudAgentTextMessage extends CloudAgentServerMessage {
  final String chunk;

  const CloudAgentTextMessage({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.chunk,
  });
}

final class CloudAgentTraceMessage extends CloudAgentServerMessage {
  final String kind;
  final String title;
  final String content;

  const CloudAgentTraceMessage({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.kind,
    required this.title,
    required this.content,
  });
}

final class CloudAgentStateMessage extends CloudAgentServerMessage {
  final AgentRunState state;
  final String detail;
  final DateTime? deadline;

  const CloudAgentStateMessage({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.state,
    this.detail = '',
    this.deadline,
  });
}

final class CloudAgentToolCallbackMessage extends CloudAgentServerMessage {
  final CloudAgentToolCallbackRequest request;

  const CloudAgentToolCallbackMessage({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.request,
  });
}

final class CloudAgentCompletedMessage extends CloudAgentServerMessage {
  final String finalOutcome;
  final String answer;
  final String? errorMessage;

  const CloudAgentCompletedMessage({
    required super.runId,
    required super.seq,
    required super.timestamp,
    required this.finalOutcome,
    required this.answer,
    this.errorMessage,
  });
}

/// App-injected transport boundary for communicating with `agent-gateway`.
/// AppRuntime owns the underlying WSS connection and account credentials;
/// Feature routes borrow subscriptions only.
abstract interface class CloudAgentPort {
  Stream<CloudAgentServerMessage> startRun(CloudAgentRunStartParams params);

  Stream<CloudAgentServerMessage> resumeRun({
    required String runId,
    required String chatId,
    required int lastSeq,
  });

  Future<void> submitToolCallbackResult(
    CloudAgentToolCallbackResponse response,
  );

  Future<void> provideEphemeralKey({
    required String runId,
    required String apiKey,
  });

  Future<void> cancelRun(String runId, {String reason = ''});
}

abstract interface class CloudAgentSession implements CloudAgentPort {
  String get host;
  Future<bool> hasSession();
  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  });
  void detach(String runId);
  void dispose();
}
