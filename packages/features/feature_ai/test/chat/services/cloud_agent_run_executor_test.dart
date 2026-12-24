import 'dart:async';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/ai_chat.dart';
import 'package:feature_ai/ai_tools.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCloudPort implements CloudAgentPort {
  final StreamController<CloudAgentServerMessage> controller =
      StreamController<CloudAgentServerMessage>();
  CloudAgentRunStartParams? lastStartParams;
  final List<CloudAgentToolCallbackResponse> submittedResults = [];
  final List<String> cancelledRunIds = [];

  @override
  Stream<CloudAgentServerMessage> startRun(CloudAgentRunStartParams params) {
    lastStartParams = params;
    return controller.stream;
  }

  @override
  Stream<CloudAgentServerMessage> resumeRun({
    required String runId,
    required String chatId,
    required int lastSeq,
  }) {
    return controller.stream;
  }

  @override
  Future<void> submitToolCallbackResult(
    CloudAgentToolCallbackResponse response,
  ) async {
    submittedResults.add(response);
  }

  @override
  Future<void> provideEphemeralKey({
    required String runId,
    required String apiKey,
  }) async {}

  @override
  Future<void> cancelRun(String runId, {String reason = ''}) async {
    cancelledRunIds.add(runId);
  }
}

class _FakeToolService implements AiToolService {
  final AiToolApprovalRequest? approvalRequest;
  final bool targetCurrent;
  final String output;

  _FakeToolService({
    this.approvalRequest,
    this.targetCurrent = true,
    this.output = 'ok',
  });

  @override
  Future<AiToolApprovalRequest?> approvalRequestFor(
    String name,
    Map<String, dynamic> args,
  ) async => approvalRequest;

  @override
  Future<bool> isApprovalTargetCurrent(AiToolApprovalRequest request) async =>
      targetCurrent;

  @override
  Future<String> execute(
    String name,
    Map<String, dynamic> args, {
    bool approvedWrite = false,
  }) async => output;

  @override
  Future<String> executeApproved(
    AiToolApprovalRequest approval,
    Map<String, dynamic> args,
  ) async => output;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AgentRunRequest _cloudRequest() => AgentRunRequest(
  identity: const AgentRunIdentity(
    runId: 'run-cloud-1',
    chatId: 'chat-1',
    target: AgentExecutionTarget.cloud,
    model: 'gpt-5',
  ),
  prompt: AgentRunPrompt(
    userRequest: 'check server',
    messagesJson: const [
      {'role': 'user', 'content': 'check server'},
    ],
  ),
);

void main() {
  test(
    'cloud callback cannot choose a different target or bypass a hidden tool',
    () async {
      final bridge = ClientToolBridge(
        toolService: _FakeToolService(),
        allowedTools: const {'sftp_read_text'},
        connectionId: 'selected',
        isCurrent: () => true,
        requestToolApproval: (_) async =>
            throw StateError('unexpected approval'),
      );
      for (final name in ['sftp_read_text', 'run_command']) {
        final result = await bridge.handleCallback(
          CloudAgentToolCallbackRequest(
            runId: 'r',
            callId: 'c',
            toolName: name,
            argumentsJson: '{"connectionId":"other","path":"test"}',
          ),
        );
        expect(result.ok, isFalse);
        expect(result.errorCode, 'INVALID_ARGUMENTS');
      }
    },
  );

  test(
    'CloudAgentRunExecutor streams events and bridges SSH tool callbacks with redaction',
    () async {
      final port = _FakeCloudPort();
      final bridge = ClientToolBridge(
        toolService: _FakeToolService(
          output: 'uptime: 10d api_key=sk-secret1234567890abcd',
        ),
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.approved(),
      );
      final executor = CloudAgentRunExecutor(
        cloudPort: port,
        loadRuntimeSnapshot: () async => AiRuntimeConnectionSnapshot(
          settings: const AiConnectionSettings(
            baseUrl: 'https://api.example.com/v1',
            model: 'gpt-5',
            contextWindowTokens: 16384,
            timeoutSeconds: 30,
            deepSeekThinkingEnabled: false,
            deepSeekReasoningEffort: 'high',
            openAiReasoningEffort: '',
            webSearchEnabled: false,
            webSearchMaxResults: 5,
            webSearchEngine: 'duckduckgo',
            quarkSearchEndpoint: '',
            hasQuarkApiKey: false,
            hasApiKey: true,
            activeApiKeyId: 'k-1',
            activeApiKeyMasked: 'sk-***',
            useCustomPrompts: false,
            customSystemPrompt: '',
            customPlannerPrompt: '',
            customOperatorPrompt: '',
            customExplorePrompt: '',
            customReviewerPrompt: '',
            customSummarizerPrompt: '',
            customCoordinatorPrompt: '',
            toolCallBudget: 16,
            postToolReviewEnabled: false,
            multiAgentEnabled: false,
            multiAgentMaxAgents: 2,
            maxImageSizeBytes: 5 * 1024 * 1024,
            maxFileSizeBytes: 10 * 1024 * 1024,
          ),
          apiKey: 'sk-ephemeral-client-key-1234',
        ),
        toolBridge: bridge,
      );

      final now = DateTime.utc(2026, 12, 3);
      final eventsFuture = executor
          .run(_cloudRequest(), AgentRunControl())
          .toList();

      port.controller.add(
        CloudAgentStateMessage(
          runId: 'run-cloud-1',
          seq: 1,
          timestamp: now,
          state: AgentRunState.running,
        ),
      );
      port.controller.add(
        CloudAgentToolCallbackMessage(
          runId: 'run-cloud-1',
          seq: 2,
          timestamp: now,
          request: const CloudAgentToolCallbackRequest(
            runId: 'run-cloud-1',
            callId: 'call-1',
            toolName: 'ssh.run_command',
            argumentsJson: '{"command":"uptime"}',
          ),
        ),
      );
      port.controller.add(
        CloudAgentTextMessage(
          runId: 'run-cloud-1',
          seq: 3,
          timestamp: now,
          chunk: 'Server is up.',
        ),
      );
      port.controller.add(
        CloudAgentCompletedMessage(
          runId: 'run-cloud-1',
          seq: 4,
          timestamp: now,
          finalOutcome: 'success',
          answer: 'Server is up.',
        ),
      );
      await port.controller.close();

      final events = await eventsFuture;
      expect(
        port.lastStartParams?.ephemeralApiKey,
        'sk-ephemeral-client-key-1234',
      );
      expect(
        events.whereType<AgentTextChunkEvent>().single.chunk,
        'Server is up.',
      );
      expect((events.last as AgentRunCompletedEvent).succeeded, isTrue);

      // Wait one microtask for async tool callback submission.
      await Future<void>.delayed(Duration.zero);
      expect(port.submittedResults, hasLength(1));
      expect(port.submittedResults.single.ok, isTrue);
      expect(
        port.submittedResults.single.redactedOutput,
        isNot(contains('sk-secret1234567890abcd')),
      );
      expect(
        port.submittedResults.single.redactedOutput,
        contains(ToolSecretPolicy.redacted),
      );
    },
  );

  test(
    'ClientToolBridge fails closed on stale target snapshot or denied approval',
    () async {
      const approval = AiToolApprovalRequest(
        toolName: 'ssh.run_command',
        approvalType: 'remote_command',
        connectionId: 'conn-prod',
        connectionName: 'Prod',
        command: 'systemctl restart nginx',
        reason: 'State-changing remote command requires approval',
      );

      final staleBridge = ClientToolBridge(
        toolService: _FakeToolService(
          approvalRequest: approval,
          targetCurrent: false,
        ),
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.approved(),
      );
      final staleRes = await staleBridge.handleCallback(
        const CloudAgentToolCallbackRequest(
          runId: 'run-1',
          callId: 'c-stale',
          toolName: 'ssh.run_command',
          argumentsJson: '{"command":"systemctl restart nginx"}',
        ),
      );
      expect(staleRes.ok, isFalse);
      expect(staleRes.errorCode, 'STALE_TARGET_SNAPSHOT');

      final denyBridge = ClientToolBridge(
        toolService: _FakeToolService(
          approvalRequest: approval,
          targetCurrent: true,
        ),
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.rejected(feedback: 'Denied by user'),
      );
      final denyRes = await denyBridge.handleCallback(
        const CloudAgentToolCallbackRequest(
          runId: 'run-1',
          callId: 'c-deny',
          toolName: 'ssh.run_command',
          argumentsJson: '{"command":"systemctl restart nginx"}',
        ),
      );
      expect(denyRes.ok, isFalse);
      expect(denyRes.errorCode, 'APPROVAL_DENIED');
    },
  );

  test(
    'AgentRunExecutorRouter selects target and fails closed when cloud unconfigured',
    () {
      final fakeLocal = _NoopExecutor(AgentExecutionTarget.local);
      final fakeCloud = _NoopExecutor(AgentExecutionTarget.cloud);

      final localOnlyRouter = AgentRunExecutorRouter(localExecutor: fakeLocal);
      expect(localOnlyRouter.supportsCloud, isFalse);
      expect(
        localOnlyRouter.resolve(AgentExecutionTarget.local),
        same(fakeLocal),
      );
      expect(
        () => localOnlyRouter.resolve(AgentExecutionTarget.cloud),
        throwsStateError,
      );

      final hybridRouter = AgentRunExecutorRouter(
        localExecutor: fakeLocal,
        cloudExecutor: fakeCloud,
      );
      expect(hybridRouter.supportsCloud, isTrue);
      expect(hybridRouter.resolve(AgentExecutionTarget.cloud), same(fakeCloud));
    },
  );

  test(
    'CloudAgentRunExecutor handles cancellation and ClientToolBridge rejects malformed args',
    () async {
      final port = _FakeCloudPort();
      final bridge = ClientToolBridge(
        toolService: _FakeToolService(),
        requestToolApproval: (_) async =>
            const AiToolApprovalDecision.approved(),
      );
      final executor = CloudAgentRunExecutor(
        cloudPort: port,
        loadRuntimeSnapshot: () async => AiRuntimeConnectionSnapshot(
          settings: const AiConnectionSettings(
            baseUrl: 'https://api.example.com/v1',
            model: 'gpt-5',
            contextWindowTokens: 16384,
            timeoutSeconds: 30,
            deepSeekThinkingEnabled: false,
            deepSeekReasoningEffort: 'high',
            openAiReasoningEffort: '',
            webSearchEnabled: false,
            webSearchMaxResults: 5,
            webSearchEngine: 'duckduckgo',
            quarkSearchEndpoint: '',
            hasQuarkApiKey: false,
            hasApiKey: true,
            activeApiKeyId: 'k-1',
            activeApiKeyMasked: 'sk-***',
            useCustomPrompts: false,
            customSystemPrompt: '',
            customPlannerPrompt: '',
            customOperatorPrompt: '',
            customExplorePrompt: '',
            customReviewerPrompt: '',
            customSummarizerPrompt: '',
            customCoordinatorPrompt: '',
            toolCallBudget: 16,
            postToolReviewEnabled: false,
            multiAgentEnabled: false,
            multiAgentMaxAgents: 2,
            maxImageSizeBytes: 5 * 1024 * 1024,
            maxFileSizeBytes: 10 * 1024 * 1024,
          ),
          apiKey: 'sk-ephemeral-client-key-1234',
        ),
        toolBridge: bridge,
      );

      final cancelledControl = AgentRunControl()..cancel();
      final cancelledEvents = await executor
          .run(_cloudRequest(), cancelledControl)
          .toList();
      expect(port.cancelledRunIds, contains('run-cloud-1'));
      expect(
        cancelledEvents.whereType<AgentStateChangedEvent>().single.state,
        AgentRunState.cancelled,
      );
      expect(
        (cancelledEvents.last as AgentRunCompletedEvent).finalOutcome,
        'cancelled',
      );

      final badJsonRes = await bridge.handleCallback(
        const CloudAgentToolCallbackRequest(
          runId: 'r-1',
          callId: 'c-1',
          toolName: 'ssh.run_command',
          argumentsJson: '{not-json',
        ),
      );
      expect(badJsonRes.ok, isFalse);
      expect(badJsonRes.errorCode, 'INVALID_ARGUMENTS');

      final arrayArgsRes = await bridge.handleCallback(
        const CloudAgentToolCallbackRequest(
          runId: 'r-1',
          callId: 'c-2',
          toolName: 'ssh.run_command',
          argumentsJson: '["not-a-map"]',
        ),
      );
      expect(arrayArgsRes.ok, isFalse);
      expect(arrayArgsRes.errorCode, 'INVALID_ARGUMENTS');
    },
  );
}

final class _NoopExecutor implements AgentRunExecutor {
  @override
  final AgentExecutionTarget target;
  const _NoopExecutor(this.target);

  @override
  Stream<AgentRunEvent> run(AgentRunRequest request, AgentRunControl control) =>
      const Stream.empty();
}
