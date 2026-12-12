import 'dart:convert';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  Future<String> run(String response, List<String> chunks, {int status = 200}) {
    final runner = SandboxChatRunner(
      baseUrl: 'https://model.example/v1',
      createClient: () => MockClient((request) async {
        expect(request.url.path, '/v1/chat/completions');
        expect(request.headers['Authorization'], 'Bearer temporary');
        expect(request.followRedirects, isFalse);
        expect(jsonDecode(request.body)['messages'], [
          {'role': 'assistant', 'content': 'prior'},
          {'role': 'user', 'content': 'hello'},
        ]);
        return http.Response(response, status);
      }),
    );
    return runner.streamAnswer(
      model: 'test',
      apiKey: 'temporary',
      userRequest: 'hello',
      history: const [
        {'role': 'assistant', 'content': 'prior'},
      ],
      cancellationToken: LlmCancellationToken(),
      emitText: chunks.add,
    );
  }

  test('streams deltas and requires a complete response', () async {
    final chunks = <String>[];
    const data =
        'data: {"choices":[{"delta":{"content":"one"}}]}\n\ndata: {"choices":[{"delta":{"content":"two"}}]}\n\n';
    expect(await run('${data}data: [DONE]\n', chunks), 'onetwo');
    expect(chunks, ['one', 'two']);
    await expectLater(run(data, []), throwsStateError);
    await expectLater(run('secret', [], status: 403), throwsStateError);
    await expectLater(run('data: {"error":{}}\n', []), throwsStateError);
  });
  test('rejects non HTTPS provider', () {
    expect(
      () => SandboxChatRunner(baseUrl: 'http://model.example'),
      throwsArgumentError,
    );
  });
}
