import 'dart:async';

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:feature_ai/src/domain/ai_compat.dart';

import 'package:feature_ai/src/llm/runtime/llm_runtime_types.dart';

import 'llm_provider_adapter.dart';

import 'llm_provider_types.dart';

import 'llm_request_size_guard.dart';

import 'llm_url_utils.dart';

class OpenAiChatProvider implements LlmProviderAdapter {
  const OpenAiChatProvider();

  @override
  Future<List<String>> fetchModels({
    required String baseUrl,
    String? apiKey,
  }) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw StateError('API key is not configured.');
    }

    _assertValidHeaderApiKey(apiKey);

    final endpoint = Uri.parse(resolveOpenAiCompatibleUrl(baseUrl, '/models'));

    final client = http.Client();

    final startedAt = DateTime.now();

    AppLogService.instance.info(
      'LLM models request sent',
      details: 'endpoint=$endpoint',
    );

    try {
      final response = await client
          .get(endpoint, headers: {'Authorization': 'Bearer $apiKey'})
          .timeout(const Duration(seconds: 30));

      final body = response.body;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogService.instance.warning(
          'LLM models request failed',
          details:
              'status=${response.statusCode} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} bodyChars=${body.length}',
        );

        throw StateError('Fetch models failed (${response.statusCode}): $body');
      }

      final data = jsonDecode(body);

      if (data is Map && data['data'] is List) {
        final list = data['data'] as List;

        final ids = list
            .map((item) {
              if (item is Map) {
                final id = item['id'];

                return id is String ? id.trim() : null;
              } else if (item is String) {
                return item.trim();
              }

              return null;
            })
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toList();

        ids.sort();

        AppLogService.instance.info(
          'LLM models request completed',
          details:
              'count=${ids.length} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds}',
        );

        return ids;
      }

      throw StateError('Unexpected models response format.');
    } finally {
      client.close();
    }
  }

  @override
  Future<LlmProviderResult> complete(LlmProviderRequest request) async {
    _assertValidHeaderApiKey(request.apiKey);

    final endpoint = Uri.parse(
      resolveOpenAiCompatibleUrl(request.baseUrl, '/chat/completions'),
    );

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();

      request.cancellationToken?.onCancel(() => client.close());

      final startedAt = DateTime.now();

      AppLogService.instance.info(
        'LLM completion request sent',
        details:
            'endpoint=$endpoint model=${request.model} messages=${request.messages.length} attempt=${attempt + 1}',
      );

      try {
        request.cancellationToken?.throwIfCancelled();

        final requestBody = _buildRequestBody(request, stream: false);

        request.cancellationToken?.throwIfCancelled();

        final encodedBody = encodeBoundedJsonRequest(requestBody);

        final response = await client
            .post(
              endpoint,
              headers: {
                'Authorization': 'Bearer ${request.apiKey}',
                'Content-Type': 'application/json',
              },
              body: encodedBody,
            )
            .timeout(Duration(seconds: request.timeoutSeconds));

        final body = response.body;

        if (response.statusCode < 200 || response.statusCode >= 300) {
          final fallback = _compatibilityFallback(
            request,
            response.statusCode,
            body,
            stream: false,
          );
          if (fallback != null) {
            _logCompatibilityFallback(
              fallback,
              stream: false,
              details:
                  'endpoint=$endpoint model=${request.model} bodyChars=${body.length}',
            );
            return await complete(_withoutOption(request, fallback));
          }

          AppLogService.instance.warning(
            'LLM completion failed',
            details: 'status=${response.statusCode} bodyChars=${body.length}',
          );

          throw StateError(
            'LLM completion failed (${response.statusCode}): $body',
          );
        }

        final result = _parseCompletion(body);
        AppLogService.instance.info(
          'LLM completion completed',
          details:
              'elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} chars=${result.text.length} toolCalls=${result.toolCalls.length} attempt=${attempt + 1}',
        );
        return result;
      } catch (e) {
        if (request.cancellationToken?.isCancelled == true ||
            e is LlmCancelledException) {
          AppLogService.instance.info(
            'LLM completion cancelled',
            details: 'endpoint=$endpoint model=${request.model}',
          );

          throw const LlmCancelledException();
        }

        final canRetry = _isRetryableNetworkError(e) && attempt < 3;

        if (canRetry) {
          AppLogService.instance.warning(
            'LLM completion retryable network error',
            details: 'error=$e attempt=${attempt + 1}',
          );

          await _delayBeforeNetworkRetry(attempt, request.cancellationToken);

          continue;
        }

        rethrow;
      } finally {
        client.close();
      }
    }

    throw StateError('LLM completion failed after network retries.');
  }

  @override
  Future<LlmProviderResult> streamChat(LlmProviderRequest request) async {
    _assertValidHeaderApiKey(request.apiKey);

    final endpoint = Uri.parse(
      resolveOpenAiCompatibleUrl(request.baseUrl, '/chat/completions'),
    );

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();

      request.cancellationToken?.onCancel(() => client.close());

      final startedAt = DateTime.now();

      final events = _ChatStreamEvents(request.onTextDelta);

      AppLogService.instance.info(
        'LLM stream request sent',
        details:
            'endpoint=$endpoint model=${request.model} messages=${request.messages.length} attempt=${attempt + 1}',
      );

      try {
        request.cancellationToken?.throwIfCancelled();

        final requestBody = _buildRequestBody(request, stream: true);

        final encodedBody = encodeBoundedJsonRequest(requestBody);

        request.cancellationToken?.throwIfCancelled();

        final httpRequest = http.Request('POST', endpoint);
        httpRequest.headers.addAll({
          'Authorization': 'Bearer ${request.apiKey}',
          'Content-Type': 'application/json',
        });
        httpRequest.body = encodedBody;

        final response = await client
            .send(httpRequest)
            .timeout(Duration(seconds: request.timeoutSeconds));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          final body = await response.stream.bytesToString();

          final fallback = _compatibilityFallback(
            request,
            response.statusCode,
            body,
            stream: true,
          );
          if (fallback != null) {
            _logCompatibilityFallback(
              fallback,
              stream: true,
              details:
                  'endpoint=$endpoint model=${request.model} bodyChars=${body.length}',
            );
            return await streamChat(_withoutOption(request, fallback));
          }

          AppLogService.instance.warning(
            'LLM stream failed',
            details: 'status=${response.statusCode} bodyChars=${body.length}',
          );

          throw StateError('LLM stream failed (${response.statusCode}): $body');
        }

        final lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter());

        await for (final line in lines) {
          request.cancellationToken?.throwIfCancelled();
          if (events.acceptLine(line)) break;
        }

        final result = events.result();
        AppLogService.instance.info(
          'LLM stream response completed',
          details:
              'elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} chunks=${events.chunkCount} toolCalls=${result.toolCalls.length} attempt=${attempt + 1}',
        );
        return result;
      } catch (e) {
        if (request.cancellationToken?.isCancelled == true ||
            e is LlmCancelledException) {
          AppLogService.instance.info(
            'LLM stream cancelled',
            details: 'endpoint=$endpoint model=${request.model}',
          );

          throw const LlmCancelledException();
        }

        final canRetry =
            _isRetryableNetworkError(e) && !events.hasOutput && attempt < 3;

        if (canRetry) {
          AppLogService.instance.warning(
            'LLM stream retryable network error',
            details: 'error=$e attempt=${attempt + 1}',
          );

          await _delayBeforeNetworkRetry(attempt, request.cancellationToken);

          continue;
        }

        rethrow;
      } finally {
        client.close();
      }
    }

    throw StateError('LLM stream failed after network retries.');
  }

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

  @override
  Map<String, dynamic> buildToolResultMessage({
    required LlmProviderToolCall call,
    required String result,
  }) {
    return {'role': 'tool', 'tool_call_id': call.id, 'content': result};
  }

  static String resolveOpenAiCompatibleUrl(String baseUrl, String path) {
    return LlmUrlUtils.resolveOpenAiCompatibleUrl(baseUrl, path);
  }

  static bool looksLikeToolUnsupportedError(String body) {
    return LlmUrlUtils.looksLikeToolUnsupportedError(body);
  }

  Map<String, dynamic> _buildRequestBody(
    LlmProviderRequest request, {
    required bool stream,
  }) {
    return {
      'model': request.model,
      'messages': request.messages,
      if (stream) 'stream': true,
      if (_usesTools(request)) ...{
        'tools': request.tools,
        'tool_choice': 'auto',
        if (_hasStrictTools(request.tools)) 'parallel_tool_calls': false,
      },
      if (request.includeReasoningParams) ..._providerReasoningParams(request),
      if (stream && request.includeUsage)
        'stream_options': {'include_usage': true},
    };
  }

  bool _usesTools(LlmProviderRequest request) =>
      request.includeTools && request.tools.isNotEmpty;

  _ChatCompatibilityOption? _compatibilityFallback(
    LlmProviderRequest request,
    int statusCode,
    String body, {
    required bool stream,
  }) {
    if (stream && statusCode != 400) return null;
    final rejectedReasoning =
        request.includeReasoningParams &&
        statusCode == 400 &&
        _looksLikeReasoningParamUnsupportedError(body);
    if (!stream && rejectedReasoning) return _ChatCompatibilityOption.reasoning;
    if (stream && request.includeUsage && _rejectsStreamUsage(body)) {
      return _ChatCompatibilityOption.usage;
    }
    if (_usesTools(request) && looksLikeToolUnsupportedError(body)) {
      return _ChatCompatibilityOption.tools;
    }
    return rejectedReasoning ? _ChatCompatibilityOption.reasoning : null;
  }

  bool _rejectsStreamUsage(String body) {
    final lower = body.toLowerCase();
    return lower.contains('stream_options') || lower.contains('streamoptions');
  }

  LlmProviderRequest _withoutOption(
    LlmProviderRequest request,
    _ChatCompatibilityOption option,
  ) {
    final keepsTools = option != _ChatCompatibilityOption.tools;
    return LlmProviderRequest(
      baseUrl: request.baseUrl,
      apiKey: request.apiKey,
      model: request.model,
      messages: request.messages,
      tools: keepsTools ? request.tools : const [],
      openAiReasoningEffort: request.openAiReasoningEffort,
      deepSeekThinkingEnabled: request.deepSeekThinkingEnabled,
      deepSeekReasoningEffort: request.deepSeekReasoningEffort,
      includeTools: keepsTools && request.includeTools,
      includeUsage:
          option != _ChatCompatibilityOption.usage && request.includeUsage,
      includeReasoningParams:
          option != _ChatCompatibilityOption.reasoning &&
          request.includeReasoningParams,
      cancellationToken: request.cancellationToken,
      onTextDelta: request.onTextDelta,
      timeoutSeconds: request.timeoutSeconds,
    );
  }

  void _logCompatibilityFallback(
    _ChatCompatibilityOption option, {
    required bool stream,
    required String details,
  }) {
    final message = switch ((stream, option)) {
      (_, _ChatCompatibilityOption.usage) =>
        'LLM stream options usage unsupported, retrying without them',
      (true, _ChatCompatibilityOption.tools) =>
        'LLM stream tools unsupported, retrying without them',
      (false, _ChatCompatibilityOption.tools) =>
        'LLM completion tools unsupported, retrying without them',
      (true, _ChatCompatibilityOption.reasoning) =>
        'LLM reasoning params unsupported, retrying without them',
      (false, _ChatCompatibilityOption.reasoning) =>
        'LLM completion reasoning params unsupported, retrying without them',
    };
    AppLogService.instance.warning(message, details: details);
  }

  LlmProviderResult _parseCompletion(String body) {
    final data = jsonDecode(body);
    if (data is! Map) {
      throw StateError('Unexpected completion response body shape.');
    }
    final choices = data['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw StateError('No choices in completion response.');
    }
    final firstChoice = choices.first as Map;
    final message = firstChoice['message'] as Map;
    final text = message['content'] as String? ?? '';
    final reasoning = message.containsKey('reasoning_content')
        ? message['reasoning_content'] as String?
        : message['reasoning'] as String?;
    final toolCalls = _parseToolCalls(message['tool_calls'] as List?);
    final usage = data['usage'];
    return LlmProviderResult(
      text: text,
      reasoningContent: reasoning,
      toolCalls: toolCalls,
      usage: usage is Map
          ? LlmTokenUsage.fromJson(Map<String, dynamic>.from(usage))
          : null,
    );
  }

  List<LlmProviderToolCall> _parseToolCalls(List<dynamic>? rawCalls) {
    final calls = <LlmProviderToolCall>[];
    for (final raw in rawCalls ?? const []) {
      if (raw is! Map) continue;
      final id = raw['id'] as String? ?? '';
      final function = raw['function'] as Map?;
      calls.add(
        LlmProviderToolCall(
          id: id,
          name: function?['name'] as String? ?? '',
          argumentsJson: function?['arguments'] as String? ?? '',
        ),
      );
    }
    return calls;
  }

  Map<String, dynamic> _providerReasoningParams(LlmProviderRequest request) {
    if (isDeepSeekModelId(request.model) ||
        _isDeepSeekBaseUrl(request.baseUrl)) {
      final params = <String, dynamic>{
        'thinking': {
          'type': request.deepSeekThinkingEnabled ? 'enabled' : 'disabled',
        },
      };

      if (request.deepSeekThinkingEnabled) {
        params['reasoning_effort'] = DeepSeekReasoningEffort.normalize(
          request.deepSeekReasoningEffort,
        );
      }

      return params;
    }

    if (supportsOpenAiReasoningEffort(request.model)) {
      return {
        'reasoning_effort': OpenAiReasoningEffort.normalize(
          request.openAiReasoningEffort,
        ),
      };
    }

    return const {};
  }

  bool _looksLikeReasoningParamUnsupportedError(String text) {
    final lower = text.toLowerCase();

    return lower.contains('reasoning_effort') ||
        lower.contains('xhigh') ||
        lower.contains('"thinking"') ||
        lower.contains("'thinking'") ||
        lower.contains('unknown parameter') ||
        lower.contains('unsupported parameter') ||
        lower.contains('does not support reasoning');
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

  bool isDeepSeekModelId(String model) {
    final lower = model.toLowerCase();

    return lower.contains('deepseek');
  }

  bool _isDeepSeekBaseUrl(String baseUrl) {
    return baseUrl.toLowerCase().contains('deepseek');
  }

  bool supportsOpenAiReasoningEffort(String model) {
    final lower = model.toLowerCase();

    return lower.startsWith('o1') || lower.startsWith('o3');
  }

  bool _hasStrictTools(List<Map<String, dynamic>> tools) {
    return tools.any((tool) {
      final function = tool['function'];
      return function is Map && function['strict'] == true;
    });
  }

  void _assertValidHeaderApiKey(String apiKey) {
    if (apiKey.contains('\r') || apiKey.contains('\n')) {
      throw ArgumentError('API key contains invalid newline characters.');
    }
  }
}

class _StreamingToolCall {
  String id;

  String name;

  String arguments;

  _StreamingToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });
}

enum _ChatCompatibilityOption { usage, tools, reasoning }

/// Collects the decoded SSE events for one Chat Completions request attempt.
final class _ChatStreamEvents {
  _ChatStreamEvents(this._onTextDelta);

  final void Function(String)? _onTextDelta;
  final _chunks = <String>[];
  final _reasoning = StringBuffer();
  final _toolCalls = <int, _StreamingToolCall>{};
  LlmTokenUsage? _usage;

  bool get hasOutput =>
      _chunks.isNotEmpty || _reasoning.isNotEmpty || _toolCalls.isNotEmpty;
  int get chunkCount => _chunks.length;

  /// Returns true on the explicit end-of-stream marker.
  bool acceptLine(String line) {
    if (!line.startsWith('data:')) return false;
    final data = line.substring(5).trim();
    if (data == '[DONE]') return true;
    final Map<dynamic, dynamic> event;
    try {
      event = jsonDecode(data) as Map;
    } catch (_) {
      return false;
    }
    final usage = event['usage'];
    if (usage is Map) {
      _usage = LlmTokenUsage.fromJson(Map<String, dynamic>.from(usage));
    }
    final choices = event['choices'] as List?;
    if (choices == null || choices.isEmpty) return false;
    final firstChoice = choices.first as Map;
    final delta = firstChoice['delta'] as Map?;
    if (delta != null) _appendDelta(delta);
    return false;
  }

  void _appendDelta(Map<dynamic, dynamic> delta) {
    final text = delta['content'];
    if (text is String && text.isNotEmpty) {
      _chunks.add(text);
      _onTextDelta?.call(text);
    }
    final reasoning = delta['reasoning_content'];
    if (reasoning is String && reasoning.isNotEmpty)
      _reasoning.write(reasoning);
    final toolCalls = delta['tool_calls'];
    if (toolCalls is! List) return;
    for (final raw in toolCalls) {
      if (raw is Map) _appendToolCall(raw);
    }
  }

  void _appendToolCall(Map<dynamic, dynamic> raw) {
    final index = raw['index'] as int? ?? 0;
    final call = _toolCalls.putIfAbsent(
      index,
      () => _StreamingToolCall(id: '', name: '', arguments: ''),
    );
    final id = raw['id'];
    if (id is String && id.isNotEmpty) call.id = id;
    final function = raw['function'];
    if (function is! Map) return;
    final name = function['name'];
    if (name is String && name.isNotEmpty) call.name += name;
    final arguments = function['arguments'];
    if (arguments is String && arguments.isNotEmpty)
      call.arguments += arguments;
  }

  LlmProviderResult result() => LlmProviderResult(
    text: _chunks.join(),
    reasoningContent: _reasoning.toString(),
    toolCalls: [
      for (final MapEntry(key: index, value: call) in _toolCalls.entries)
        if (call.name.trim().isNotEmpty)
          LlmProviderToolCall(
            id: call.id.trim().isEmpty ? 'call_$index' : call.id,
            name: call.name,
            argumentsJson: call.arguments,
          ),
    ],
    usage: _usage,
  );
}
