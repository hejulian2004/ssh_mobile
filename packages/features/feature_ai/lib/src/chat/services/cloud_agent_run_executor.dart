import 'dart:async';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/domain/cloud_agent_port.dart';

import 'client_tool_bridge.dart';

/// Executes an Agent run inside the user's remote cloud Sandbox via
/// [CloudAgentPort], mapping gateway frames onto the unified [AgentRunEvent]
/// stream and bridging client-owned tools through [ClientToolBridge].
final class CloudAgentRunExecutor implements AgentRunExecutor {
  final CloudAgentPort _cloudPort;
  final Future<AiRuntimeConnectionSnapshot> Function() _loadRuntimeSnapshot;
  final ClientToolBridge _toolBridge;

  const CloudAgentRunExecutor({
    required CloudAgentPort cloudPort,
    required Future<AiRuntimeConnectionSnapshot> Function() loadRuntimeSnapshot,
    required ClientToolBridge toolBridge,
  }) : _cloudPort = cloudPort,
       _loadRuntimeSnapshot = loadRuntimeSnapshot,
       _toolBridge = toolBridge;

  @override
  AgentExecutionTarget get target => AgentExecutionTarget.cloud;

  @override
  Stream<AgentRunEvent> run(AgentRunRequest request, AgentRunControl control) {
    final controller = StreamController<AgentRunEvent>();
    StreamSubscription<CloudAgentServerMessage>? sub;

    control.cancellationToken.onCancel(() {
      unawaited(_cloudPort.cancelRun(request.runId, reason: 'user_cancelled'));
    });

    Future<void>(() async {
      try {
        control.cancellationToken.throwIfCancelled();
        final snapshot = await _loadRuntimeSnapshot();
        control.cancellationToken.throwIfCancelled();
        final stream = _cloudPort.startRun(
          CloudAgentRunStartParams(
            request: request,
            providerBaseUrl: snapshot.settings.baseUrl,
            apiFormat: snapshot.settings.apiFormat,
            ephemeralApiKey: snapshot.apiKey,
          ),
        );

        final completer = Completer<void>();
        sub = stream.listen(
          (message) {
            if (controller.isClosed) return;
            switch (message) {
              case CloudAgentTextMessage(
                :final seq,
                :final timestamp,
                :final chunk,
              ):
                controller.add(
                  AgentTextChunkEvent(
                    runId: message.runId,
                    seq: seq,
                    timestamp: timestamp,
                    chunk: chunk,
                  ),
                );
              case CloudAgentTraceMessage(
                :final seq,
                :final timestamp,
                :final kind,
                :final title,
                :final content,
              ):
                controller.add(
                  AgentTraceRunEvent(
                    runId: message.runId,
                    seq: seq,
                    timestamp: timestamp,
                    kind: kind,
                    title: title,
                    content: content,
                  ),
                );
              case CloudAgentStateMessage(
                :final seq,
                :final timestamp,
                :final state,
                :final detail,
                :final deadline,
              ):
                controller.add(
                  AgentStateChangedEvent(
                    runId: message.runId,
                    seq: seq,
                    timestamp: timestamp,
                    state: state,
                    detail: detail,
                    deadline: deadline,
                  ),
                );
              case CloudAgentToolCallbackMessage(:final request):
                unawaited(_handleClientToolCallback(request));
              case CloudAgentCompletedMessage(
                :final seq,
                :final timestamp,
                :final finalOutcome,
                :final answer,
                :final errorMessage,
              ):
                controller.add(
                  AgentRunCompletedEvent(
                    runId: message.runId,
                    seq: seq,
                    timestamp: timestamp,
                    finalOutcome: finalOutcome,
                    answer: answer,
                    error: errorMessage == null
                        ? null
                        : StateError(errorMessage),
                  ),
                );
                if (!completer.isCompleted) completer.complete();
            }
          },
          onError: (Object error, StackTrace _) {
            if (!controller.isClosed) {
              controller.add(
                AgentRunCompletedEvent(
                  runId: request.runId,
                  seq: 0,
                  timestamp: DateTime.now().toUtc(),
                  finalOutcome: 'failed',
                  answer: '',
                  error: error,
                ),
              );
            }
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
        );

        await completer.future;
      } on LlmCancelledException {
        if (!controller.isClosed) {
          controller.add(
            AgentStateChangedEvent(
              runId: request.runId,
              seq: 0,
              timestamp: DateTime.now().toUtc(),
              state: AgentRunState.cancelled,
            ),
          );
          controller.add(
            AgentRunCompletedEvent(
              runId: request.runId,
              seq: 0,
              timestamp: DateTime.now().toUtc(),
              finalOutcome: 'cancelled',
              answer: '',
            ),
          );
        }
      } catch (error) {
        if (!controller.isClosed) {
          controller.add(
            AgentRunCompletedEvent(
              runId: request.runId,
              seq: 0,
              timestamp: DateTime.now().toUtc(),
              finalOutcome: 'failed',
              answer: '',
              error: error,
            ),
          );
        }
      } finally {
        await sub?.cancel();
        await controller.close();
      }
    });

    return controller.stream;
  }

  Future<void> _handleClientToolCallback(
    CloudAgentToolCallbackRequest callback,
  ) async {
    final result = await _toolBridge.handleCallback(callback);
    await _cloudPort.submitToolCallbackResult(result);
  }
}
