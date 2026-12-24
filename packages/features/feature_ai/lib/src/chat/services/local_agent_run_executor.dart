import 'dart:async';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/tools/ai_tool_service.dart';

import 'ai_chat_generation_runner.dart';

/// Adapts the existing local [AiChatGenerationRunner] to the shared
/// [AgentRunExecutor] contract so local and cloud runs share one event stream.
final class LocalAgentRunExecutor implements AgentRunExecutor {
  /// Maps pure-Dart [AgentLanguage] from `ai_agent_core` into client [AppLanguage].
  static AppLanguage _toAppLanguage(AgentLanguage language) =>
      switch (language) {
        AgentLanguage.zh => AppLanguage.zh,
        AgentLanguage.en => AppLanguage.en,
      };
  final AiChatGenerationRunner _runner;
  final AiChatRecord Function(String chatId) _resolveInitialChat;
  final Map<String, ConnectionTargetBinding> Function(
    Set<String> selectedConnectionIds,
  )
  _resolveConnectionTargets;
  final Future<AiToolApprovalDecision> Function(AiToolApprovalRequest request)
  _requestToolApproval;
  final AiRuntimeConnectionSnapshot? _runtimeConnectionSnapshot;

  LocalAgentRunExecutor({
    required AiChatGenerationRunner runner,
    required AiChatRecord Function(String chatId) resolveInitialChat,
    required Map<String, ConnectionTargetBinding> Function(
      Set<String> selectedConnectionIds,
    )
    resolveConnectionTargets,
    required Future<AiToolApprovalDecision> Function(
      AiToolApprovalRequest request,
    )
    requestToolApproval,
    AiRuntimeConnectionSnapshot? runtimeConnectionSnapshot,
  }) : _runner = runner,
       _resolveInitialChat = resolveInitialChat,
       _resolveConnectionTargets = resolveConnectionTargets,
       _requestToolApproval = requestToolApproval,
       _runtimeConnectionSnapshot = runtimeConnectionSnapshot;

  @override
  AgentExecutionTarget get target => AgentExecutionTarget.local;

  @override
  Stream<AgentRunEvent> run(AgentRunRequest request, AgentRunControl control) {
    final controller = StreamController<AgentRunEvent>();
    var seq = 0;

    int nextSeq() => ++seq;

    void emit(AgentRunEvent event) {
      if (!controller.isClosed) {
        controller.add(event);
      }
    }

    Future<void>(() async {
      emit(
        AgentStateChangedEvent(
          runId: request.runId,
          seq: nextSeq(),
          timestamp: DateTime.now().toUtc(),
          state: AgentRunState.running,
        ),
      );

      try {
        final initialChat = _resolveInitialChat(request.chatId);
        final connectionTargets = _resolveConnectionTargets(
          request.selectedConnectionIds,
        );
        final result = await _runner.run(
          AiChatGenerationRequest(
            identity: AiChatGenerationIdentity(
              chatId: request.chatId,
              initialChat: initialChat,
              model: request.model,
              userRequest: request.userRequest,
            ),
            scope: AiChatGenerationScope(
              memorySources: request.memorySources,
              allowedTools: request.allowedTools,
              forceContextCompression: request.forceContextCompression,
              selectedConnectionIds: request.selectedConnectionIds,
            ),
            transport: AiChatGenerationTransport(
              requestMessagesJson: request.messagesJson,
              connectionTargets: connectionTargets,
              language: _toAppLanguage(request.language),
              runtimeConnectionSnapshot: _runtimeConnectionSnapshot,
            ),
            delivery: AiChatGenerationDelivery(
              cancellationToken: control.cancellationToken,
              onTextChunk: (chunk) {
                emit(
                  AgentTextChunkEvent(
                    runId: request.runId,
                    seq: nextSeq(),
                    timestamp: DateTime.now().toUtc(),
                    chunk: chunk,
                  ),
                );
              },
              onTrace: (trace) {
                emit(
                  AgentTraceRunEvent(
                    runId: request.runId,
                    seq: nextSeq(),
                    timestamp: DateTime.now().toUtc(),
                    kind: trace.kind,
                    title: trace.title,
                    content: trace.content,
                  ),
                );
              },
              requestToolApproval: _requestToolApproval,
            ),
          ),
        );

        switch (result) {
          case AiChatRunSuccess(:final answer, :final finalOutcome):
            emit(
              AgentStateChangedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                state: AgentRunState.completed,
              ),
            );
            emit(
              AgentRunCompletedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                finalOutcome: finalOutcome,
                answer: answer,
              ),
            );
          case AiChatRunCancelled(:final partialAnswer, :final finalOutcome):
            emit(
              AgentStateChangedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                state: AgentRunState.cancelled,
              ),
            );
            emit(
              AgentRunCompletedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                finalOutcome: finalOutcome,
                answer: partialAnswer,
              ),
            );
          case AiChatRunFailed(
            :final error,
            :final partialAnswer,
            :final finalOutcome,
          ):
            emit(
              AgentStateChangedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                state: AgentRunState.failed,
                detail: error.toString(),
              ),
            );
            emit(
              AgentRunCompletedEvent(
                runId: request.runId,
                seq: nextSeq(),
                timestamp: DateTime.now().toUtc(),
                finalOutcome: finalOutcome,
                answer: partialAnswer,
                error: error,
              ),
            );
        }
      } catch (error) {
        emit(
          AgentStateChangedEvent(
            runId: request.runId,
            seq: nextSeq(),
            timestamp: DateTime.now().toUtc(),
            state: AgentRunState.failed,
            detail: error.toString(),
          ),
        );
        emit(
          AgentRunCompletedEvent(
            runId: request.runId,
            seq: nextSeq(),
            timestamp: DateTime.now().toUtc(),
            finalOutcome: 'modelError',
            answer: '',
            error: error,
          ),
        );
      } finally {
        await controller.close();
      }
    });

    return controller.stream;
  }
}
