// Lightweight in-memory NetworkTracePort double used by network_native_service
// unit tests to verify command and peer trace correlation without importing App
// telemetry code.

import 'package:network_native_service/network_native_service.dart';

/// Records active peer and command trace bindings in memory.
final class FakeNetworkTracePort implements NetworkTracePort {
  final Map<String, String> _peerTraces = <String, String>{};
  final Map<String, ({String peerId, String traceId})> _commandBindings =
      <String, ({String peerId, String traceId})>{};

  /// Binds [traceId] to [peerId] for subsequent connect commands.
  void bindPeer({required String peerId, required String traceId}) {
    _peerTraces[peerId] = traceId;
  }

  /// Resolves the trace ID currently bound to [commandId], if any.
  String? traceForCommand(String commandId) =>
      _commandBindings[commandId]?.traceId;

  /// Clears all bindings when the owning test finishes.
  void dispose() {
    _peerTraces.clear();
    _commandBindings.clear();
  }

  /// Returns the trace ID currently bound to [peerId], if any.
  @override
  String? traceForPeer(String peerId) => _peerTraces[peerId];

  /// Records a command-to-peer trace binding for later release assertions.
  @override
  void bindCommand({
    required String commandId,
    required String peerId,
    required String traceId,
  }) {
    _commandBindings[commandId] = (peerId: peerId, traceId: traceId);
  }

  /// Removes [commandId] and clears its peer trace when no bindings remain.
  @override
  void completeCommand(
    String commandId, {
    bool retainPeerBinding = false,
    String? traceId,
  }) {
    if (retainPeerBinding) return;
    final binding = _commandBindings.remove(commandId);
    if (binding == null) return;
    final stillReferenced = _commandBindings.values.any(
      (entry) =>
          entry.peerId == binding.peerId && entry.traceId == binding.traceId,
    );
    if (!stillReferenced && _peerTraces[binding.peerId] == binding.traceId) {
      _peerTraces.remove(binding.peerId);
    }
  }

  /// Completes and clears the trace currently bound to [peerId].
  @override
  void completePeer(String peerId, {String? traceId}) {
    releasePeerTrace(peerId: peerId, traceId: traceId);
  }

  /// Releases [peerId]'s trace only when [traceId] matches or is omitted.
  @override
  void releasePeerTrace({required String peerId, String? traceId}) {
    final current = _peerTraces[peerId];
    if (current == null || (traceId != null && current != traceId)) return;
    _peerTraces.remove(peerId);
    _commandBindings.removeWhere(
      (_, entry) => entry.peerId == peerId && entry.traceId == current,
    );
  }
}
