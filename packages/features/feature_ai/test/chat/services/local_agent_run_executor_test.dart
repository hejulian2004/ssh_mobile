import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/ai_chat.dart';
import 'package:feature_ai/ai_tools.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubRunner implements AiChatGenerationRunner {
  final Future<AiChatRunResult> Function({
    required void Function(String chunk) onTextChunk,
    required void Function(LlmTraceEvent event) onTrace,
    required LlmCancellationToken cancellationToken,
  })
  _handler;

  _StubRunner(this._handler);

  @override
  Future<AiChatRunResult> run({
    required String chatId,
    required AiChatRecord initialChat,
    required String model,
    required String userRequest,
    required List<String> memorySources,
    required Set<String>? allowedTools,
    required bool forceContextCompression,
    required LlmCancellationToken cancellationToken,
    required Set<String> selectedConnectionIds,
    Map<String, ConnectionTargetBinding> connectionTargets =
        const <String, ConnectionTargetBinding>{},
    AppLanguage language = AppLanguage.zh,
    required List<Map<String, dynamic>> requestMessagesJson,
    required void Function(String chunk) onTextChunk,
    required void Function(LlmTraceEvent event) onTrace,
    required Future<AiToolApprovalDecision> Function(AiToolApprovalRequest)
    requestToolApproval,
    AiRuntimeConnectionSnapshot? runtimeConnectionSnapshot,
  }) {
    return _handler(
      onTextChunk: onTextChunk,
      onTrace: onTrace,
      cancellationToken: cancellationToken,
    );
  }
}

AiChatRecord _dummyChat(String chatId) => AiChatRecord(
  id: chatId,
  title: 'New chat',
  model: 'gpt-test',
  createdAt: DateTime.utc(2026, 12, 3),
  updatedAt: DateTime.utc(2026, 12, 3),
  messages: const [],
);

AgentRunRequest _sampleRequest() => AgentRunRequest(
  runId: 'run-local-1',
  chatId: 'chat-1',
  target: AgentExecutionTarget.local,
  model: 'gpt-test',
  userRequest: 'hello',
  messagesJson: const [
    {'role': 'user', 'content': 'hello'},
  ],
);

void main() {
  test(
    'emits running, text chunks, trace, and completed events on success',
    () async {
      final executor = LocalAgentRunExecutor(
        runner: _StubRunner(({
          required onTextChunk,
          required onTrace,
          required cancellationToken,
        }) async {
          onTrace(
            const LlmTraceEvent(
              kind: 'reasoning',
              title: 'Plan',
              content: 'step 1',
            ),
          );
          onTextChunk('Hel');
          onTextChunk('lo');
          return const AiChatRunSuccess(
            runId: 'run-local-1',
            answer: 'Hello',
            runStats: null,
            finalOutcome: 'success',
          );
        }),
        resolveInitialChat: _dummyChat,
        resolveConnectionTargets: (_) => const {},
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.approved(),
      );

      expect(executor.target, AgentExecutionTarget.local);
      final events = await executor
          .run(_sampleRequest(), AgentRunControl())
          .toList();

      expect(events.map((e) => e.seq).toList(), [1, 2, 3, 4, 5, 6]);
      expect(
        (events[0] as AgentStateChangedEvent).state,
        AgentRunState.running,
      );
      expect((events[1] as AgentTraceRunEvent).title, 'Plan');
      expect((events[2] as AgentTextChunkEvent).chunk, 'Hel');
      expect((events[3] as AgentTextChunkEvent).chunk, 'lo');
      expect(
        (events[4] as AgentStateChangedEvent).state,
        AgentRunState.completed,
      );
      final completed = events[5] as AgentRunCompletedEvent;
      expect(completed.succeeded, isTrue);
      expect(completed.answer, 'Hello');
    },
  );

  test(
    'emits cancelled state when runner returns AiChatRunCancelled',
    () async {
      final executor = LocalAgentRunExecutor(
        runner: _StubRunner(({
          required onTextChunk,
          required onTrace,
          required cancellationToken,
        }) async {
          onTextChunk('Part');
          return const AiChatRunCancelled(
            runId: 'run-local-1',
            partialAnswer: 'Part',
            finalOutcome: 'cancelled',
          );
        }),
        resolveInitialChat: _dummyChat,
        resolveConnectionTargets: (_) => const {},
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.rejected(),
      );

      final control = AgentRunControl();
      final events = await executor.run(_sampleRequest(), control).toList();
      expect(
        events.whereType<AgentStateChangedEvent>().last.state,
        AgentRunState.cancelled,
      );
      final done = events.last as AgentRunCompletedEvent;
      expect(done.finalOutcome, 'cancelled');
      expect(done.answer, 'Part');
    },
  );

  test(
    'emits failed state on AiChatRunFailed and uncaught exceptions',
    () async {
      final failedExecutor = LocalAgentRunExecutor(
        runner: _StubRunner(({
          required onTextChunk,
          required onTrace,
          required cancellationToken,
        }) async {
          return AiChatRunFailed(
            runId: 'run-local-1',
            error: StateError('provider 500'),
            partialAnswer: 'partial',
            finalOutcome: 'modelError',
          );
        }),
        resolveInitialChat: _dummyChat,
        resolveConnectionTargets: (_) => const {},
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.rejected(),
      );

      final failedEvents = await failedExecutor
          .run(_sampleRequest(), AgentRunControl())
          .toList();
      expect(
        failedEvents.whereType<AgentStateChangedEvent>().last.state,
        AgentRunState.failed,
      );
      expect(
        (failedEvents.last as AgentRunCompletedEvent).error,
        isA<StateError>(),
      );

      final throwingExecutor = LocalAgentRunExecutor(
        runner: _StubRunner(({
          required onTextChunk,
          required onTrace,
          required cancellationToken,
        }) async {
          throw StateError('boom');
        }),
        resolveInitialChat: _dummyChat,
        resolveConnectionTargets: (_) => const {},
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.rejected(),
      );

      final throwEvents = await throwingExecutor
          .run(_sampleRequest(), AgentRunControl())
          .toList();
      expect(
        throwEvents.whereType<AgentStateChangedEvent>().last.state,
        AgentRunState.failed,
      );
      expect((throwEvents.last as AgentRunCompletedEvent).succeeded, isFalse);
    },
  );
}
