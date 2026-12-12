import 'dart:async';
import 'dart:convert';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:http/http.dart' as http;

/// A deployment-pinned provider. A frame must never redirect a BYOK request.
final class SandboxChatRunner {
  final String baseUrl;
  final http.Client Function() createClient;

  SandboxChatRunner({
    required this.baseUrl,
    this.createClient = http.Client.new,
  }) {
    final uri = Uri.parse(baseUrl);
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError('Invalid Sandbox provider URL');
    }
  }

  Future<String> streamAnswer({
    required String model,
    required String apiKey,
    required String userRequest,
    List<Map<String, String>> history = const [],
    Map<String, List<String>> tools = const {},
    Future<String> Function(String, Map<String, dynamic>)? invoke,
    required LlmCancellationToken cancellationToken,
    required void Function(String) emitText,
  }) async {
    cancellationToken.throwIfCancelled();
    final client = createClient();
    cancellationToken.onCancel(client.close);
    const timeout = Duration(seconds: 90);
    try {
      final uri = Uri.parse(
        LlmUrlUtils.resolveOpenAiCompatibleUrl(baseUrl, '/chat/completions'),
      );
      final messages = <Map<String, dynamic>>[
        ...history,
        {'role': 'user', 'content': userRequest},
      ];
      final answer = StringBuffer();
      var received = 0;
      for (var round = 0; round <= 8; round++) {
        cancellationToken.throwIfCancelled();
        final calls = <int, _ToolCall>{};
        final request = http.Request('POST', uri)
          ..followRedirects = false
          ..headers.addAll({
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
          })
          ..body = jsonEncode({
            'model': model,
            'stream': true,
            'messages': messages,
            if (tools.isNotEmpty) 'parallel_tool_calls': false,
            if (tools.isNotEmpty)
              'tools': [
                for (final tool in tools.entries)
                  {
                    'type': 'function',
                    'function': {
                      'name': tool.key,
                      'description':
                          'Use ${tool.key} on the selected target. Client operations require approval.',
                      'parameters': {
                        'type': 'object',
                        'properties': {
                          for (final key in tool.value) key: {'type': 'string'},
                        },
                        'required': tool.value,
                        'additionalProperties': false,
                      },
                    },
                  },
              ],
          });
        final response = await client.send(request).timeout(timeout);
        if (response.statusCode != 200) {
          throw StateError('Model HTTP ${response.statusCode}');
        }
        var done = false;
        final bytes = response.stream.timeout(timeout).map<List<int>>((chunk) {
          received += chunk.length;
          if (received > 8 * 1024 * 1024) {
            throw StateError('Model stream too large');
          }
          return chunk;
        });
        await for (final line
            in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
          cancellationToken.throwIfCancelled();
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]') {
            done = true;
            break;
          }
          final event = jsonDecode(data) as Map;
          if (event.containsKey('error')) {
            throw StateError('Model stream failed');
          }
          final choices = event['choices'] as List;
          if (choices.isEmpty) continue;
          final choice = choices.first as Map;
          if (choice['finish_reason'] != null &&
              choice['finish_reason'] != 'stop' &&
              choice['finish_reason'] != 'tool_calls') {
            throw StateError('Incomplete model response');
          }
          final delta = choice['delta'] as Map;
          for (final part in delta['tool_calls'] as List? ?? []) {
            final index = part['index'] as int;
            if (index < 0 || index >= 8) throw StateError('Invalid tool index');
            final call = calls.putIfAbsent(index, _ToolCall.new);
            call.id += part['id'] as String? ?? '';
            call.name += part['function']?['name'] as String? ?? '';
            call.args.write(part['function']?['arguments'] as String? ?? '');
            if (call.args.length > 65536 ||
                call.name.length > 128 ||
                call.id.length > 128) {
              throw StateError('Invalid tool call');
            }
          }
          final text = delta['content'] as String?;
          if (text == null || text.isEmpty) continue;
          answer.write(text);
          if (answer.length > 120000) {
            throw StateError('Model answer too large');
          }
          emitText(text);
        }
        if (!done) throw StateError('Incomplete model stream');
        if (calls.isEmpty && answer.isNotEmpty) return answer.toString();
        if (calls.length != 1 || invoke == null || round == 8) {
          throw StateError('Tool budget or parallel call rejected');
        }
        final call = calls.values.single;
        final schema = tools[call.name];
        final args = jsonDecode(call.args.toString()) as Map<String, dynamic>;
        if (schema == null ||
            call.id.isEmpty ||
            args.length != schema.length ||
            schema.any((key) => args[key] is! String)) {
          throw StateError('Invalid tool invocation');
        }
        messages.add({
          'role': 'assistant',
          'tool_calls': [
            {
              'id': call.id,
              'type': 'function',
              'function': {
                'name': call.name,
                'arguments': call.args.toString(),
              },
            },
          ],
        });
        cancellationToken.throwIfCancelled();
        final result = await invoke(call.name, args);
        if (result.length > 131072) throw StateError('Oversize tool response');
        messages.add({
          'role': 'tool',
          'tool_call_id': call.id,
          'content': result,
        });
      }
      throw StateError('Tool budget exhausted');
    } catch (_) {
      cancellationToken.throwIfCancelled();
      // Provider errors may include request headers or untrusted response data.
      throw StateError('Sandbox model request failed');
    } finally {
      client.close();
    }
  }
}

final class _ToolCall {
  String id = '', name = '';
  final args = StringBuffer();
}
