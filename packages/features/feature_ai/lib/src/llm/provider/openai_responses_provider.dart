import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/llm/runtime/llm_runtime_types.dart';
import 'llm_provider_adapter.dart';
import 'llm_provider_types.dart';
import 'llm_request_size_guard.dart';
import 'llm_url_utils.dart';

class OpenAiResponsesProvider implements LlmProviderAdapter {
  const OpenAiResponsesProvider();

  @override
  Future<List<String>> fetchModels({
    required String baseUrl,
    String? apiKey,
  }) async {
    if (apiKey == null || apiKey.isEmpty) {
      throw StateError('API key is not configured.');
    }
    _assertValidHeaderApiKey(apiKey);

    final endpoint = Uri.parse(
      LlmUrlUtils.resolveOpenAiCompatibleUrl(baseUrl, '/models'),
    );
    final client = http.Client();
    final startedAt = DateTime.now();

    AppLogService.instance.info(
      'LLM Models request sent (Responses API)',
      details: 'endpoint=$endpoint',
    );

    try {
      final response = await client
          .get(endpoint, headers: {'Authorization': 'Bearer $apiKey'})
          .timeout(const Duration(seconds: 30));

      final body = response.body;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogService.instance.warning(
          'LLM Models request failed (Responses API)',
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
          'LLM Models request completed (Responses API)',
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
      LlmUrlUtils.resolveOpenAiCompatibleUrl(request.baseUrl, '/responses'),
    );

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();
      request.cancellationToken?.onCancel(() => client.close());
      final startedAt = DateTime.now();

      AppLogService.instance.info(
        'LLM responses completion request sent',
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
          AppLogService.instance.warning(
            'LLM responses completion failed',
            details: 'status=${response.statusCode} bodyChars=${body.length}',
          );
          throw StateError(
            'LLM responses completion failed (${response.statusCode}): $body',
          );
        }

        final result = _parseCompletion(body);
        AppLogService.instance.info(
          'LLM responses completion completed',
          details:
              'elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} chars=${result.text.length} toolCalls=${result.toolCalls.length} attempt=${attempt + 1}',
        );
        return result;
      } catch (e) {
        if (request.cancellationToken?.isCancelled == true ||
            e is LlmCancelledException) {
          AppLogService.instance.info(
            'LLM responses completion cancelled',
            details: 'endpoint=$endpoint model=${request.model}',
          );
          throw const LlmCancelledException();
        }

        final canRetry = _isRetryableNetworkError(e) && attempt < 3;
        if (canRetry) {
          AppLogService.instance.warning(
            'LLM responses completion retryable network error',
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
    throw StateError('LLM responses completion failed after network retries.');
  }

  @override
  Future<LlmProviderResult> streamChat(LlmProviderRequest request) async {
    _assertValidHeaderApiKey(request.apiKey);

    final endpoint = Uri.parse(
      LlmUrlUtils.resolveOpenAiCompatibleUrl(request.baseUrl, '/responses'),
    );

    for (var attempt = 0; attempt <= 3; attempt++) {
      final client = http.Client();
      request.cancellationToken?.onCancel(() => client.close());
      final startedAt = DateTime.now();

      final events = _ResponsesStreamEvents(request.onTextDelta);

      AppLogService.instance.info(
        'LLM responses stream request sent',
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
          AppLogService.instance.warning(
            'LLM responses stream failed',
            details: 'status=${response.statusCode} bodyChars=${body.length}',
          );
          throw StateError(
            'LLM responses stream failed (${response.statusCode}): $body',
          );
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
          'LLM responses stream response completed',
          details:
              'elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds} chunks=${events.chunkCount} toolCalls=${result.toolCalls.length} attempt=${attempt + 1}',
        );
        return result;
      } catch (e) {
        if (request.cancellationToken?.isCancelled == true ||
            e is LlmCancelledException) {
          AppLogService.instance.info(
            'LLM responses stream cancelled',
            details: 'endpoint=$endpoint model=${request.model}',
          );
          throw const LlmCancelledException();
        }

        final canRetry =
            _isRetryableNetworkError(e) && !events.hasOutput && attempt < 3;

        if (canRetry) {
          AppLogService.instance.warning(
            'LLM responses stream retryable network error',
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
    throw StateError('LLM responses stream failed after network retries.');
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

  Map<String, dynamic> _buildRequestBody(
    LlmProviderRequest request, {
    required bool stream,
  }) {
    final input = <Map<String, dynamic>>[];
    final instructions = StringBuffer();
    for (final message in request.messages) {
      final role = message['role'];
      final content = message['content'];
      if (role == 'system' || role == 'developer') {
        if (content is String) {
          if (instructions.isNotEmpty) instructions.write('\n\n');
          instructions.write(content);
        }
        continue;
      }
      input.add({
        'role': role,
        'content': ?content,
        'tool_calls': ?message['tool_calls'],
        'tool_call_id': ?message['tool_call_id'],
      });
    }
    return {
      'model': request.model,
      if (instructions.isNotEmpty) 'instructions': instructions.toString(),
      'input': input,
      if (stream) 'stream': true,
      if (request.includeTools && request.tools.isNotEmpty)
        'tools': request.tools,
      if (request.includeReasoningParams)
        ..._providerReasoningParams(
          request.model,
          request.openAiReasoningEffort,
        ),
      if (stream && request.includeUsage)
        'stream_options': {'include_usage': true},
    };
  }

  LlmProviderResult _parseCompletion(String body) {
    final data = jsonDecode(body);
    if (data is! Map) {
      throw StateError('Unexpected completion response body shape.');
    }
    final output = data['output'] as List?;
    if (output == null || output.isEmpty) {
      throw StateError('No output in response.');
    }

    final text = StringBuffer();
    final toolCalls = <LlmProviderToolCall>[];
    for (final item in output) {
      if (item is! Map) continue;
      switch (item['type']) {
        case 'message':
          _appendMessageText(text, item['content'] as List?);
        case 'function_call':
          toolCalls.add(
            LlmProviderToolCall(
              id: item['id'] as String? ?? '',
              name: item['name'] as String? ?? '',
              argumentsJson: item['arguments'] as String? ?? '',
            ),
          );
      }
    }
    final usageJson = data['usage'];
    return LlmProviderResult(
      text: text.toString(),
      toolCalls: toolCalls,
      usage: usageJson is Map
          ? LlmTokenUsage.fromJson(Map<String, dynamic>.from(usageJson))
          : null,
    );
  }

  void _appendMessageText(StringBuffer text, List<dynamic>? content) {
    if (content == null) return;
    for (final part in content) {
      if (part is Map && part['type'] == 'text') {
        text.write(part['text'] as String? ?? '');
      }
    }
  }

  Map<String, dynamic> _providerReasoningParams(
    String model,
    String openAiReasoningEffort,
  ) {
    final lower = model.toLowerCase();
    if (lower.startsWith('o1') || lower.startsWith('o3')) {
      return {
        'reasoning_effort': openAiReasoningEffort.toLowerCase() == 'medium'
            ? 'medium'
            : openAiReasoningEffort.toLowerCase() == 'high'
            ? 'high'
            : 'low',
      };
    }
    return const {};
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

/// Collects output text, function arguments and usage for one Responses attempt.
final class _ResponsesStreamEvents {
  _ResponsesStreamEvents(this._onTextDelta);

  final void Function(String)? _onTextDelta;
  final _chunks = <String>[];
  final _toolCalls = <String, _StreamingToolCall>{};
  LlmTokenUsage? _usage;

  bool get hasOutput => _chunks.isNotEmpty || _toolCalls.isNotEmpty;
  int get chunkCount => _chunks.length;

  /// Returns true on the protocol's explicit end-of-stream marker.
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

    switch (event['type']) {
      case 'response.output_text.delta':
        _appendText(event['delta']);
      case 'response.output_item.added':
        _startToolCall(event['item']);
      case 'response.function_call_arguments.delta':
        final itemId = event['item_id'] as String? ?? '';
        final delta = event['delta'] as String? ?? '';
        if (itemId.isNotEmpty) {
          final call = _toolCalls[itemId];
          if (call != null) call.arguments += delta;
        }
    }
    _updateUsage(event['response']);
    return false;
  }

  void _appendText(Object? value) {
    if (value is! String || value.isEmpty) return;
    _chunks.add(value);
    _onTextDelta?.call(value);
  }

  void _startToolCall(Object? item) {
    if (item is! Map || item['type'] != 'function_call') return;
    final id = item['id'] as String? ?? '';
    _toolCalls[id] = _StreamingToolCall(
      id: id,
      name: item['name'] as String? ?? '',
      arguments: '',
    );
  }

  void _updateUsage(Object? response) {
    if (response is! Map) return;
    final usage = response['usage'];
    if (usage is Map) {
      _usage = LlmTokenUsage.fromJson(Map<String, dynamic>.from(usage));
    }
  }

  LlmProviderResult result() => LlmProviderResult(
    text: _chunks.join(),
    toolCalls: [
      for (final call in _toolCalls.values)
        if (call.name.trim().isNotEmpty)
          LlmProviderToolCall(
            id: call.id,
            name: call.name,
            argumentsJson: call.arguments,
          ),
    ],
    usage: _usage,
  );
}
