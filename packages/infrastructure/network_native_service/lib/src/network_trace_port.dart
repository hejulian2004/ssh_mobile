// Optional trace correlation port injected into NativeNetworkService so
// shared Network Protocol V2 code stays independent of App telemetry owners.

/// Optional correlation registry for associating peer and command operations
/// with an App-owned trace ID.
abstract interface class NetworkTracePort {
  /// Resolves the unambiguous trace ID currently bound to [peerId], if any.
  String? traceForPeer(String peerId);

  /// Associates native [commandId] with [peerId] and [traceId].
  void bindCommand({
    required String commandId,
    required String peerId,
    required String traceId,
  });

  /// Completes tracking for [commandId], optionally keeping its peer binding
  /// alive until the peer's terminal connection event arrives.
  void completeCommand(
    String commandId, {
    bool retainPeerBinding = false,
    String? traceId,
  });

  /// Marks the peer operation associated with [peerId] (and optional [traceId])
  /// as completed.
  void completePeer(String peerId, {String? traceId});

  /// Releases the peer trace binding after a rejected or timed-out attempt.
  void releasePeerTrace({required String peerId, String? traceId});
}
