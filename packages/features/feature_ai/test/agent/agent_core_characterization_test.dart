import 'package:feature_ai/ai_agent.dart';
import 'package:feature_ai/ai_llm.dart';
import 'package:feature_ai/ai_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ToolSecretPolicy characterization', () {
    const policy = ToolSecretPolicy();

    test('redacts tokens, headers, assignments, and URL query secrets', () {
      const sample =
          'Authorization: Bearer secret-jwt-123\n'
          'api_key=sk-abcdefghijklmnop1234\n'
          'https://api.example.com/v1?token=abc999&ok=1';
      final redacted = policy.redactText(sample);

      expect(redacted, isNot(contains('secret-jwt-123')));
      expect(redacted, isNot(contains('sk-abcdefghijklmnop1234')));
      expect(redacted, isNot(contains('abc999')));
      expect(redacted, contains(ToolSecretPolicy.redacted));

      final plainText = policy.redactText(
        'status=ok api_key=sk-abcdefghijklmnop1234',
      );
      expect(plainText, contains('status=ok'));
      expect(plainText, isNot(contains('sk-abcdefghijklmnop1234')));
    });

    test(
      'blocks suspicious secret paths, env dumps, and metadata endpoints',
      () {
        expect(policy.isSuspiciousPath('/home/user/.ssh/id_ed25519'), isTrue);
        expect(policy.isSuspiciousPath('/srv/app/.env.production'), isTrue);
        expect(policy.isSuspiciousPath('/var/log/nginx/access.log'), isFalse);

        expect(policy.blockedCommandReason('printenv'), isNotNull);
        expect(
          policy.blockedCommandReason(
            'curl http://169.254.169.254/latest/meta-data',
          ),
          isNotNull,
        );
        expect(policy.blockedCommandReason('cat ~/.ssh/id_rsa'), isNotNull);
        expect(policy.blockedCommandReason('uname -a'), isNull);
      },
    );

    test('redacts nested maps and JSON payloads recursively', () {
      final safe =
          policy.redactValue({
                'password': 'raw-password',
                'nested': {'api_key': 'secret-key', 'safe': 'ok'},
                'path': '/root/.aws/credentials',
              })
              as Map<String, dynamic>;

      expect(safe['password'], ToolSecretPolicy.redacted);
      expect((safe['nested'] as Map)['api_key'], ToolSecretPolicy.redacted);
      expect((safe['nested'] as Map)['safe'], 'ok');
      expect(safe['path'], ToolSecretPolicy.redacted);
    });
  });

  group('LlmCancellationToken & LlmTokenUsage characterization', () {
    test('fires onCancel once and immediately for late subscribers', () {
      final token = LlmCancellationToken();
      var calls = 0;
      token.onCancel(() => calls++);
      expect(token.isCancelled, isFalse);

      token.cancel();
      token.cancel();
      expect(token.isCancelled, isTrue);
      expect(calls, 1);

      var lateCalls = 0;
      token.onCancel(() => lateCalls++);
      expect(lateCalls, 1);
      expect(token.throwIfCancelled, throwsA(isA<LlmCancelledException>()));
    });

    test('parses flat and nested provider token usage fields', () {
      final usage = LlmTokenUsage.fromJson({
        'prompt_tokens': 120,
        'completion_tokens': '45',
        'total_tokens': 165,
        'prompt_tokens_details': {'cached_tokens': 80},
        'completion_tokens_details': {'reasoning_tokens': 15},
      });

      expect(usage.promptTokens, 120);
      expect(usage.completionTokens, 45);
      expect(usage.totalTokens, 165);
      expect(usage.promptCacheHitTokens, 80);
      expect(usage.reasoningTokens, 15);
      expect(usage.toJson()['prompt_tokens'], 120);
    });
  });

  group('LlmUrlUtils & LlmApiFormat & AgentModelProfile characterization', () {
    test('resolves OpenAI and Anthropic endpoints predictably', () {
      expect(
        LlmUrlUtils.resolveOpenAiCompatibleUrl(
          'https://api.example.com/v1/chat/completions',
          '/models',
        ),
        'https://api.example.com/v1/models',
      );
      expect(
        LlmUrlUtils.resolveAnthropicUrl(
          'https://api.anthropic.com/v1',
          '/v1/messages',
        ),
        'https://api.anthropic.com/v1/messages',
      );
      expect(
        LlmApiFormat.fromValue('anthropic_messages'),
        LlmApiFormat.anthropicMessages,
      );
      expect(
        LlmApiFormat.fromValue('unknown'),
        LlmApiFormat.openAiChatCompletions,
      );
    });

    test('resolves model roles according to fallback policy', () {
      const fallbackProfile = AgentModelProfile(
        mainModel: 'gpt-main',
        helperModel: 'gpt-mini',
        auditModel: '',
        fallbackPolicy: AgentModelFallbackPolicy.fallbackToMain,
      );
      expect(fallbackProfile.resolve(AgentModelRole.main), 'gpt-main');
      expect(fallbackProfile.resolve(AgentModelRole.helper), 'gpt-mini');
      expect(fallbackProfile.resolve(AgentModelRole.audit), 'gpt-main');

      const mainOnlyProfile = AgentModelProfile(
        mainModel: 'gpt-main',
        helperModel: 'gpt-mini',
        fallbackPolicy: AgentModelFallbackPolicy.mainOnly,
      );
      expect(mainOnlyProfile.usesSingleModel, isTrue);
      expect(mainOnlyProfile.resolve(AgentModelRole.helper), 'gpt-main');
    });
  });
}
