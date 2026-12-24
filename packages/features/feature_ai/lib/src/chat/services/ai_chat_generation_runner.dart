import 'package:uuid/uuid.dart';
import 'package:ai_agent_core/ai_agent_core.dart' as core;
import 'client_tool_bridge.dart';
import 'cloud_agent_run_executor.dart';

import 'package:feature_ai/src/domain/ai_compat.dart';
import 'llm_chat_service.dart';
import 'package:feature_ai/src/llm/runtime/llm_runtime_types.dart';
import 'package:feature_ai/src/tools/ai_tool_service.dart';
import 'agent_trace_recorder.dart';
import 'ai_chat_runtime_factory.dart';

sealed class AiChatRunResult {
  String get runId;
  final String finalOutcome;

  bool get succeeded =>
      finalOutcome == 'success' || finalOutcome == 'completed';

  const AiChatRunResult({required this.finalOutcome});
}

class AiChatRunSuccess extends AiChatRunResult {
  @override
  final String runId;
  final String answer;
  final LlmRunStats? runStats;
  const AiChatRunSuccess({
    required this.runId,
    required this.answer,
    required this.runStats,
    required super.finalOutcome,
  });
}

class AiChatRunCancelled extends AiChatRunResult {
  @override
  final String runId;
  final String partialAnswer;
  const AiChatRunCancelled({
    required this.runId,
    required this.partialAnswer,
    required super.finalOutcome,
  });
}

class AiChatRunFailed extends AiChatRunResult {
  @override
  final String runId;
  final Object error;
  final String partialAnswer;
  const AiChatRunFailed({
    required this.runId,
    required this.error,
    required this.partialAnswer,
    required super.finalOutcome,
  });
}

final class AiChatGenerationIdentity {
  const AiChatGenerationIdentity({
    required this.chatId,
    required this.initialChat,
    required this.model,
    required this.userRequest,
    this.freshInput = false,
  });

  final String chatId;
  final AiChatRecord initialChat;
  final String model;
  final String userRequest;
  final bool freshInput;
}

final class AiChatGenerationScope {
  const AiChatGenerationScope({
    required this.memorySources,
    required this.allowedTools,
    required this.forceContextCompression,
    required this.selectedConnectionIds,
  });

  final List<String> memorySources;
  final Set<String>? allowedTools;
  final bool forceContextCompression;
  final Set<String> selectedConnectionIds;
}

final class AiChatGenerationDelivery {
  const AiChatGenerationDelivery({
    required this.cancellationToken,
    required this.onTextChunk,
    required this.onTrace,
    required this.requestToolApproval,
  });

  final LlmCancellationToken cancellationToken;
  final void Function(String chunk) onTextChunk;
  final void Function(LlmTraceEvent event) onTrace;
  final Future<AiToolApprovalDecision> Function(AiToolApprovalRequest)
  requestToolApproval;
}

final class AiChatGenerationTransport {
  const AiChatGenerationTransport({
    required this.requestMessagesJson,
    this.connectionTargets = const <String, ConnectionTargetBinding>{},
    this.language = AppLanguage.zh,
    this.runtimeConnectionSnapshot,
  });

  final List<Map<String, dynamic>> requestMessagesJson;
  final Map<String, ConnectionTargetBinding> connectionTargets;
  final AppLanguage language;
  final AiRuntimeConnectionSnapshot? runtimeConnectionSnapshot;
}

final class AiChatGenerationRequest {
  const AiChatGenerationRequest({
    required this.identity,
    required this.scope,
    required this.delivery,
    required this.transport,
  });

  final AiChatGenerationIdentity identity;
  final AiChatGenerationScope scope;
  final AiChatGenerationDelivery delivery;
  final AiChatGenerationTransport transport;
}

class AiChatGenerationRunner {
  final AiChatRuntimeFactory _runtimeFactory;

  AiChatGenerationRunner({required this._runtimeFactory});

  Future<AiChatRunResult> _runCloud(
    AiChatGenerationRequest input,
    String id,
  ) async {
    final session = _runtimeFactory.cloudSession;
    final snapshot = input.transport.runtimeConnectionSnapshot;
    final text = StringBuffer();
    final identity = input.identity;
    try {
      if (session == null ||
          snapshot == null ||
          !_runtimeFactory.consentedChats.contains(identity.chatId) ||
          !identity.freshInput) {
        throw StateError(
          'Cloud execution requires consent and a new text message',
        );
      }
      final service = _runtimeFactory.createToolService(chatId: identity.chatId)
        ..bindRuntimeConnectionSnapshot(snapshot)
        ..bindConnectionTargets(input.transport.connectionTargets);
      final targets = input.transport.connectionTargets;
      final target =
          targets.length == 1 && input.scope.selectedConnectionIds.length == 1
          ? targets.values.single
          : null;
      final allowed = <String>{};
      if (input.scope.allowedTools == null ||
          input.scope.allowedTools!.contains('sandbox_list'))
        allowed.add('sandbox_list');
      if (target != null &&
          target.hostKeyFingerprint != null &&
          input.scope.selectedConnectionIds.contains(target.id)) {
        for (final tool in await service.tools()) {
          if (const {
                'run_command',
                'sftp_read_text',
                'sftp_write_text',
              }.contains(tool.name) &&
              input.scope.allowedTools?.contains(tool.name) == true)
            allowed.add(tool.name);
        }
      }
      final executor = CloudAgentRunExecutor(
        cloudPort: session,
        loadRuntimeSnapshot: () async => snapshot,
        toolBridge: ClientToolBridge(
          toolService: service,
          allowedTools: allowed,
          connectionId: target?.id,
          isCurrent: () =>
              !input.delivery.cancellationToken.isCancelled &&
              target != null &&
              target.matches(service.storageService.getConnection(target.id)),
          requestToolApproval: input.delivery.requestToolApproval,
        ),
      );
      final request = core.AgentRunRequest(
        identity: core.AgentRunIdentity(
          runId: id,
          chatId: identity.chatId,
          target: core.AgentExecutionTarget.cloud,
          model: identity.model,
        ),
        prompt: core.AgentRunPrompt(
          userRequest: identity.userRequest,
          messagesJson: identity.initialChat.cloudHistory,
        ),
        scope: core.AgentRunScope(allowedTools: allowed),
      );
      final control = core.AgentRunControl(
        cancellationToken: input.delivery.cancellationToken,
      );
      await for (final event in executor.run(request, control)) {
        if (event is core.AgentTextChunkEvent) {
          text.write(event.chunk);
          input.delivery.onTextChunk(event.chunk);
        }
        if (event is core.AgentRunCompletedEvent) {
          if (event.finalOutcome == 'cancelled')
            return AiChatRunCancelled(
              runId: id,
              partialAnswer: text.toString(),
              finalOutcome: 'cancelled',
            );
          if (event.finalOutcome != 'success')
            throw StateError('Cloud execution failed');
          return AiChatRunSuccess(
            runId: id,
            answer: event.answer,
            runStats: null,
            finalOutcome: 'success',
          );
        }
      }
      throw StateError('Cloud stream interrupted');
    } catch (e) {
      return AiChatRunFailed(
        runId: id,
        error: e,
        partialAnswer: text.toString(),
        finalOutcome: 'failed',
      );
    }
  }

  Future<AiChatRunResult> run(AiChatGenerationRequest request) async {
    final chatId = request.identity.chatId;
    final initialChat = request.identity.initialChat;
    final model = request.identity.model;
    final userRequest = request.identity.userRequest;
    final memorySources = request.scope.memorySources;
    final allowedTools = request.scope.allowedTools;
    final forceContextCompression = request.scope.forceContextCompression;
    final cancellationToken = request.delivery.cancellationToken;
    final selectedConnectionIds = request.scope.selectedConnectionIds;
    final connectionTargets = request.transport.connectionTargets;
    final language = request.transport.language;
    final requestMessagesJson = request.transport.requestMessagesJson;
    final onTextChunk = request.delivery.onTextChunk;
    final onTrace = request.delivery.onTrace;
    final requestToolApproval = request.delivery.requestToolApproval;
    final runtimeConnectionSnapshot =
        request.transport.runtimeConnectionSnapshot;
    final runId = 'run-${const Uuid().v4()}';
    if (initialChat.cloudExecution) {
      return _runCloud(request, initialChat.pendingCloudRun ?? 'cloud-$runId');
    }
    final traceRecorder = AgentTraceRecorder(
      repository:
          _runtimeFactory.traceRepository ??
          StorageAgentTraceRepositoryAdapter(_runtimeFactory.storageService),
      runId: runId,
      chatId: chatId,
    );
    final runtimeSnapshot =
        runtimeConnectionSnapshot ??
        await _runtimeFactory.storageService.loadAiRuntimeConnectionSnapshot();
    final service = _runtimeFactory.createLlmChatService(
      settings: runtimeSnapshot.settings,
      model: model,
      chatId: chatId,
      language: language,
    );
    service.bindRuntimeConnectionSnapshot(runtimeSnapshot);
    service.bindConnectionTargets(connectionTargets);

    final answer = StringBuffer();

    try {
      cancellationToken.throwIfCancelled();
      LlmRunStats? runStats;

      await for (final chunk in service.stream(
        LlmChatStreamRequest(
          turn: LlmChatTurnRequest(
            prompt: LlmChatPrompt(
              messages: requestMessagesJson,
              modelOverride: model,
            ),
            callbacks: LlmChatCallbacks(
              onStats: (stats) => runStats = stats,
              onTrace: (event) {
                traceRecorder.record(event);
                onTrace(event);
              },
              requestToolApproval: requestToolApproval,
              cancellationToken: cancellationToken,
            ),
            scope: LlmChatRunScope(
              runId: runId,
              userRequest: userRequest,
              selectedConnectionIds: selectedConnectionIds,
              memorySources: memorySources,
            ),
            session: LlmChatSessionFlags(
              hasWebViewSession: true,
              hasApprovedPlan: initialChat.approvedPlan != null,
              planMode: initialChat.planMode,
              approvedPlanMessage: initialChat.approvedPlan == null
                  ? null
                  : approvedPlanMessageForChat(initialChat),
            ),
          ),
          controls: LlmChatStreamControls(
            allowedTools: allowedTools,
            forceContextCompression: forceContextCompression,
          ),
        ),
      )) {
        answer.write(chunk);
        onTextChunk(chunk);
      }

      return AiChatRunSuccess(
        runId: runId,
        answer: answer.toString(),
        runStats: runStats,
        finalOutcome: traceRecorder.finalOutcome ?? 'unknown',
      );
    } on LlmCancelledException {
      return AiChatRunCancelled(
        runId: runId,
        partialAnswer: answer.toString(),
        finalOutcome: traceRecorder.finalOutcome ?? 'cancelled',
      );
    } catch (e) {
      return AiChatRunFailed(
        runId: runId,
        error: e,
        partialAnswer: answer.toString(),
        finalOutcome: traceRecorder.finalOutcome ?? 'modelError',
      );
    } finally {
      try {
        await traceRecorder.flush();
      } catch (e, stackTrace) {
        AppLogService.instance.error(
          'Failed to flush agent trace events',
          error: e,
          stackTrace: stackTrace,
          details: 'chatId=$chatId runId=$runId',
        );
      }
    }
  }
}
