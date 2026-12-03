import 'dart:convert';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('ToolSecretPolicy', () {
    const policy = ToolSecretPolicy();

    test('redacts PEM keys, headers, tokens, assignments, and URL secrets', () {
      const pem =
          '-----BEGIN OPENSSH PRIVATE KEY-----\nSECRET\n-----END OPENSSH PRIVATE KEY-----';
      expect(policy.redactText(pem), ToolSecretPolicy.redacted);
      expect(
        policy.redactText('Authorization: Bearer tok123456'),
        'Authorization: ${ToolSecretPolicy.redacted}',
      );
      expect(
        policy.redactText('Cookie: session=abc'),
        'Cookie: ${ToolSecretPolicy.redacted}',
      );
      expect(
        policy.redactText('password="my-secret"'),
        'password=${ToolSecretPolicy.redacted}',
      );
      expect(
        policy.redactText('x=sk-1234567890abcdef1234'),
        'x=${ToolSecretPolicy.redacted}',
      );
      expect(
        policy.previewText('a' * 25, maxChars: 10),
        endsWith('...[truncated]'),
      );
    });

    test(
      'redacts maps, lists, JSON strings, and blocks dangerous commands',
      () {
        final safe = policy.redactJsonText(
          jsonEncode({
            'api_key': 'raw',
            'items': ['/home/u/.ssh/id_rsa', 'ok'],
          }),
        );
        expect(safe, isNot(contains('raw')));
        expect(safe, isNot(contains('id_rsa')));
        expect(safe, contains('ok'));
        expect(
          policy.redactJsonText('not-json password=123'),
          contains(ToolSecretPolicy.redacted),
        );
        expect(
          policy.safeJson(
            {'secret': 'xyz'},
            truncateLongStrings: true,
            maxChars: 5,
          ),
          isNot(contains('xyz')),
        );

        expect(policy.blockedCommandReason('env'), isNotNull);
        expect(policy.blockedCommandReason('curl 169.254.169.254'), isNotNull);
        expect(policy.blockedCommandReason('cat /etc/shadow'), isNotNull);
        expect(policy.blockedCommandReason('ls -la'), isNull);
        expect(policy.blockedCommandReason('   '), isNull);
      },
    );
  });

  group('LLM runtime, URL utils, and request size guard', () {
    test('cancellation token and token usage work in pure Dart', () {
      final token = LlmCancellationToken();
      var fired = 0;
      token.onCancel(() => fired++);
      token.cancel();
      token.cancel();
      expect(fired, 1);
      expect(token.throwIfCancelled, throwsA(isA<LlmCancelledException>()));
      expect(const LlmCancelledException().toString(), contains('cancelled'));

      final usage = LlmTokenUsage.fromJson({
        'prompt_tokens': 10,
        'completion_tokens': 5,
        'total_tokens': 15,
        'prompt_cache_hit_tokens': 4,
        'prompt_cache_miss_tokens': 6,
        'reasoning_tokens': 2,
      });
      expect(usage.toJson()['total_tokens'], 15);
    });

    test(
      'resolves OpenAI and Anthropic URLs and detects unsupported tools',
      () {
        expect(
          LlmUrlUtils.resolveOpenAiCompatibleUrl(
            'https://api.openai.com/v1/responses',
            '/chat/completions',
          ),
          'https://api.openai.com/v1/chat/completions',
        );
        expect(
          LlmUrlUtils.resolveAnthropicUrl(
            'https://api.anthropic.com/v1/messages',
            '/v1/models',
          ),
          'https://api.anthropic.com/v1/models',
        );
        expect(
          LlmUrlUtils.looksLikeToolUnsupportedError(
            'Error: tool_choice unsupported',
          ),
          isTrue,
        );
        expect(
          LlmUrlUtils.looksLikeToolUnsupportedError('rate limited'),
          isFalse,
        );
        expect(
          LlmApiFormat.fromValue('openai_responses'),
          LlmApiFormat.openAiResponses,
        );
        expect(
          LlmApiFormat.fromValue(null),
          LlmApiFormat.openAiChatCompletions,
        );
      },
    );

    test('enforces serialized UTF-8 byte ceiling', () {
      final body = {'k': '中文'};
      final encoded = encodeBoundedJsonRequest(body, maxBytes: 100);
      expect(encoded, jsonEncode(body));
      expect(
        () => encodeBoundedJsonRequest(body, maxBytes: 2),
        throwsA(isA<LlmRequestPayloadTooLargeException>()),
      );
      expect(
        () => encodeBoundedJsonRequest(body, maxBytes: -1),
        throwsArgumentError,
      );
    });

    test('resolves AgentModelProfile roles', () {
      const profile = AgentModelProfile(
        mainModel: 'm',
        helperModel: 'h',
        auditModel: 'a',
      );
      expect(profile.usesSingleModel, isFalse);
      expect(profile.resolve(AgentModelRole.main), 'm');
      expect(profile.resolve(AgentModelRole.helper), 'h');
      expect(profile.resolve(AgentModelRole.audit), 'a');
    });
  });
}
