import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';

Future<void> main(List<String> args) async {
  final port = int.tryParse(Platform.environment['SANDBOX_PORT'] ?? '') ?? 8081;
  final workspace = Platform.environment['SANDBOX_WORKSPACE'] ?? '/workspace';
  final accountId = Platform.environment['SANDBOX_ACCOUNT_ID'] ?? 'local-dev';
  final sandboxId = Platform.environment['SANDBOX_ID'] ?? 'sb-local-dev';

  final provider = Platform.environment['SANDBOX_PROVIDER_BASE_URL'];
  if (provider == null) throw StateError('SANDBOX_PROVIDER_BASE_URL required');
  final runner = SandboxChatRunner(baseUrl: provider);
  final host = SandboxRunHost(
    workspaceRoot: workspace,
    turnRunner:
        ({
          required runId,
          required model,
          required apiKey,
          required userRequest,
          required history,
          required allowedTools,
          required sandboxTools,
          required clientToolProxy,
          required cancellationToken,
          required emitText,
          required emitTrace,
        }) async {
          return runner.streamAnswer(
            model: model,
            apiKey: apiKey,
            userRequest: userRequest,
            history: history,
            tools: {
              for (final tool in allowedTools)
                if (tool == 'sftp_read_text')
                  tool: ['path']
                else if (tool == 'sftp_write_text')
                  tool: ['path', 'content']
                else if (tool == 'run_command')
                  tool: ['command']
                else if (tool == 'sandbox_list')
                  tool: ['path'],
            },
            invoke: (name, args) async {
              emitTrace('tool', name, '');
              if (name == 'sandbox_list') {
                final result = await sandboxTools.listDirectory(
                  args['path'] as String,
                );
                return jsonEncode(result.toJson());
              }
              final response = await clientToolProxy.invoke(
                toolName: name,
                argumentsJson: jsonEncode(args),
                cancellationToken: cancellationToken,
              );
              return response.ok
                  ? response.output
                  : jsonEncode({'error': response.errorCode});
            },
            cancellationToken: cancellationToken,
            emitText: emitText,
          );
        },
  );

  final internalToken = Platform.environment['SANDBOX_INTERNAL_TOKEN'];
  if (internalToken != null && internalToken.length != 64) {
    throw StateError('Invalid internal token');
  }
  final server = await HttpServer.bind(
    internalToken == null
        ? InternetAddress.loopbackIPv4
        : InternetAddress.anyIPv4,
    port,
  );
  stdout.writeln('agent_sandbox_server listening on port ${server.port}');

  await for (final request in server) {
    if (request.uri.path == '/healthz') {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('ok');
      await request.response.close();
      continue;
    }
    if (internalToken != null &&
        request.headers.value(HttpHeaders.authorizationHeader) !=
            'Bearer $internalToken') {
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      continue;
    }
    if (request.uri.path == '/activity') {
      request.response.write(host.activeCount);
      await request.response.close();
      continue;
    }
    if (request.uri.path == '/ws' &&
        WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      _handleSocket(
        socket,
        host,
        maxRuns:
            int.tryParse(request.headers.value('X-Agent-Max-Runs') ?? '') ?? 2,
        provider: provider,
        accountId: accountId,
        sandboxId: sandboxId,
      );
      continue;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }
}

void _handleSocket(
  WebSocket socket,
  SandboxRunHost host, {
  required int maxRuns,
  required String provider,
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
            if (host.activeCount >= maxRuns) {
              throw const CloudAgentProtocolException(
                code: 'QUOTA_EXCEEDED',
                message: 'Run quota exceeded',
              );
            }
            if (frame.payload['providerBaseUrl'] != provider ||
                frame.payload['apiFormat'] != 'openai_chat_completions') {
              throw const CloudAgentProtocolException(
                code: 'MALFORMED_FRAME',
                message: 'Unsupported provider configuration',
              );
            }
            if ((frame.payload['apiKey'] as String? ?? '').length > 512) {
              throw const FormatException();
            }
            final previous =
                jsonDecode(frame.payload['messagesJson'] as String? ?? '[]')
                    as List;
            final history = <Map<String, String>>[];
            for (final item in previous) {
              final role = item['role'];
              if (role != 'user' && role != 'assistant') {
                throw const FormatException();
              }
              history.add({
                'role': role as String,
                'content': item['content'] as String,
              });
            }
            unawaited(
              host
                  .startRun(
                    runId: frame.runId,
                    history: history,
                    allowedTools: Set<String>.from(
                      frame.payload['allowedTools'] as List? ?? [],
                    ),
                    chatId: frame.payload['chatId'] as String? ?? '',
                    model: frame.payload['model'] as String? ?? '',
                    apiKey: frame.payload['apiKey'] as String? ?? '',
                    userRequest: frame.payload['userRequest'] as String? ?? '',
                    isClientConnected: () => connected,
                    onFrame: sendFrame,
                  )
                  .catchError((Object _) async {
                    connected = false;
                    await socket.close(
                      WebSocketStatus.policyViolation,
                      'Run rejected',
                    );
                  }),
            );
          case 'resume_run':
            if (!host.hasRun(frame.runId)) {
              throw const CloudAgentProtocolException(
                code: 'RUN_NOT_FOUND',
                message: 'Run not found',
              );
            }
            await host.resumeRun(
              frame.runId,
              lastSeq: frame.payload['lastSeq'] as int? ?? 0,
              isClientConnected: () => connected,
              onFrame: sendFrame,
            );
          case 'provide_key':
            if ((frame.payload['apiKey'] as String? ?? '').length > 512) {
              throw const FormatException();
            }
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
      } catch (_) {
        connected = false;
        await socket.close(WebSocketStatus.policyViolation, 'Frame rejected');
      }
    },
    onDone: () => connected = false,
    onError: (_) => connected = false,
  );
}
