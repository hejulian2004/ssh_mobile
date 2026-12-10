import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';

Future<void> main(List<String> args) async {
  final port = int.tryParse(Platform.environment['SANDBOX_PORT'] ?? '') ?? 8081;
  final workspace = Platform.environment['SANDBOX_WORKSPACE'] ?? '/workspace';
  final accountId = Platform.environment['SANDBOX_ACCOUNT_ID'] ?? 'local-dev';
  final sandboxId = Platform.environment['SANDBOX_ID'] ?? 'sb-local-dev';

  final host = SandboxRunHost(
    workspaceRoot: workspace,
    turnRunner:
        ({
          required runId,
          required model,
          required apiKey,
          required userRequest,
          required sandboxTools,
          required clientToolProxy,
          required cancellationToken,
          required emitText,
          required emitTrace,
        }) async {
          emitTrace('status', 'Sandbox Ready', 'Model=$model');
          final response = 'Sandbox acknowledged request for $model.';
          emitText(response);
          return response;
        },
  );

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln(
    'agent_sandbox_server listening on 127.0.0.1:$port workspace=$workspace',
  );

  await for (final request in server) {
    if (request.uri.path == '/healthz') {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('ok');
      await request.response.close();
      continue;
    }
    if (request.uri.path == '/ws' &&
        WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      _handleSocket(socket, host, accountId: accountId, sandboxId: sandboxId);
      continue;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }
}

void _handleSocket(
  WebSocket socket,
  SandboxRunHost host, {
  required String accountId,
  required String sandboxId,
}) {
  var connected = true;
  void sendFrame(CloudAgentServerFrame frame) {
    if (!connected) return;
    socket.add(CloudAgentFrameCodec.encode(frame.toJson()));
  }

  sendFrame(
    CloudAgentServerFrame(
      seq: 0,
      runId: '',
      timestampMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      kind: 'ready',
      payload: {
        'accountId': accountId,
        'sandboxId': sandboxId,
        'heartbeatIntervalS': 20,
        'awaitingClientTimeoutS': 1800,
      },
    ),
  );

  socket.listen(
    (dynamic raw) async {
      if (raw is! List<int>) return;
      try {
        final decoded = CloudAgentFrameCodec.decode(Uint8List.fromList(raw));
        final frame = CloudAgentClientFrame.fromJson(decoded);
        switch (frame.kind) {
          case 'run_start':
            unawaited(
              host.startRun(
                runId: frame.runId,
                chatId: frame.payload['chatId'] as String? ?? '',
                model: frame.payload['model'] as String? ?? '',
                apiKey: frame.payload['apiKey'] as String? ?? '',
                userRequest: frame.payload['userRequest'] as String? ?? '',
                isClientConnected: () => connected,
                onFrame: sendFrame,
              ),
            );
          case 'resume_run':
            await host.resumeRun(
              frame.runId,
              lastSeq: frame.payload['lastSeq'] as int? ?? 0,
              onFrame: sendFrame,
            );
          case 'provide_key':
            await host.provideKey(
              frame.runId,
              frame.payload['apiKey'] as String? ?? '',
            );
          case 'client_tool_result':
            host.deliverClientToolResult(
              frame.runId,
              ClientToolCallbackResult(
                callId: frame.payload['callId'] as String? ?? '',
                ok: frame.payload['ok'] as bool? ?? false,
                output: frame.payload['output'] as String? ?? '',
                errorCode: frame.payload['errorCode'] as String? ?? '',
                errorMessage: frame.payload['errorMessage'] as String? ?? '',
              ),
            );
          case 'cancel_run':
            host.cancelRun(frame.runId);
          case 'ping':
            sendFrame(
              CloudAgentServerFrame(
                seq: 0,
                runId: '',
                timestampMs: DateTime.now().toUtc().millisecondsSinceEpoch,
                kind: 'pong',
                payload: {
                  'clientTimeMs': frame.payload['clientTimeMs'] ?? 0,
                  'serverTimeMs': DateTime.now().toUtc().millisecondsSinceEpoch,
                },
              ),
            );
        }
      } on CloudAgentProtocolException catch (e) {
        sendFrame(
          CloudAgentServerFrame(
            seq: 0,
            runId: '',
            timestampMs: DateTime.now().toUtc().millisecondsSinceEpoch,
            kind: 'protocol_error',
            payload: {'code': e.code, 'message': e.message, 'fatal': e.fatal},
          ),
        );
        if (e.fatal) {
          connected = false;
          await socket.close(WebSocketStatus.protocolError, e.code);
        }
      }
    },
    onDone: () => connected = false,
    onError: (_) => connected = false,
  );
}
