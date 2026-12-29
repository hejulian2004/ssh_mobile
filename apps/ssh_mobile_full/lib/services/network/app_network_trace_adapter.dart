// Adapts the Full App's TelemetryTraceRegistry to the shared NetworkTracePort
// expected by network_native_service.

import 'package:network_native_service/network_native_service.dart';

import '../telemetry/telemetry_span.dart';

/// Forwards Network V2 trace correlation callbacks to [_registry].
final class AppNetworkTraceAdapter implements NetworkTracePort {
  /// Creates an adapter borrowing [_registry] without owning its lifecycle.
  const AppNetworkTraceAdapter(this._registry);

  final TelemetryTraceRegistry _registry;

  /// Returns the active trace identifier correlated with [peerId], if any.
  @override
  String? traceForPeer(String peerId) => _registry.traceForPeer(peerId);

  /// Associates [commandId] with [peerId] and [traceId] for span correlation.
  @override
  void bindCommand({
    required String commandId,
    required String peerId,
    required String traceId,
  }) {
    _registry.bindCommand(
      commandId: commandId,
      peerId: peerId,
      traceId: traceId,
    );
  }

  /// Marks [commandId] complete, optionally retaining the peer binding.
  @override
  void completeCommand(
    String commandId, {
    bool retainPeerBinding = false,
    String? traceId,
  }) {
    _registry.completeCommand(
      commandId,
      retainPeerBinding: retainPeerBinding,
      traceId: traceId,
    );
  }

  /// Marks the active trace for [peerId] complete, scoped by optional [traceId].
  @override
  void completePeer(String peerId, {String? traceId}) {
    _registry.completePeer(peerId, traceId: traceId);
  }

  /// Releases the trace binding for [peerId] when it matches optional [traceId].
  @override
  void releasePeerTrace({required String peerId, String? traceId}) {
    _registry.releasePeerTrace(peerId: peerId, traceId: traceId);
  }
}
