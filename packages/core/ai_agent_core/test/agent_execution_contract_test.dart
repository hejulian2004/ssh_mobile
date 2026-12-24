import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('AgentExecutionTarget & AgentRunState', () {
    test('parses known and fallback values', () {
      expect(
        AgentExecutionTarget.fromValue('local'),
        AgentExecutionTarget.local,
      );
      expect(
        AgentExecutionTarget.fromValue('cloud'),
        AgentExecutionTarget.cloud,
      );
      expect(
        AgentExecutionTarget.fromValue('invalid'),
        AgentExecutionTarget.local,
      );
      expect(AgentExecutionTarget.fromValue(null), AgentExecutionTarget.local);

      expect(
        AgentRunState.fromValue('awaiting_client'),
        AgentRunState.awaitingClient,
      );
      expect(
        AgentRunState.fromValue('awaiting_key'),
        AgentRunState.awaitingKey,
      );
      expect(AgentRunState.fromValue(null), AgentRunState.starting);
      expect(AgentRunState.fromValue('other'), AgentRunState.starting);

      expect(AgentRunState.running.isTerminal, isFalse);
      expect(AgentRunState.awaitingClient.isTerminal, isFalse);
      expect(AgentRunState.completed.isTerminal, isTrue);
      expect(AgentRunState.cancelled.isTerminal, isTrue);
      expect(AgentRunState.failed.isTerminal, isTrue);
    });
  });

  group('AgentTargetSnapshot', () {
    test('serializes round-trip with equality and hashCode', () {
      const snapshot = AgentTargetSnapshot(
        connectionId: 'conn-1',
        displayName: 'Prod Web',
        hostFingerprint: 'SHA256:abc',
        hostLabel: '10.0.0.5:22',
      );
      final restored = AgentTargetSnapshot.fromJson(snapshot.toJson());
      expect(restored, equals(snapshot));
      expect(restored.hashCode, equals(snapshot.hashCode));
    });
  });

  group('AgentApprovalDecision & AgentRunRequest & AgentRunControl', () {
    test('exposes immutable collections and approval flags', () {
      expect(const AgentApprovalDecision.approveOnce().isApproved, isTrue);
      expect(const AgentApprovalDecision.approveSession().isApproved, isTrue);
      expect(const AgentApprovalDecision.deny('blocked').isApproved, isFalse);

      final request = AgentRunRequest(
        identity: const AgentRunIdentity(
          runId: 'run-1',
          chatId: 'chat-1',
          target: AgentExecutionTarget.cloud,
          model: 'gpt-5',
        ),
        prompt: AgentRunPrompt(
          userRequest: 'check uptime',
          messagesJson: [
            {'role': 'user', 'content': 'check uptime'},
          ],
          language: AgentLanguage.en,
        ),
        scope: AgentRunScope(
          allowedTools: {'sandbox.shell'},
          selectedConnectionIds: {'conn-1'},
          targetSnapshots: const {
            'conn-1': AgentTargetSnapshot(
              connectionId: 'conn-1',
              displayName: 'Prod',
            ),
          },
          memorySources: const ['mem-1'],
        ),
        options: const AgentRunOptions(
          planMode: true,
          hasApprovedPlan: true,
          forceContextCompression: true,
        ),
      );

      expect(request.runId, 'run-1');
      expect(request.chatId, 'chat-1');
      expect(request.target, AgentExecutionTarget.cloud);
      expect(request.model, 'gpt-5');
      expect(request.userRequest, 'check uptime');
      expect(request.language, AgentLanguage.en);
      expect(request.targetSnapshots['conn-1']?.displayName, 'Prod');
      expect(request.planMode, isTrue);
      expect(request.hasApprovedPlan, isTrue);
      expect(request.forceContextCompression, isTrue);
      expect(() => request.messagesJson.add({}), throwsUnsupportedError);
      expect(() => request.allowedTools!.add('x'), throwsUnsupportedError);
      expect(
        () => request.selectedConnectionIds.add('x'),
        throwsUnsupportedError,
      );
      expect(() => request.memorySources.add('x'), throwsUnsupportedError);

      final control = AgentRunControl();
      expect(control.isCancelled, isFalse);
      control.cancel();
      expect(control.isCancelled, isTrue);
    });

    test('constructs AgentRunEvent variants', () {
      final now = DateTime.utc(2026, 12, 3);
      final chunk = AgentTextChunkEvent(
        runId: 'run-1',
        seq: 1,
        timestamp: now,
        chunk: 'hi',
      );
      final trace = AgentTraceRunEvent(
        runId: 'run-1',
        seq: 2,
        timestamp: now,
        kind: 'tool',
        title: 'shell',
        content: 'uptime',
      );
      final state = AgentStateChangedEvent(
        runId: 'run-1',
        seq: 3,
        timestamp: now,
        state: AgentRunState.awaitingClient,
        detail: 'waiting for ssh callback',
      );
      final done = AgentRunCompletedEvent(
        runId: 'run-1',
        seq: 4,
        timestamp: now,
        finalOutcome: 'success',
        answer: 'hi',
      );
      final failed = AgentRunCompletedEvent(
        runId: 'run-1',
        seq: 5,
        timestamp: now,
        finalOutcome: 'failed',
        answer: '',
        error: StateError('boom'),
      );

      expect(chunk.chunk, 'hi');
      expect(trace.kind, 'tool');
      expect(state.state, AgentRunState.awaitingClient);
      expect(done.succeeded, isTrue);
      expect(failed.succeeded, isFalse);
    });
  });
}
