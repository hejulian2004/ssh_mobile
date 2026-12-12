import 'dart:convert';
import 'dart:typed_data';

import 'cloud_agent.pb.dart' as pb;

/// Hard frame payload ceiling defined in protocol/CLOUD_AGENT_V1_CONTRACT.md.
const int maxCloudAgentFrameBytes = 1024 * 1024;
const int cloudAgentProtocolVersion = 1;

final class CloudAgentProtocolException implements Exception {
  final String code;
  final String message;
  final bool fatal;

  const CloudAgentProtocolException({
    required this.code,
    required this.message,
    this.fatal = true,
  });

  @override
  String toString() => 'CloudAgentProtocolException($code): $message';
}

/// Wire envelope for Client -> Server frames over /v3/agent/ws.
final class CloudAgentClientFrame {
  final int version;
  final String runId;
  final String kind;
  final Map<String, dynamic> payload;

  const CloudAgentClientFrame({
    this.version = cloudAgentProtocolVersion,
    required this.runId,
    required this.kind,
    required this.payload,
  });

  Map<String, dynamic> toJson() => {
    'version': version,
    'runId': runId,
    'kind': kind,
    'payload': payload,
  };

  factory CloudAgentClientFrame.fromJson(Map<String, dynamic> json) {
    final version = json['version'] is int ? json['version'] as int : 0;
    if (version != cloudAgentProtocolVersion) {
      throw CloudAgentProtocolException(
        code: 'UNSUPPORTED_VERSION',
        message: 'Unsupported protocol version: $version',
      );
    }
    final kind = json['kind'] as String? ?? '';
    if (kind.isEmpty) {
      throw const CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Missing frame kind.',
      );
    }
    final rawPayload = json['payload'];
    return CloudAgentClientFrame(
      version: version,
      runId: json['runId'] as String? ?? '',
      kind: kind,
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{},
    );
  }
}

/// Wire envelope for Server -> Client frames over /v3/agent/ws.
final class CloudAgentServerFrame {
  final int version;
  final int seq;
  final String runId;
  final int timestampMs;
  final String kind;
  final Map<String, dynamic> payload;

  const CloudAgentServerFrame({
    this.version = cloudAgentProtocolVersion,
    required this.seq,
    required this.runId,
    required this.timestampMs,
    required this.kind,
    required this.payload,
  });

  Map<String, dynamic> toJson() => {
    'version': version,
    'seq': seq,
    'runId': runId,
    'timestampMs': timestampMs,
    'kind': kind,
    'payload': payload,
  };

  factory CloudAgentServerFrame.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return CloudAgentServerFrame(
      version: json['version'] is int
          ? json['version'] as int
          : cloudAgentProtocolVersion,
      seq: json['seq'] is int ? json['seq'] as int : 0,
      runId: json['runId'] as String? ?? '',
      timestampMs: json['timestampMs'] is int ? json['timestampMs'] as int : 0,
      kind: json['kind'] as String? ?? '',
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{},
    );
  }
}

/// Length-prefixed binary framing: `[u32 big-endian length][V1 protobuf]`.
/// Enforces the 1 MiB ceiling and exact length match (fail closed).
abstract final class CloudAgentFrameCodec {
  static Uint8List encode(Map<String, dynamic> frameJson) {
    final kind = frameJson['kind'] as String;
    final field = kind.replaceAllMapped(
      RegExp('_([a-z])'),
      (m) => m[1]!.toUpperCase(),
    );
    final payload = Map<String, dynamic>.from(frameJson['payload'] as Map);
    final server =
        frameJson.containsKey('seq') ||
        pb.ServerFrame_Kind.values.any((k) => k.name == field);
    switch (kind) {
      case 'trace_event':
        payload['payloadJson'] = jsonEncode({
          'title': payload.remove('title'),
          'content': payload.remove('content'),
        });
      case 'run_state_changed':
        payload['state'] =
            'RUN_STATE_${payload['state'].toString().toUpperCase()}';
      case 'protocol_error':
        payload['code'] = 'PROTOCOL_ERROR_CODE_${payload['code']}';
      case 'client_tool_call':
        final deadline = payload.remove('deadlineMs') as int?;
        if (deadline != null) {
          payload['timeoutMs'] =
              (deadline - DateTime.now().millisecondsSinceEpoch).clamp(
                0,
                0xffffffff,
              );
        }
      case 'run_completed':
        // The V1 answer is carried by text_delta frames.
        payload.remove('answer');
    }
    final fields = {...frameJson}
      ..remove('kind')
      ..remove('payload');
    if (fields['runId'] == '') fields.remove('runId');
    fields[field] = payload;
    final message = server ? pb.ServerFrame() : pb.ClientFrame();
    message.mergeFromProto3Json(fields);
    final body = message.writeToBuffer();
    if (body.length > maxCloudAgentFrameBytes) {
      throw CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Encoded frame exceeds 1 MiB limit (${body.length} bytes).',
      );
    }
    final out = Uint8List(4 + body.length);
    final view = ByteData.sublistView(out);
    view.setUint32(0, body.length, Endian.big);
    out.setRange(4, out.length, body);
    return out;
  }

  static Map<String, dynamic> decode(Uint8List bytes, {bool server = false}) {
    if (bytes.length < 4) {
      throw const CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Frame shorter than 4-byte length prefix.',
      );
    }
    final declaredLen = ByteData.sublistView(bytes).getUint32(0, Endian.big);
    if (declaredLen > maxCloudAgentFrameBytes) {
      throw CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Frame length $declaredLen exceeds 1 MiB limit.',
      );
    }
    if (declaredLen != bytes.length - 4) {
      throw CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message:
            'Frame length mismatch: declared=$declaredLen actual=${bytes.length - 4}.',
      );
    }
    try {
      final body = Uint8List.sublistView(bytes, 4);
      final message = server
          ? pb.ServerFrame.fromBuffer(body)
          : pb.ClientFrame.fromBuffer(body);
      final fields = message.toProto3Json() as Map;
      if (fields['version'] != 1) {
        throw const CloudAgentProtocolException(
          code: 'UNSUPPORTED_VERSION',
          message: 'Expected V1',
        );
      }
      final name = message is pb.ServerFrame
          ? message.whichKind().name
          : (message as pb.ClientFrame).whichKind().name;
      final kind = name.replaceAllMapped(
        RegExp('[A-Z]'),
        (m) => '_${m[0]!.toLowerCase()}',
      );
      final payload = Map<String, dynamic>.from(fields[name] as Map? ?? {});
      for (final key in [
        'deadlineMs',
        'clientTimeMs',
        'serverTimeMs',
        'lastSeq',
      ]) {
        if (payload[key] != null) {
          payload[key] = int.parse(payload[key].toString());
        }
      }
      if (kind == 'run_state_changed') {
        payload['state'] = payload['state']
            .toString()
            .replaceFirst('RUN_STATE_', '')
            .toLowerCase();
      }
      if (kind == 'trace_event' && payload.containsKey('payloadJson')) {
        final trace = jsonDecode(payload['payloadJson'] as String) as Map;
        payload['title'] = trace['title'];
        payload['content'] = trace['content'];
      }
      return {
        'version': 1,
        'runId': fields['runId'] ?? '',
        'kind': kind,
        'payload': payload,
        if (server) 'seq': int.parse(fields['seq'] ?? '0'),
        if (server) 'timestampMs': int.parse(fields['timestampMs'] ?? '0'),
      };
    } on CloudAgentProtocolException {
      rethrow;
    } catch (_) {
      throw CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Invalid protobuf payload',
      );
    }
  }
}
