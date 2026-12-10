import 'dart:convert';
import 'dart:typed_data';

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

/// Length-prefixed binary framing: `[u32 big-endian length][UTF-8 JSON bytes]`.
/// Enforces the 1 MiB ceiling and exact length match (fail closed).
abstract final class CloudAgentFrameCodec {
  static Uint8List encode(Map<String, dynamic> frameJson) {
    final body = utf8.encode(jsonEncode(frameJson));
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

  static Map<String, dynamic> decode(Uint8List bytes) {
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
      final decoded = jsonDecode(utf8.decode(bytes.sublist(4)));
      if (decoded is! Map<String, dynamic>) {
        throw const CloudAgentProtocolException(
          code: 'MALFORMED_FRAME',
          message: 'Frame body must be a JSON object.',
        );
      }
      return decoded;
    } on CloudAgentProtocolException {
      rethrow;
    } catch (e) {
      throw CloudAgentProtocolException(
        code: 'MALFORMED_FRAME',
        message: 'Invalid UTF-8/JSON frame payload: $e',
      );
    }
  }
}
