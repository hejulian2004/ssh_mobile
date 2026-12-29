// Unit tests verifying AppNetworkTraceAdapter delegates every NetworkTracePort
// lifecycle call to TelemetryTraceRegistry.
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/services/network/app_network_trace_adapter.dart';
import 'package:ssh_mobile/services/telemetry/telemetry_span.dart';

/// Verifies trace binding, completion, and release forwarding.
void main() {
  test('AppNetworkTraceAdapter forwards all trace lifecycle methods', () {
    final registry = TelemetryTraceRegistry();
    addTearDown(registry.dispose);
    final adapter = AppNetworkTraceAdapter(registry);

    expect(adapter.traceForPeer('peer-1'), isNull);

    registry.bindPeer(peerId: 'peer-1', traceId: 'trace-1');
    adapter.bindCommand(
      commandId: 'cmd-1',
      peerId: 'peer-1',
      traceId: 'trace-1',
    );
    expect(adapter.traceForPeer('peer-1'), 'trace-1');
    expect(registry.commandBindingCount, 1);

    adapter.completeCommand(
      'cmd-1',
      retainPeerBinding: true,
      traceId: 'trace-1',
    );
    expect(adapter.traceForPeer('peer-1'), 'trace-1');

    adapter.completePeer('peer-1', traceId: 'trace-1');
    expect(adapter.traceForPeer('peer-1'), isNull);

    registry.bindPeer(peerId: 'peer-2', traceId: 'trace-2');
    adapter.releasePeerTrace(peerId: 'peer-2', traceId: 'trace-2');
    expect(adapter.traceForPeer('peer-2'), isNull);
  });
}
