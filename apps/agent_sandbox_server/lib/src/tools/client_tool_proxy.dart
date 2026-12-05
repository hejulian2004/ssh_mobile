import 'dart:async';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:uuid/uuid.dart';

/// Outgoing client tool invocation emitted by the Sandbox.
final class PendingClientToolCall {
  final String callId;
  final String toolName;
  final String argumentsJson;
  final AgentTargetSnapshot? targetSnapshot;
  final DateTime deadline;

  const PendingClientToolCall({
    required this.callId,
    required this.toolName,
    required this.argumentsJson,
    required this.deadline,
    this.targetSnapshot,
  });

  Map<String, dynamic> toJson() => {
    'callId': callId,
    'toolName': toolName,
    'argumentsJson': argumentsJson,
    if (targetSnapshot != null) 'targetSnapshot': targetSnapshot!.toJson(),
    'deadlineMs': deadline.millisecondsSinceEpoch,
  };
}

/// Incoming redacted result returned from the Flutter client.
final class ClientToolCallbackResult {
  final String callId;
  final bool ok;
  final String output;
  final String errorCode;
  final String errorMessage;

  const ClientToolCallbackResult({
    required this.callId,
    required this.ok,
    required this.output,
    this.errorCode = '',
    this.errorMessage = '',
  });
}

/// Bridges client-owned tools (SSH, SFTP, device, monitor, WebView, Playbook)
/// from the Sandbox back to the connected client.
///
/// If the client is offline, transitions the run into
/// [AgentRunState.awaitingClient] and fails closed when [awaitingClientTimeout]
/// elapses without silently skipping or auto-approving.
final class ClientToolProxy {
  final Duration awaitingClientTimeout;
  final bool Function() isClientConnected;
  final void Function(PendingClientToolCall call) onEmitToolCall;
  final void Function(AgentRunState state, String detail, DateTime? deadline)
  onStateChanged;
  final Uuid _uuid = const Uuid();

  final Map<String, Completer<ClientToolCallbackResult>> _pending = {};
  final Map<String, PendingClientToolCall> _pendingMeta = {};

  ClientToolProxy({
    this.awaitingClientTimeout = const Duration(minutes: 30),
    required this.isClientConnected,
    required this.onEmitToolCall,
    required this.onStateChanged,
  });

  List<PendingClientToolCall> get pendingCalls =>
      List.unmodifiable(_pendingMeta.values);

  Future<ClientToolCallbackResult> invoke({
    required String toolName,
    required String argumentsJson,
    AgentTargetSnapshot? targetSnapshot,
    LlmCancellationToken? cancellationToken,
  }) async {
    cancellationToken?.throwIfCancelled();
    final callId = 'call-${_uuid.v4()}';
    final deadline = DateTime.now().toUtc().add(awaitingClientTimeout);
    final call = PendingClientToolCall(
      callId: callId,
      toolName: toolName,
      argumentsJson: argumentsJson,
      targetSnapshot: targetSnapshot,
      deadline: deadline,
    );
    final completer = Completer<ClientToolCallbackResult>();
    _pending[callId] = completer;
    _pendingMeta[callId] = call;

    cancellationToken?.onCancel(() {
      if (!completer.isCompleted) {
        _pending.remove(callId);
        _pendingMeta.remove(callId);
        completer.completeError(const LlmCancelledException());
      }
    });

    if (isClientConnected()) {
      onEmitToolCall(call);
    } else {
      onStateChanged(
        AgentRunState.awaitingClient,
        'Client offline; awaiting client callback for $toolName.',
        deadline,
      );
    }

    try {
      return await completer.future.timeout(awaitingClientTimeout);
    } on TimeoutException {
      _pending.remove(callId);
      _pendingMeta.remove(callId);
      return ClientToolCallbackResult(
        callId: callId,
        ok: false,
        output: '',
        errorCode: 'AWAITING_CLIENT_TIMEOUT',
        errorMessage:
            'Timed out awaiting client execution for $toolName (fail closed).',
      );
    }
  }

  /// Re-emits any pending calls when the client reconnects.
  void onClientReconnected() {
    if (_pendingMeta.isEmpty) return;
    onStateChanged(AgentRunState.running, 'Client reconnected.', null);
    for (final call in _pendingMeta.values) {
      onEmitToolCall(call);
    }
  }

  /// Completes a pending call with the client's redacted result.
  bool complete(ClientToolCallbackResult result) {
    final completer = _pending.remove(result.callId);
    _pendingMeta.remove(result.callId);
    if (completer == null || completer.isCompleted) return false;
    completer.complete(result);
    return true;
  }
}
