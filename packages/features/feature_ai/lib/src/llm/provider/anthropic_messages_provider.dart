import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/llm/runtime/llm_runtime_types.dart';
import 'llm_provider_adapter.dart';
import 'llm_provider_types.dart';
import 'llm_request_size_guard.dart';
import 'llm_url_utils.dart';

class _StreamingAnthropicToolCall {
  String id;
  String name;
  final StringBuffer inputJsonBuffer = StringBuffer();

  _StreamingAnthropicToolCall({required this.id, required this.name});
}

class AnthropicMessagesProvider implements LlmProviderAdapter {
  const AnthropicMessagesProvider();

  @override
  Future<List<String>> fetchModels({
    required String baseUrl,
    String? apiKey,
  }) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw StateError('API key is not configured.');
    }
    _assertValidHeaderApiKey(apiKey);

    final endpoint = Uri.parse(_joinUrl(baseUrl, '/v1/models'));
    final client = http.Client();
    final startedAt = DateTime.now();
    AppLogService.instance.info(
      'Anthropic models request sent',
      details: 'endpoint=$endpoint',
    );
    try {
      final response = await client
          .get(
            endpoint,
            headers: {'x-api-key': apiKey, 'anthropic-version': '2023-06-01'},
          )
          .timeout(const Duration(seconds: 30));

      final body = response.body;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogService.instance.warning(
          'Anthropic models request failed',
          details:
              'status=${response.statusCode} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} bodyChars=${body.length}',
        );
        throw StateError('Fetch models failed (${response.statusCode}): $body');
      }

      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final data = decoded['data'];
      final models = <String>[];
      if (data is List) {
        for (final item in data) {
          if (item is Map && item['id'] is String) {
            models.add((item['id'] as String).trim());
          } else if (item is String) {
            models.add(item.trim());
          }
        }
      }
      models.removeWhere((item) => item.isEmpty);
      models.sort();
      AppLogService.instance.info(
        'Anthropic models received',
        details:
            'count=${models.length} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds}',
      );
      return models;
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Anthropic models request error',
        error: e,
        stackTrace: stackTrace,
        details: 'endpoint=$endpoint',
      );
      rethrow;
    } finally {
      client.close();
    }
  }

  @override
  Future<LlmProviderResult> complete(LlmProviderRequest request) async {
    _assertValidHeaderApiKey(request.apiKey);
    final endpoint = Uri.parse(_joinUrl(request.baseUrl, '/v1/messages'));
    request.cancellationToken?.throwIfCancelled();

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();
      request.cancellationToken?.onCancel(() => client.close());
      try {
        final requestBody = _buildMessageRequest(request, stream: false);

        request.cancellationToken?.throwIfCancelled();

        final encodedBody = encodeBoundedJsonRequest(requestBody);

        final response = await client
            .post(
              endpoint,
              headers: {
                'x-api-key': request.apiKey,
                'anthropic-version': '2023-06-01',
                'Content-Type': 'application/json',
              },
              body: encodedBody,
            )
            .timeout(Duration(seconds: request.timeoutSeconds));

        final body = response.body;
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw StateError(
            'Anthropic completion failed (${response.statusCode}): $body',
          );
        }

        return _parseCompletion(body);
      } catch (e, stackTrace) {
        if (request.cancellationToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        final canRetry = _isRetryableNetworkError(e) && attempt < 3;
        if (canRetry) {
          AppLogService.instance.warning(
            'Anthropic completion network error, retrying',
            details:
                'endpoint=$endpoint model=${request.model} attempt=${attempt + 1} error=$e',
          );
          await _delayBeforeNetworkRetry(attempt, request.cancellationToken);
          continue;
        }
        AppLogService.instance.error(
          'Anthropic completion request error',
          error: e,
          stackTrace: stackTrace,
          details:
              'endpoint=$endpoint model=${request.model} attempt=${attempt + 1}',
        );
        rethrow;
      } finally {
        client.close();
      }
    }
    throw StateError('Anthropic completion failed after network retries.');
  }

  @override
  Future<LlmProviderResult> streamChat(LlmProviderRequest request) async {
    _assertValidHeaderApiKey(request.apiKey);
    final endpoint = Uri.parse(_joinUrl(request.baseUrl, '/v1/messages'));

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();
      request.cancellationToken?.onCancel(() => client.close());
      final startedAt = DateTime.now();
      final events = _AnthropicStreamEvents(request.onTextDelta);

      AppLogService.instance.info(
        'Anthropic stream request sent',
        details:
            'endpoint=$endpoint model=${request.model} messages=${request.messages.length} attempt=${attempt + 1}',
      );

      try {
        request.cancellationToken?.throwIfCancelled();

        final requestBody = _buildMessageRequest(request, stream: true);

        final encodedBody = encodeBoundedJsonRequest(requestBody);

        request.cancellationToken?.throwIfCancelled();

        final httpRequest = http.Request('POST', endpoint);
        httpRequest.headers.addAll({
          'x-api-key': request.apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        });
        httpRequest.body = encodedBody;

        final response = await client
            .send(httpRequest)
            .timeout(Duration(seconds: request.timeoutSeconds));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          final body = await response.stream.bytesToString();
          AppLogService.instance.warning(
            'Anthropic stream request failed',
            details:
                'status=${response.statusCode} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} bodyChars=${body.length}',
          );
          throw StateError(
            'Anthropic stream failed (${response.statusCode}): $body',
          );
        }

        final lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter());

        await for (final line in lines) {
          request.cancellationToken?.throwIfCancelled();
          events.acceptLine(line);
        }

        final result = events.result();
        AppLogService.instance.info(
          'Anthropic stream response completed',
          details:
              'elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} chunks=${events.chunkCount} toolCalls=${result.toolCalls.length} attempt=${attempt + 1}',
        );
        return result;
      } catch (e, stackTrace) {
        if (request.cancellationToken?.isCancelled == true ||
            e is LlmCancelledException) {
          AppLogService.instance.info(
            'Anthropic stream cancelled',
            details: 'endpoint=$endpoint model=${request.model}',
          );
          throw const LlmCancelledException();
        }
        final canRetry =
            _isRetryableNetworkError(e) && !events.hasOutput && attempt < 3;
        if (canRetry) {
          AppLogService.instance.warning(
            'Anthropic stream network error, retrying',
            details:
                'endpoint=$endpoint model=${request.model} attempt=${attempt + 1} error=$e',
          );
          await _delayBeforeNetworkRetry(attempt, request.cancellationToken);
          continue;
        }
        AppLogService.instance.error(
          'Anthropic stream request error',
          error: e,
          stackTrace: stackTrace,
          details:
              'endpoint=$endpoint model=${request.model} attempt=${attempt + 1}',
        );
        rethrow;
      } finally {
        client.close();
      }
    }
    throw StateError('Anthropic stream failed after network retries.');
  }

  // NOTE: This returns an OpenAI-style canonical message v1 Map.
  // It will be converted to Anthropic tool_use blocks in _convertOpenAiMessagesToAnthropic.
  // TODO: Introduce LlmCanonicalMessage to fully replace OpenAI-style Maps internally.
  @override
  Map<String, dynamic> buildAssistantToolCallMessage({
    required String? text,
    required List<LlmProviderToolCall> toolCalls,
    String? reasoningContent,
  }) {
    return {
      'role': 'assistant',
      'content': text ?? '',
      'tool_calls': [
        for (final call in toolCalls)
          {
            'id': call.id,
            'type': 'function',
            'function': {'name': call.name, 'arguments': call.argumentsJson},
          },
      ],
      if (reasoningContent != null && reasoningContent.trim().isNotEmpty)
        'reasoning_content': reasoningContent,
    };
  }

  // NOTE: This returns an OpenAI-style canonical message v1 Map.
  // It will be converted to Anthropic tool_result blocks in _convertOpenAiMessagesToAnthropic.
  // TODO: Introduce LlmCanonicalMessage to fully replace OpenAI-style Maps internally.
  @override
  Map<String, dynamic> buildToolResultMessage({
    required LlmProviderToolCall call,
    required String result,
  }) {
    return {'role': 'tool', 'tool_call_id': call.id, 'content': result};
  }

  String _joinUrl(String baseUrl, String path) {
    return LlmUrlUtils.resolveAnthropicUrl(baseUrl, path);
  }

  Map<String, dynamic> _buildMessageRequest(
    LlmProviderRequest request, {
    required bool stream,
  }) {
    String? systemPrompt;
    final messages = _convertOpenAiMessagesToAnthropic(
      request.messages,
      onSystemPrompt: (value) => systemPrompt = value,
    );
    return {
      'model': request.model,
      'messages': messages,
      'system': ?systemPrompt,
      'max_tokens': 4096,
      if (request.includeTools && request.tools.isNotEmpty)
        'tools': _convertOpenAiToolsToAnthropic(request.tools),
      if (stream) 'stream': true,
    };
  }

  LlmProviderResult _parseCompletion(String body) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final contents = decoded['content'] as List? ?? const [];
    final text = StringBuffer();
    final tools = <LlmProviderToolCall>[];
    for (final item in contents) {
      if (item is! Map) continue;
      switch (item['type']) {
        case 'text':
          text.write(item['text'] ?? '');
        case 'tool_use':
          final id = item['id'] as String? ?? '';
          final name = item['name'] as String? ?? '';
          final input = item['input'] as Map? ?? const {};
          tools.add(
            LlmProviderToolCall(
              id: id,
              name: name,
              argumentsJson: jsonEncode(input),
            ),
          );
      }
    }
    return LlmProviderResult(
      text: text.toString(),
      toolCalls: tools,
      usage: _parseCompletionUsage(decoded['usage'] as Map?),
    );
  }

  LlmTokenUsage? _parseCompletionUsage(Map<dynamic, dynamic>? usage) {
    if (usage == null) return null;
    final input = usage['input_tokens'] as int? ?? 0;
    final output = usage['output_tokens'] as int? ?? 0;
    return LlmTokenUsage(
      promptTokens: input,
      completionTokens: output,
      totalTokens: input + output,
      promptCacheHitTokens: usage['cache_read_input_tokens'] as int?,
      promptCacheMissTokens: usage['cache_creation_input_tokens'] as int?,
      reasoningTokens: null,
    );
  }

  List<Map<String, dynamic>> _convertOpenAiMessagesToAnthropic(
    List<Map<String, dynamic>> openAiMessages, {
    required void Function(String systemPrompt) onSystemPrompt,
  }) {
    final messages = <Map<String, dynamic>>[];
    final systemPrompt = StringBuffer();
    for (final message in openAiMessages) {
      final content = message['content'];
      switch (message['role']) {
        case 'system':
          if (content is String) {
            if (systemPrompt.isNotEmpty) systemPrompt.write('\n\n');
            systemPrompt.write(content);
          }
        case 'user':
          messages.add({'role': 'user', 'content': content ?? ''});
        case 'assistant':
          messages.add({
            'role': 'assistant',
            'content': _convertAssistantContent(
              content,
              message['tool_calls'] as List?,
            ),
          });
        case 'tool':
          _appendToolResult(
            messages,
            message['tool_call_id'] ?? '',
            content ?? '',
          );
      }
    }
    if (systemPrompt.isNotEmpty) onSystemPrompt(systemPrompt.toString());
    return _mergeAdjacentMessages(messages);
  }

  Object _convertAssistantContent(Object? content, List<dynamic>? toolCalls) {
    if (toolCalls == null || toolCalls.isEmpty) return content ?? '';
    final blocks = <Map<String, dynamic>>[
      if (content is String && content.isNotEmpty)
        {'type': 'text', 'text': content},
    ];
    for (final call in toolCalls) {
      if (call is! Map) continue;
      final function = call['function'] as Map?;
      final name = function?['name'] as String? ?? '';
      final arguments = function?['arguments'] as String? ?? '';
      final input = _decodeToolInput(arguments);
      blocks.add({
        'type': 'tool_use',
        'id': call['id'] as String? ?? '',
        'name': name,
        'input': input,
      });
    }
    return blocks;
  }

  Map<String, dynamic> _decodeToolInput(String arguments) {
    if (arguments.isEmpty) return {};
    try {
      return jsonDecode(arguments) as Map<String, dynamic>;
    } catch (_) {
      return {'raw_arguments': arguments};
    }
  }

  void _appendToolResult(
    List<Map<String, dynamic>> messages,
    Object toolCallId,
    Object content,
  ) {
    final block = {
      'type': 'tool_result',
      'tool_use_id': toolCallId,
      'content': content,
    };
    if (messages.isNotEmpty && messages.last['role'] == 'user') {
      final previous = messages.last['content'];
      if (previous is List) {
        previous.add(block);
        return;
      }
    }
    messages.add({
      'role': 'user',
      'content': [block],
    });
  }

  List<Map<String, dynamic>> _mergeAdjacentMessages(
    List<Map<String, dynamic>> messages,
  ) {
    final merged = <Map<String, dynamic>>[];
    for (final message in messages) {
      if (merged.isEmpty || merged.last['role'] != message['role']) {
        merged.add(message);
        continue;
      }
      final previous = merged.last;
      final left = previous['content'];
      final right = message['content'];
      if (left is String && right is String) {
        previous['content'] = '$left\n\n$right';
        continue;
      }
      previous['content'] = [
        ..._asContentBlocks(left),
        ..._asContentBlocks(right),
      ];
    }
    return merged;
  }

  List<dynamic> _asContentBlocks(Object? content) => content is List
      ? content
      : [
          {'type': 'text', 'text': content},
        ];

  List<Map<String, dynamic>> _convertOpenAiToolsToAnthropic(
    List<Map<String, dynamic>> openAiTools,
  ) {
    final anthropicTools = <Map<String, dynamic>>[];
    for (final tool in openAiTools) {
      if (tool['type'] == 'function') {
        final function = tool['function'] as Map<String, dynamic>?;
        if (function != null) {
          anthropicTools.add({
            'name': function['name'],
            'description': function['description'] ?? '',
            'input_schema':
                function['parameters'] ?? {'type': 'object', 'properties': {}},
          });
        }
      }
    }
    return anthropicTools;
  }

  bool _isRetryableNetworkError(Object error) {
    final name = error.runtimeType.toString();
    return name.contains('SocketException') ||
        name.contains('HttpException') ||
        name.contains('HandshakeException') ||
        name.contains('TlsException') ||
        name.contains('IOException') ||
        name.contains('ClientException');
  }

  Future<void> _delayBeforeNetworkRetry(
    int attempt,
    LlmCancellationToken? cancellationToken,
  ) async {
    cancellationToken?.throwIfCancelled();
    await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
    cancellationToken?.throwIfCancelled();
  }

  void _assertValidHeaderApiKey(String apiKey) {
    if (apiKey.contains(RegExp(r'[\r\n\t]')) ||
        apiKey.contains('package:flutter/') ||
        apiKey.contains('Failed assertion') ||
        apiKey.contains('docs.flutter.dev/testing/errors')) {
      throw const FormatException(
        'Invalid API key. Please re-enter the provider API key in LLM settings.',
      );
    }
  }
}

/// Collects the decoded SSE events for one request attempt.
final class _AnthropicStreamEvents {
  _AnthropicStreamEvents(this._onTextDelta);

  final void Function(String)? _onTextDelta;
  final _chunks = <String>[];
  final _toolCalls = <int, _StreamingAnthropicToolCall>{};
  int _inputTokens = 0;
  int _outputTokens = 0;
  int? _cacheHitTokens;
  int? _cacheMissTokens;

  bool get hasOutput => _chunks.isNotEmpty || _toolCalls.isNotEmpty;
  int get chunkCount => _chunks.length;

  void acceptLine(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('data:')) return;
    final data = trimmed.substring(5).trim();
    if (data.isEmpty) return;

    final event = jsonDecode(data) as Map<String, dynamic>;
    switch (event['type']) {
      case 'message_start':
        _startMessage(event['message'] as Map?);
      case 'content_block_start':
        _startContentBlock(event);
      case 'content_block_delta':
        _appendContentDelta(event);
      case 'message_delta':
        _updateUsage(event['usage'] as Map?);
    }
  }

  void _startMessage(Map<dynamic, dynamic>? message) {
    final usage = message?['usage'] as Map?;
    if (usage == null) return;
    _inputTokens = usage['input_tokens'] as int? ?? 0;
    _outputTokens = usage['output_tokens'] as int? ?? 0;
    _cacheHitTokens = usage['cache_read_input_tokens'] as int?;
    _cacheMissTokens = usage['cache_creation_input_tokens'] as int?;
  }

  void _startContentBlock(Map<String, dynamic> event) {
    final index = event['index'] as int? ?? 0;
    final block = event['content_block'] as Map?;
    if (block == null || block['type'] != 'tool_use') return;
    _toolCalls[index] = _StreamingAnthropicToolCall(
      id: block['id'] as String? ?? '',
      name: block['name'] as String? ?? '',
    );
  }

  void _appendContentDelta(Map<String, dynamic> event) {
    final index = event['index'] as int? ?? 0;
    final delta = event['delta'] as Map?;
    if (delta == null) return;
    switch (delta['type']) {
      case 'text_delta':
        final text = delta['text'] as String? ?? '';
        if (text.isEmpty) return;
        _chunks.add(text);
        _onTextDelta?.call(text);
      case 'input_json_delta':
        final partial = delta['partial_json'] as String? ?? '';
        _toolCalls[index]?.inputJsonBuffer.write(partial);
    }
  }

  void _updateUsage(Map<dynamic, dynamic>? usage) {
    if (usage == null) return;
    _outputTokens = usage['output_tokens'] as int? ?? _outputTokens;
    _cacheHitTokens =
        usage['cache_read_input_tokens'] as int? ?? _cacheHitTokens;
    _cacheMissTokens =
        usage['cache_creation_input_tokens'] as int? ?? _cacheMissTokens;
  }

  LlmProviderResult result() => LlmProviderResult(
    text: _chunks.join(),
    toolCalls: [
      for (final call in _toolCalls.values)
        LlmProviderToolCall(
          id: call.id,
          name: call.name,
          argumentsJson: call.inputJsonBuffer.toString(),
        ),
    ],
    usage: LlmTokenUsage(
      promptTokens: _inputTokens,
      completionTokens: _outputTokens,
      totalTokens: _inputTokens + _outputTokens,
      promptCacheHitTokens: _cacheHitTokens,
      promptCacheMissTokens: _cacheMissTokens,
      reasoningTokens: null,
    ),
  );
}
