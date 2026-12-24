import 'package:feature_ai/feature_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/services/cloud_agent/cloud_agent_service.dart';

void main() {
  test('rejects cleartext gateway before reading credentials', () {
    expect(
      () => AppCloudAgentService(
        gatewayBaseUri: Uri.parse('http://example.test'),
        readAccessToken: () async => null,
      ),
      throwsArgumentError,
    );
  });
  test(
    'AppCloudAgentService exposes fail-closed transport boundaries',
    () async {
      final service = AppCloudAgentService(
        gatewayBaseUri: Uri.parse('https://relay.example.com'),
        readAccessToken: () async => 'token-123',
      );

      expect(service.gatewayBaseUri.host, 'relay.example.com');
      expect(await service.readAccessToken(), 'token-123');

      final request = AgentRunRequest(
        identity: const AgentRunIdentity(
          runId: 'run-1',
          chatId: 'chat-1',
          target: AgentExecutionTarget.cloud,
          model: 'gpt-5',
        ),
        prompt: AgentRunPrompt(
          userRequest: 'hello',
          messagesJson: const [
            {'role': 'user', 'content': 'hello'},
          ],
        ),
      );

      await expectLater(
        service.startRun(
          CloudAgentRunStartParams(
            request: request,
            providerBaseUrl: 'https://api.example.com/v1',
            apiFormat: LlmApiFormat.openAiChatCompletions,
            ephemeralApiKey: 'sk-ephemeral-1234567890',
          ),
        ),
        emitsError(isA<StateError>()),
      );

      await expectLater(
        service.resumeRun(runId: 'run-1', chatId: 'chat-1', lastSeq: 0),
        emitsError(isA<StateError>()),
      );

      await service.submitToolCallbackResult(
        const CloudAgentToolCallbackResponse(
          runId: 'run-1',
          callId: 'call-1',
          ok: true,
          redactedOutput: 'ok',
        ),
      );
      await service.provideEphemeralKey(
        runId: 'run-1',
        apiKey: 'sk-ephemeral-1234567890',
      );
      await service.cancelRun('run-1', reason: 'cancelled');
    },
  );
}
