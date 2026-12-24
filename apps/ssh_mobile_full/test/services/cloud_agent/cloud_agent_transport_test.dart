import 'dart:convert';
import 'dart:io';

import 'package:ai_agent_core/ai_agent_core.dart' show CloudAgentFrameCodec;
import 'package:feature_ai/feature_ai.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/services/cloud_agent/cloud_agent_service.dart';
import 'package:ssh_mobile/services/network/network_identity_service.dart';

class _LocalTrust extends HttpOverrides {
  _LocalTrust(this.cert, this.port);
  final String cert;
  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => "DIRECT")
        ..badCertificateCallback = (peer, host, remotePort) =>
            host == '127.0.0.1' &&
            remotePort == port &&
            peer.pem.trim() == cert.trim();
}

Future<HttpServer> _gateway(Directory dir) async {
  final config = File('${dir.path}/openssl.cnf');
  await config.writeAsString('''
[req]
distinguished_name=dn
prompt=no
x509_extensions=ext
[dn]
CN=localhost
[ext]
subjectAltName=IP:127.0.0.1,DNS:127.0.0.1,DNS:localhost
basicConstraints=critical,CA:TRUE
''');
  final key = '${dir.path}/key.pem';
  final cert = '${dir.path}/cert.pem';
  final result = await Process.run('openssl', [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-days',
    '1',
    '-config',
    config.path,
    '-keyout',
    key,
    '-out',
    cert,
  ]);
  expect(result.exitCode, 0, reason: result.stderr.toString());
  return HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key),
  );
}

void _emit(
  WebSocket socket,
  int seq,
  String kind,
  Map<String, dynamic> payload,
) {
  socket.add(
    CloudAgentFrameCodec.encode({
      'version': 1,
      'runId': 'run',
      'seq': seq,
      'timestampMs': 1000,
      'kind': kind,
      'payload': payload,
    }),
  );
}

Future<void> _handle(HttpRequest req) async {
  if (!WebSocketTransformer.isUpgradeRequest(req)) {
    final data = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
    switch (req.uri.path) {
      case '/v3/agent/auth/register':
        expect(data['email'], 'user@example.test');
        req.response.statusCode = 201;
        req.response.write(jsonEncode({'access_token': 'a.b.4102444800.c'}));
      case '/v3/agent/devices/bind':
        expect(req.headers.value('Authorization'), 'Bearer a.b.4102444800.c');
        expect(data['device_id'], isNotEmpty);
        req.response.write('{}');
      default:
        req.response.statusCode = 403;
    }
    await req.response.close();
    return;
  }
  expect(req.uri.path, '/v3/agent/ws');
  expect(req.headers.value('X-Device-Proof'), isNotEmpty);
  final ws = await WebSocketTransformer.upgrade(req);
  _emit(ws, 0, 'ready', {'accountId': 'owner'});
  await for (final bytes in ws) {
    final frame = CloudAgentFrameCodec.decode(bytes);
    final payload = frame['payload'] as Map;
    switch (frame['kind']) {
      case 'run_start':
        expect(payload['userRequest'], 'hello');
        _emit(ws, 1, 'run_state_changed', {
          'state': 'running',
          'detail': 'working',
        });
        _emit(ws, 2, 'trace_event', {
          'eventType': 'step',
          'title': 'title',
          'content': 'body',
        });
        _emit(ws, 3, 'text_delta', {'chunk': 'hello'});
        for (final name in ['blocked', 'allowed']) {
          _emit(ws, name == 'blocked' ? 4 : 5, 'client_tool_call', {
            'callId': name,
            'toolName': name,
            'argumentsJson': '{}',
          });
        }
      case 'client_tool_result':
        if (payload['callId'] == 'blocked') {
          expect(payload['errorCode'], 'TOOL_NOT_ALLOWED');
        } else {
          expect(payload['output'], 'result');
          await ws.close();
          return;
        }
      case 'resume_run':
        if (payload['lastSeq'] == 10) {
          _emit(ws, 11, 'text_delta', {'chunk': 'partial'});
          continue;
        }
        expect(payload['lastSeq'], 5);
        expect(payload.containsKey('apiKey'), isFalse);
        _emit(ws, 5, 'text_delta', {'chunk': 'duplicate'});
        _emit(ws, 6, 'text_delta', {'chunk': ' world'});
        _emit(ws, 7, 'run_completed', {'finalOutcome': 'completed'});
      default:
        fail('Unexpected client frame');
    }
  }
}

void main() {
  test(
    'authenticated WSS filters tools and resumes without replaying text or credentials',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('agent-wss-');
      addTearDown(() => dir.delete(recursive: true));
      final server = await _gateway(dir);
      addTearDown(() => server.close(force: true));
      server.listen(_handle);
      final cert = await File('${dir.path}/cert.pem').readAsString();
      await HttpOverrides.runWithHttpOverrides(() async {
        final uri = Uri.parse('https://127.0.0.1:${server.port}');
        final service = AppCloudAgentService(
          gatewayBaseUri: uri,
          identity: NetworkIdentityService(),
          readAccessToken: () => const FlutterSecureStorage().read(
            key: 'agent.access.${base64Url.encode(utf8.encode(uri.origin))}',
          ),
        );
        addTearDown(service.dispose);
        expect(service.host, uri.authority);
        expect(await service.hasSession(), isFalse);
        await expectLater(
          service.authenticate('user@example.test', '', register: false),
          throwsStateError,
        );
        await service.authenticate(' user@example.test ', '', register: true);
        expect(await service.hasSession(), isTrue);
        final messages = <CloudAgentServerMessage>[];
        CloudAgentRunStartParams params(AgentExecutionTarget target) =>
            CloudAgentRunStartParams(
              request: AgentRunRequest(
                identity: AgentRunIdentity(
                  runId: 'run',
                  chatId: 'chat',
                  target: target,
                  model: 'model',
                ),
                prompt: AgentRunPrompt(
                  userRequest: 'hello',
                  messagesJson: const [],
                ),
                scope: AgentRunScope(allowedTools: {'allowed'}),
              ),
              providerBaseUrl: 'https://example.test',
              apiFormat: LlmApiFormat.openAiChatCompletions,
              ephemeralApiKey: '',
            );
        await expectLater(
          service.startRun(params(AgentExecutionTarget.local)),
          emitsError(isA<StateError>()),
        );
        final cloud = params(AgentExecutionTarget.cloud);
        await for (final msg in service.startRun(cloud)) {
          messages.add(msg);
          if (msg is CloudAgentToolCallbackMessage) {
            await expectLater(
              service.startRun(cloud),
              emitsError(isA<StateError>()),
            );
            expect(msg.request.toolName, 'allowed');
            await service.submitToolCallbackResult(
              CloudAgentToolCallbackResponse(
                runId: 'run',
                callId: msg.request.callId,
                ok: true,
                redactedOutput: 'result',
              ),
            );
          }
        }
        expect(messages.map((m) => m.seq), [1, 2, 3, 5, 6, 7]);
        expect(
          (messages.last as CloudAgentCompletedMessage).answer,
          'hello world',
        );
        final stream = service.resumeRun(
          runId: 'run',
          chatId: 'chat',
          lastSeq: 10,
        );
        await expectLater(
          stream.map((message) {
            service.detach('run');
            return message.seq;
          }),
          emitsInOrder([11, emitsError(isA<SocketException>()), emitsDone]),
        );
      }, _LocalTrust(cert, server.port));
    },
  );
}
