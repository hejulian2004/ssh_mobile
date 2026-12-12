import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_agent_core/ai_agent_core.dart' show CloudAgentFrameCodec;
import 'package:cryptography/cryptography.dart';
import 'package:feature_ai/feature_ai.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../network/network_identity_service.dart';

final class AppCloudAgentService implements CloudAgentSession {
  final Uri gatewayBaseUri;
  final Future<String?> Function() readAccessToken;
  final NetworkIdentityService? identity;
  final Map<String, WebSocket> _sockets = {};
  final Set<String> _detached = {};
  final Set<String> _starting = {};
  final Set<String> _cancelled = {};
  bool _disposed = false;
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  static String _key(Uri uri) =>
      'agent.access.${base64Url.encode(utf8.encode(uri.origin))}';

  static AppCloudAgentService? configured(NetworkIdentityService identity) {
    const url = String.fromEnvironment('AGENT_GATEWAY_URL');
    if (url.isEmpty) return null;
    final uri = Uri.parse(url);
    return AppCloudAgentService(
      gatewayBaseUri: uri,
      identity: identity,
      readAccessToken: () => _storage.read(key: _key(uri)),
    );
  }

  AppCloudAgentService({
    required this.gatewayBaseUri,
    required this.readAccessToken,
    this.identity,
  }) {
    if (gatewayBaseUri.scheme != 'https' ||
        gatewayBaseUri.host.isEmpty ||
        gatewayBaseUri.userInfo.isNotEmpty) {
      throw ArgumentError('HTTPS gateway required');
    }
  }

  @override
  String get host => gatewayBaseUri.authority;
  @override
  Future<bool> hasSession() async {
    String? value;
    try {
      value = await readAccessToken();
    } catch (_) {
      return false;
    }
    final parts = value?.split('.');
    if (parts == null || parts.length != 4) return false;
    return (int.tryParse(parts[2]) ?? 0) >
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30;
  }

  Future<Map> _post(String path, Map data, [String? token]) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(
        gatewayBaseUri.resolve('/v3/agent/$path'),
      );
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      if (token != null) req.headers.set('Authorization', 'Bearer $token');
      req.add(utf8.encode(jsonEncode(data)));
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200 && res.statusCode != 201) {
        throw StateError('Account request failed');
      }
      final bytes = BytesBuilder();
      await for (final b in res.timeout(const Duration(seconds: 15))) {
        if (bytes.length + b.length > 65536) {
          throw StateError('Invalid account response');
        }
        bytes.add(b);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes())) as Map;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  }) async {
    final bundle = await identity!.loadOrCreate();
    final result = await _post(register ? 'auth/register' : 'auth/login', {
      'email': email.trim(),
      'password': password,
    });
    final token = result['access_token'] as String;
    await _post('devices/bind', {
      'device_id': base64Url.encode(bundle.ed25519PublicKey),
      'public_key_b64': base64.encode(bundle.ed25519PublicKey),
    }, token);
    await _storage.write(key: _key(gatewayBaseUri), value: token);
  }

  Future<WebSocket> _open() async {
    final token = await readAccessToken();
    if (identity == null || token == null || token.isEmpty || _disposed) {
      throw StateError('Cloud login required');
    }
    final bundle = await identity!.loadOrCreate();
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final nonce = const Uuid().v4();
    final ed = Ed25519();
    final key = await ed.newKeyPairFromSeed(bundle.ed25519PrivateSeed);
    final signature = await ed.sign(
      utf8.encode('GET\n/v3/agent/ws\n$ts\n$nonce'),
      keyPair: key,
    );
    final url = gatewayBaseUri.resolve('/v3/agent/ws').replace(scheme: 'wss');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      return await WebSocket.connect(
        url.toString(),
        customClient: client,
        headers: {
          'Authorization': 'Bearer $token',
          'X-Device-Id': base64Url.encode(bundle.ed25519PublicKey),
          'X-Device-Timestamp': '$ts',
          'X-Device-Nonce': nonce,
          'X-Device-Proof': base64Url
              .encode(signature.bytes)
              .replaceAll('=', ''),
        },
      );
    } on WebSocketException {
      throw StateError('Cloud connection failed');
    } finally {
      client.close();
    }
  }

  @override
  Stream<CloudAgentServerMessage> startRun(CloudAgentRunStartParams params) {
    final r = params.request;
    if (r.target != AgentExecutionTarget.cloud) {
      return Stream.error(StateError('Cloud target required'));
    }
    return _stream(r.runId, 'run_start', {
      'chatId': r.chatId,
      'model': r.model,
      'providerBaseUrl': params.providerBaseUrl,
      'apiFormat': params.apiFormat.value,
      'apiKey': params.ephemeralApiKey,
      'userRequest': r.userRequest,
      'messagesJson': jsonEncode(r.messagesJson),
      'allowedTools': r.allowedTools?.toList() ?? <String>[],
    }, 0);
  }

  @override
  Stream<CloudAgentServerMessage> resumeRun({
    required String runId,
    required String chatId,
    required int lastSeq,
  }) => _stream(runId, 'resume_run', {
    'chatId': chatId,
    'lastSeq': lastSeq,
  }, lastSeq);

  void _send(String id, String kind, Map<String, dynamic> payload) {
    _sockets[id]?.add(
      CloudAgentFrameCodec.encode({
        'version': 1,
        'runId': id,
        'kind': kind,
        'payload': payload,
      }),
    );
  }

  Stream<CloudAgentServerMessage> _stream(
    String id,
    String kind,
    Map<String, dynamic> payload,
    int cursor,
  ) async* {
    if (_disposed || !_starting.add(id)) {
      throw StateError('Cloud run unavailable');
    }
    final allowed = Set<String>.from(payload['allowedTools'] as List? ?? []);
    final calls = <String>{};
    final chatId = payload['chatId'] as String;
    String? accountId;
    Timer? timer;
    WebSocket? socket;
    final answer = StringBuffer();
    try {
      for (var attempt = 0; ; attempt++) {
        try {
          socket = await _open();
          if (_disposed || _detached.contains(id)) {
            throw StateError('Cloud session disposed');
          }
          var ready = false;
          await for (final data in socket.timeout(
            const Duration(seconds: 45),
          )) {
            if (data is! List<int>) throw StateError('Binary frame required');
            final frame = CloudAgentFrameCodec.decode(
              Uint8List.fromList(data),
              server: true,
            );
            final event = frame['kind'];
            final p = frame['payload'] as Map;
            if (event == 'protocol_error') {
              throw StateError('Cloud protocol error');
            }
            if (!ready) {
              if (event != 'ready') throw StateError('Expected ready');
              final owner = p['accountId'] as String;
              if (owner.isEmpty || accountId != null && owner != accountId) {
                throw StateError('Cloud account changed');
              }
              accountId = owner;
              ready = true;
              if (_cancelled.contains(id) && kind == 'run_start') {
                yield CloudAgentCompletedMessage(
                  runId: id,
                  seq: cursor,
                  timestamp: DateTime.now(),
                  answer: '',
                  finalOutcome: 'cancelled',
                );
                return;
              }
              _sockets[id] = socket;
              _send(id, kind, payload);
              payload.clear();
              if (_cancelled.contains(id)) _send(id, 'cancel_run', {});
              timer = Timer.periodic(
                const Duration(seconds: 20),
                (_) => _send(id, 'ping', {
                  'clientTimeMs': DateTime.now().millisecondsSinceEpoch,
                }),
              );
              continue;
            }
            if (event == 'pong' || event == 'not_set') continue;
            if (frame['runId'] != id) throw StateError('Unexpected run');
            final seq = frame['seq'] as int;
            if (seq <= cursor) continue;
            if (seq != cursor + 1) throw StateError('Cloud sequence gap');
            cursor = seq;
            final at = DateTime.fromMillisecondsSinceEpoch(
              frame['timestampMs'] as int,
              isUtc: true,
            );
            switch (event) {
              case 'text_delta':
                final text = p['chunk'] as String? ?? '';
                answer.write(text);
                yield CloudAgentTextMessage(
                  runId: id,
                  seq: seq,
                  timestamp: at,
                  chunk: text,
                );
              case 'run_state_changed':
                yield CloudAgentStateMessage(
                  runId: id,
                  seq: seq,
                  timestamp: at,
                  state: AgentRunState.fromValue(p['state']),
                  detail: p['detail'] ?? '',
                );
              case 'trace_event':
                yield CloudAgentTraceMessage(
                  runId: id,
                  seq: seq,
                  timestamp: at,
                  kind: p['eventType'] ?? '',
                  title: p['title'] ?? '',
                  content: p['content'] ?? '',
                );
              case 'client_tool_call':
                final name = p['toolName'] as String;
                final callId = p['callId'] as String;
                if (callId.isEmpty || !calls.add(callId)) continue;
                if (!allowed.contains(name) ||
                    calls.length > 8 ||
                    _cancelled.contains(id) ||
                    _detached.contains(id) ||
                    p.containsKey('targetSnapshot')) {
                  _send(id, 'client_tool_result', {
                    'callId': callId,
                    'ok': false,
                    'errorCode': 'TOOL_NOT_ALLOWED',
                  });
                  continue;
                }
                yield CloudAgentToolCallbackMessage(
                  runId: id,
                  seq: seq,
                  timestamp: at,
                  request: CloudAgentToolCallbackRequest(
                    runId: id,
                    callId: callId,
                    toolName: name,
                    argumentsJson: p['argumentsJson'] as String,
                  ),
                );
              case 'run_completed':
                yield CloudAgentCompletedMessage(
                  runId: id,
                  seq: seq,
                  timestamp: at,
                  finalOutcome: p['finalOutcome'],
                  answer: answer.toString(),
                  errorMessage: p['errorMessage'],
                );
                return;
            }
          }
          throw const SocketException('Cloud connection interrupted');
        } catch (error) {
          if (_disposed ||
              _detached.contains(id) ||
              attempt >= 3 ||
              cursor == 0 ||
              (error is! IOException && error is! TimeoutException)) {
            rethrow;
          }
          timer?.cancel();
          _sockets.remove(id);
          unawaited(socket?.close());
          socket = null;
          kind = 'resume_run';
          payload = {'chatId': chatId, 'lastSeq': cursor};
          await Future<void>.delayed(Duration(seconds: 1 << attempt));
          if (_disposed || _detached.contains(id)) rethrow;
        }
      }
    } finally {
      timer?.cancel();
      _detached.remove(id);
      _starting.remove(id);
      _cancelled.remove(id);
      _sockets.remove(id);
      await socket?.close();
    }
  }

  @override
  Future<void> submitToolCallbackResult(
    CloudAgentToolCallbackResponse response,
  ) async {
    _send(response.runId, 'client_tool_result', {
      'callId': response.callId,
      'ok': response.ok,
      'output': response.redactedOutput,
      'errorCode': response.errorCode,
      'errorMessage': response.errorMessage,
    });
  }

  @override
  Future<void> provideEphemeralKey({
    required String runId,
    required String apiKey,
  }) async {
    _send(runId, 'provide_key', {'apiKey': apiKey});
  }

  @override
  Future<void> cancelRun(String runId, {String reason = ''}) async {
    if (_starting.contains(runId)) _cancelled.add(runId);
    _send(runId, 'cancel_run', {'reason': reason});
  }

  @override
  void detach(String runId) {
    if (!_starting.contains(runId)) return;
    _detached.add(runId);
    unawaited(_sockets[runId]?.close());
  }

  @override
  void dispose() {
    _disposed = true;
    for (final socket in _sockets.values) {
      unawaited(socket.close());
    }
    _sockets.clear();
  }
}
