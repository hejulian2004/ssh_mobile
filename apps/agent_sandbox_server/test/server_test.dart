import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:test/test.dart';

void main() {
  test('server replays a pending run and cancels it on a new socket', () async {
    final dir = await Directory.systemTemp.createTemp('cloud-run-');
    addTearDown(() => dir.delete(recursive: true));
    final env = {
      'SANDBOX_PORT': '0',
      'SANDBOX_WORKSPACE': dir.path,
      'SANDBOX_PROVIDER_BASE_URL': 'https://model.example/v1',
    };
    final server = await Process.start(Platform.resolvedExecutable, [
      'bin/server.dart',
    ], environment: env);
    addTearDown(() async {
      server.kill();
      await server.exitCode;
    });
    final first = await server.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 10));
    final port = RegExp(r'port (\d+)').firstMatch(first)![1];
    final url = 'ws://127.0.0.1:$port/ws';
    Future<WebSocket> connect() => WebSocket.connect(url);
    Future<CloudAgentServerFrame> next(StreamIterator<dynamic> events) async {
      expect(
        await events.moveNext().timeout(const Duration(seconds: 3)),
        isTrue,
      );
      return CloudAgentServerFrame.fromJson(
        CloudAgentFrameCodec.decode(
          Uint8List.fromList(events.current as List<int>),
          server: true,
        ),
      );
    }

    void send(WebSocket s, String kind, Map<String, dynamic> payload) {
      s.add(
        CloudAgentFrameCodec.encode(
          CloudAgentClientFrame(
            runId: 'r',
            kind: kind,
            payload: payload,
          ).toJson(),
        ),
      );
    }

    final a = await connect();
    final stream = StreamIterator(a);
    expect((await next(stream)).kind, 'ready');
    send(a, 'run_start', {
      'providerBaseUrl': env['SANDBOX_PROVIDER_BASE_URL'],
      'apiFormat': 'openai_chat_completions',
      'model': 'test',
      'userRequest': 'hello',
      'messagesJson': '[]',
    });
    expect((await next(stream)).payload['state'], 'awaiting_key');
    final probe = HttpClient();
    final status = await (await probe.getUrl(
      Uri.parse('http://127.0.0.1:$port/activity'),
    )).close();
    expect(await utf8.decoder.bind(status).join(), '1');
    probe.close();
    await stream.cancel();
    await a.close();
    final b = await connect();
    final events = StreamIterator(b);
    expect((await next(events)).kind, 'ready');
    send(b, 'resume_run', {'lastSeq': 0});
    expect((await next(events)).seq, 1);
    send(b, 'cancel_run', {});
    expect((await next(events)).payload['state'], 'cancelled');
    expect((await next(events)).payload['finalOutcome'], 'cancelled');
    await events.cancel();
    await b.close();
  });
}
