import 'dart:typed_data';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:test/test.dart';

void main() {
  group('CloudAgentFrameCodec', () {
    test('round-trips valid client and server frames', () {
      const clientFrame = CloudAgentClientFrame(
        runId: 'run-1',
        kind: 'run_start',
        payload: {'model': 'gpt-5', 'chatId': 'c-1'},
      );
      final bytes = CloudAgentFrameCodec.encode(clientFrame.toJson());
      expect(bytes[4], 8); // field 1, varint
      final decoded = CloudAgentClientFrame.fromJson(
        CloudAgentFrameCodec.decode(bytes),
      );
      expect(decoded.version, 1);
      expect(decoded.runId, 'run-1');
      expect(decoded.kind, 'run_start');
      expect(decoded.payload['model'], 'gpt-5');

      const serverFrame = CloudAgentServerFrame(
        seq: 3,
        runId: 'run-1',
        timestampMs: 123456,
        kind: 'text_delta',
        payload: {'chunk': 'ok'},
      );
      final sDecoded = CloudAgentServerFrame.fromJson(
        CloudAgentFrameCodec.decode(
          CloudAgentFrameCodec.encode(serverFrame.toJson()),
          server: true,
        ),
      );
      expect(sDecoded.seq, 3);
      expect(sDecoded.payload['chunk'], 'ok');
    });

    test(
      'fails closed on truncated, mismatched, oversized, or bad version',
      () {
        expect(
          () => CloudAgentFrameCodec.decode(Uint8List.fromList([0, 1])),
          throwsA(isA<CloudAgentProtocolException>()),
        );

        final badLen = Uint8List.fromList([0, 0, 0, 10, 123, 125]);
        expect(
          () => CloudAgentFrameCodec.decode(badLen),
          throwsA(isA<CloudAgentProtocolException>()),
        );

        expect(
          () => CloudAgentFrameCodec.encode({
            'version': 1,
            'kind': 'text_delta',
            'payload': {'chunk': 'a' * (maxCloudAgentFrameBytes + 10)},
          }),
          throwsA(isA<CloudAgentProtocolException>()),
        );

        expect(
          () => CloudAgentClientFrame.fromJson({
            'version': 99,
            'kind': 'ping',
            'payload': {},
          }),
          throwsA(
            isA<CloudAgentProtocolException>().having(
              (e) => e.code,
              'code',
              'UNSUPPORTED_VERSION',
            ),
          ),
        );
      },
    );
  });
}
