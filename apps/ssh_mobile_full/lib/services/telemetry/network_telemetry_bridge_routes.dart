part of 'network_telemetry_bridge.dart';

void _handleNetworkEvent(NetworkTelemetryBridge bridge, SdkEvent event) {
  if (bridge._disposed) return;
  if (event is PeerStateChanged) {
    _handlePeerStateChanged(bridge, event);
    return;
  }
  if (event is RouteAttemptChanged) {
    _handleRouteAttempt(bridge, _routeAttemptObservation(event));
    return;
  }
  if (event is RouteChanged) {
    _recordRouteEvaluated(bridge, event.snapshot);
    return;
  }
  if (event is RelayStateChanged) {
    _handleRelayStateChanged(bridge, event);
  }
}

void _handlePeerStateChanged(
  NetworkTelemetryBridge bridge,
  PeerStateChanged event,
) {
  if (event.state == PeerConnectionState.connected) {
    _handlePeerConnected(bridge, event);
    return;
  }
  if (event.state == PeerConnectionState.failed) {
    _handlePeerFailed(bridge, event);
    return;
  }
  if (event.state == PeerConnectionState.disconnected) {
    _handlePeerDisconnected(bridge, event);
  }
}

void _handlePeerConnected(
  NetworkTelemetryBridge bridge,
  PeerStateChanged event,
) {
  final traceId = _traceForPeer(bridge, event.peerId);
  if (traceId == null) return;
  if (event.routeType == NetworkRouteType.relay) {
    _recordRelayConnected(bridge, traceId);
  }
  // A direct connected event is followed by RouteChanged, which is
  // the only event carrying a measured RTT. Keep its trace alive
  // until that route observation arrives.
  if (event.routeType != NetworkRouteType.quicDirect) {
    _forgetPeer(bridge, event.peerId, traceId: traceId);
  }
}

void _handlePeerFailed(NetworkTelemetryBridge bridge, PeerStateChanged event) {
  final traceId = _traceForPeer(bridge, event.peerId);
  final pending = traceId == null
      ? null
      : _pendingDirectFailureFor(bridge, event.peerId, traceId);
  if (traceId != null &&
      (pending != null ||
          _isDirectAttempt(
            routeType: event.routeType,
            routeTopology: event.routeTopology,
            routeTransport: event.routeTransport,
            error: event.error,
          ))) {
    if (pending != null) {
      _recordQuicFailed(bridge, traceId, pending.error, fallbackUsed: false);
      bridge._recordedDirectFailures[pending.attemptId] = traceId;
      bridge._pendingDirectFailures.remove(pending.attemptId);
    } else if (!_hasRecordedDirectFailure(bridge, event.peerId, traceId)) {
      // Legacy/native peers may not emit the causal observation. A
      // terminal direct failure still records QUIC failure, but never
      // fabricates a Relay fallback without a fallback phase.
      _recordQuicFailed(bridge, traceId, event.error, fallbackUsed: false);
    }
    _forgetPeer(bridge, event.peerId, traceId: traceId);
    return;
  }
  if (traceId != null) _forgetPeer(bridge, event.peerId, traceId: traceId);
}

void _handlePeerDisconnected(
  NetworkTelemetryBridge bridge,
  PeerStateChanged event,
) {
  final traceId = _traceForPeer(bridge, event.peerId);
  if (traceId != null) _forgetPeer(bridge, event.peerId, traceId: traceId);
}

void _handleRelayStateChanged(
  NetworkTelemetryBridge bridge,
  RelayStateChanged event,
) {
  final error = event.error;
  if (event.state == RelayConnectionState.connected) {
    final traceId = _traceForRelay(bridge);
    if (traceId != null) _recordRelayConnected(bridge, traceId);
    return;
  }
  if (event.state == RelayConnectionState.failed) {
    _handleRelayFailed(bridge, error);
    return;
  }
  if (event.state == RelayConnectionState.connecting) {
    final traceId = _traceForRelay(bridge);
    if (traceId != null) bridge._relayTraceId = traceId;
  }
}

void _handleRelayFailed(NetworkTelemetryBridge bridge, NetworkError? error) {
  final traceId = _traceForRelay(bridge);
  final reason = error?.message ?? 'relay_failed';
  final fallbackUsed =
      error?.code == NetworkErrorCode.noRoute ||
      error?.code == NetworkErrorCode.relayError;
  if (traceId != null) {
    _recordRelayFailed(bridge, traceId, reason, fallbackUsed);
  }
  _clearRelayContext(bridge, traceId);
}

_RouteAttemptObservation _routeAttemptObservation(RouteAttemptChanged event) {
  return _RouteAttemptObservation(
    identity: _RouteAttemptIdentity(
      peerId: event.peerId,
      attemptId: event.attemptId,
      commandId: event.commandId,
    ),
    phase: event.phase,
    routeType: event.routeType,
    error: event.error,
  );
}

/// RouteChanged 表示路由评估完成，投影为 quic/relay connected 事件。
void _recordRouteEvaluated(
  NetworkTelemetryBridge bridge,
  SdkRouteSnapshot snapshot,
) {
  final traceId = _traceForPeer(bridge, snapshot.peerId);
  if (traceId == null) return;
  final rttMs = snapshot.rtt?.inMilliseconds ?? 0;

  switch (snapshot.routeType) {
    case NetworkRouteType.quicDirect:
      _recordQuicConnected(
        bridge,
        traceId,
        snapshot.rtt == null ? null : rttMs,
      );
      _forgetPeer(bridge, snapshot.peerId, traceId: traceId);
    case NetworkRouteType.relay:
      bridge._relayTraceId = traceId;
      bridge._relayPeerId = snapshot.peerId;
      _recordRelayConnected(bridge, traceId);
    case NetworkRouteType.lan:
    // LAN 直连不单独上报；保留 operation context 供后续失败事件关联。
    case NetworkRouteType.unspecified:
      // 路由未评估完成，不产生可聚合的事件。
      break;
  }
}

void _handleRouteAttempt(
  NetworkTelemetryBridge bridge,
  _RouteAttemptObservation attempt,
) {
  final identity = attempt.identity;
  _pruneLocalContexts(bridge);
  if (!_routeAttemptMatchesPhase(attempt.phase, attempt.routeType)) return;
  final traceId = _traceForRouteAttempt(
    bridge,
    identity.peerId,
    identity.attemptId,
    identity.commandId,
  );
  if (traceId == null) return;
  _rememberAttempt(
    bridge,
    identity.attemptId,
    _BridgeAttemptContext(
      peerId: identity.peerId,
      traceId: traceId,
      touchedAt: bridge._clock(),
    ),
  );

  switch (attempt.phase) {
    case RouteAttemptPhase.directFailed:
      _rememberDirectFailure(bridge, identity, traceId, attempt.error);
    case RouteAttemptPhase.relayFallbackStarted:
      _handleRelayFallbackStarted(bridge, identity, traceId, attempt.error);
    case RouteAttemptPhase.relayConnected:
      bridge._relayTraceId = traceId;
      bridge._relayPeerId = identity.peerId;
    case RouteAttemptPhase.relayFailed:
      _recordRelayFailed(
        bridge,
        traceId,
        attempt.error?.message ?? 'relay_failed',
        true,
      );
      _clearRelayContext(bridge, traceId);
    case RouteAttemptPhase.unspecified:
      break;
  }
}

void _rememberDirectFailure(
  NetworkTelemetryBridge bridge,
  _RouteAttemptIdentity identity,
  String traceId,
  NetworkError? error,
) {
  bridge._pendingDirectFailures[identity.attemptId] = _PendingDirectFailure(
    peerId: identity.peerId,
    traceId: traceId,
    attemptId: identity.attemptId,
    error: error,
    touchedAt: bridge._clock(),
  );
}

void _handleRelayFallbackStarted(
  NetworkTelemetryBridge bridge,
  _RouteAttemptIdentity identity,
  String traceId,
  NetworkError? error,
) {
  final pending = bridge._pendingDirectFailures[identity.attemptId];
  if (pending == null || pending.traceId != traceId) {
    // A missing DirectFailed event is still recoverable because the
    // fallback phase carries its direct error and command correlation.
    _recordQuicFailed(bridge, traceId, error, fallbackUsed: true);
  } else {
    _recordQuicFailed(bridge, traceId, pending.error, fallbackUsed: true);
    bridge._pendingDirectFailures.remove(identity.attemptId);
  }
  bridge._recordedDirectFailures[identity.attemptId] = traceId;
  bridge._relayTraceId = traceId;
  bridge._relayPeerId = identity.peerId;
  _recordRelayFallbackReason(
    bridge,
    traceId,
    error?.message ?? 'direct route failed',
  );
}

bool _routeAttemptMatchesPhase(
  RouteAttemptPhase phase,
  NetworkRouteType routeType,
) => switch (phase) {
  RouteAttemptPhase.directFailed => routeType == NetworkRouteType.quicDirect,
  RouteAttemptPhase.relayFallbackStarted ||
  RouteAttemptPhase.relayConnected ||
  RouteAttemptPhase.relayFailed => routeType == NetworkRouteType.relay,
  RouteAttemptPhase.unspecified => false,
};

bool _isDirectAttempt({
  required NetworkRouteType routeType,
  required NetworkRouteTopology routeTopology,
  required NetworkRouteTransport routeTransport,
  required NetworkError? error,
}) {
  return routeType == NetworkRouteType.quicDirect ||
      routeTopology == NetworkRouteTopology.direct ||
      routeTransport == NetworkRouteTransport.quic ||
      error?.code == NetworkErrorCode.quicError ||
      error?.code == NetworkErrorCode.natError;
}

final class _RouteAttemptObservation {
  const _RouteAttemptObservation({
    required this.identity,
    required this.phase,
    required this.routeType,
    required this.error,
  });

  final _RouteAttemptIdentity identity;
  final RouteAttemptPhase phase;
  final NetworkRouteType routeType;
  final NetworkError? error;
}

final class _RouteAttemptIdentity {
  const _RouteAttemptIdentity({
    required this.peerId,
    required this.attemptId,
    required this.commandId,
  });

  final String peerId;
  final String attemptId;
  final String? commandId;
}
