import 'dart:convert';
import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test(
    'reassembles fragmented tool arguments and returns the approved result to the model',
    () async {
      var turns = 0;
      final runner = SandboxChatRunner(
        baseUrl: 'https://model.example/v1',
        createClient: () => MockClient((req) async {
          final body = jsonDecode(req.body);
          String frame(Map delta) =>
              'data: ${jsonEncode({
                'choices': [
                  {'delta': delta},
                ],
              })}\n\n';
          if (turns++ == 0) {
            expect(body['tools'].single['function']['name'], 'sftp_read_text');
            return http.Response(
              '${frame({
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'a',
                    'function': {'name': 'sftp_read_text', 'arguments': '{"path":'},
                  },
                ],
              })}${frame({
                'tool_calls': [
                  {
                    'index': 0,
                    'function': {'arguments': '"test"}'},
                  },
                ],
              })}data: [DONE]\n',
              200,
            );
          }
          expect(body['messages'].last['content'], 'approved');
          return http.Response(
            '${frame({'content': 'ok'})}data: [DONE]\n',
            200,
          );
        }),
      );
      final answer = await runner.streamAnswer(
        model: 'm',
        apiKey: 'temporary',
        userRequest: 'test',
        cancellationToken: LlmCancellationToken(),
        emitText: (_) {},
        tools: {
          'sftp_read_text': ['path'],
        },
        invoke: (name, args) async {
          expect(name, 'sftp_read_text');
          expect(args, {'path': 'test'});
          return 'approved';
        },
      );
      expect(answer, 'ok');
      expect(turns, 2);
    },
  );
}
