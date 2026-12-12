import 'dart:typed_data';
import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:test/test.dart';

void main() {
  test('V1 ping and pong match gateway wire fixtures', () {
    final ping = CloudAgentFrameCodec.encode(
      const CloudAgentClientFrame(
        runId: '',
        kind: 'ping',
        payload: {},
      ).toJson(),
    );
    expect(ping, [0, 0, 0, 5, 8, 1, 130, 1, 0]);
    final pong = CloudAgentFrameCodec.decode(
      Uint8List.fromList([0, 0, 0, 5, 8, 1, 146, 1, 0]),
      server: true,
    );
    expect(pong['kind'], 'pong');
  });
  test('converts persisted events to wire fields', () {
    for (final entry in <String, Map<String, dynamic>>{
      'ready': {'accountId': 'a', 'sandboxId': 'sb', 'heartbeatIntervalS': 20},
      'run_state_changed': {
        'state': 'awaiting_client',
        'deadlineMs': 1234567890123,
      },
      'text_delta': {'chunk': '你好'},
      'trace_event': {
        'eventType': 'status',
        'title': 'ready',
        'content': 'done',
      },
      'run_completed': {'finalOutcome': 'success'},
      'client_tool_call': {
        'callId': 'one',
        'argumentsJson': '{}',
        'deadlineMs': 1234567890123,
      },
      'protocol_error': {
        'code': 'MALFORMED_FRAME',
        'message': 'test',
        'fatal': true,
      },
    }.entries) {
      final encoded = CloudAgentFrameCodec.encode(
        CloudAgentServerFrame(
          runId: 'a',
          seq: 123,
          timestampMs: 1234567890123,
          kind: entry.key,
          payload: entry.value,
        ).toJson(),
      );
      final decoded = CloudAgentServerFrame.fromJson(
        CloudAgentFrameCodec.decode(encoded, server: true),
      );
      expect(decoded.kind, entry.key);
      expect(decoded.seq, 123);
      expect(decoded.timestampMs, 1234567890123);
      if (entry.key == 'run_state_changed') {
        expect(decoded.payload, entry.value);
      }
      if (entry.key == 'trace_event') {
        expect(decoded.payload['content'], 'done');
      }
    }
  });
  test('rejects unsupported version or corrupt payload without echo', () {
    for (final b in [
      [0, 0, 0, 2, 8, 2],
      [0, 0, 0, 1, 255],
      [0, 0, 0, 0],
      [1],
      [0, 16, 0, 1],
    ]) {
      expect(
        () => CloudAgentFrameCodec.decode(Uint8List.fromList(b)),
        throwsA(isA<CloudAgentProtocolException>()),
      );
    }
  });
}
