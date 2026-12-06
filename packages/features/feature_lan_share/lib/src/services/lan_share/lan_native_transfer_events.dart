part of 'lan_native_transfer_coordinator.dart';

extension LanNativeTransferEvents on LanNativeTransferCoordinator {
  void _handleNetworkEvent(SdkEvent event) {
    if (_disposed) return;
    if (event case final IncomingTransferOffer offer) {
      unawaited(_processIncomingOffer(offer));
    }
    _updateRouteStateFromEvent(event);
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> _processIncomingOffer(IncomingTransferOffer offer) async {
    if (_disposed) return;
    final policyResult = await _policyPort.getPeerPolicy(offer.peerId);
    if (policyResult is NetworkFailure<LanPeerPolicySnapshot>) {
      await _respondNative(offer, accept: false);
      return;
    }
    final policy = (policyResult as NetworkSuccess<LanPeerPolicySnapshot>).data;
    if (!policy.isTrusted ||
        !isIncomingRouteAuthorized(
          policy.trust!.authorization,
          offer.routeType,
        )) {
      await _respondNative(offer, accept: false);
      return;
    }

    if (_committedDecisions.containsKey(offer.transferId)) {
      return;
    }
    final isNewOffer = !_pendingOffers.containsKey(offer.transferId);
    _pendingOffers[offer.transferId] = offer;
    _offerTimers[offer.transferId] ??= Timer(offerTimeout, () {
      unawaited(_expireOffer(offer));
    });
    if (isNewOffer && !_incomingOffers.isClosed) {
      _incomingOffers.add(offer);
    }
  }

  void _updateRouteStateFromEvent(SdkEvent event) {
    final changed = _routeChangedBy(event);
    if (changed && !_routeStateController.isClosed) {
      _routeStateController.add(
        Map<String, LanPeerRouteState>.unmodifiable(_routeStates),
      );
    }
  }

  bool _routeChangedBy(SdkEvent event) {
    if (event case final PeerStateChanged stateEvent) {
      return _applyPeerState(stateEvent);
    }
    if (event case final RouteChanged routeEvent) {
      return _applyRouteChanged(routeEvent);
    }
    if (event case final RelayStateChanged relayEvent) {
      return _applyRelayState(relayEvent);
    }
    if (event case final PeerPresenceChanged presenceEvent) {
      return _applyPeerPresence(presenceEvent);
    }
    if (event case final PeerPresenceSnapshot snapshotEvent) {
      return _applyPresenceSnapshot(snapshotEvent);
    }
    return false;
  }

  bool _applyPeerState(PeerStateChanged stateEvent) {
    final current =
        _routeStates[stateEvent.peerId] ?? const LanPeerRouteState();
    final isOnline = stateEvent.state == PeerConnectionState.connected;
    final activeRoute = isOnline
        ? stateEvent.routeType
        : NetworkRouteType.unspecified;
    final directRoute =
        stateEvent.routeType == NetworkRouteType.quicDirect ||
        stateEvent.routeType == NetworkRouteType.lan;
    _routeStates[stateEvent.peerId] = current.copyWith(
      activeRoute: activeRoute,
      directAvailable: directRoute ? isOnline : current.directAvailable,
      relayAvailable: stateEvent.routeType == NetworkRouteType.relay
          ? isOnline
          : current.relayAvailable,
    );
    return true;
  }

  bool _applyRouteChanged(RouteChanged routeEvent) {
    final snap = routeEvent.snapshot;
    final current = _routeStates[snap.peerId] ?? const LanPeerRouteState();
    final isDirect =
        snap.routeType == NetworkRouteType.quicDirect ||
        snap.routeType == NetworkRouteType.lan;
    final isRelay = snap.routeType == NetworkRouteType.relay;
    _routeStates[snap.peerId] = current.copyWith(
      activeRoute: snap.routeType,
      endpoint: snap.endpoint,
      directAvailable: isDirect ? true : current.directAvailable,
      relayAvailable: isRelay ? true : current.relayAvailable,
    );
    return true;
  }

  bool _applyRelayState(RelayStateChanged relayEvent) {
    if (relayEvent.state == RelayConnectionState.connected) return false;
    var changed = false;
    for (final entry in _routeStates.entries) {
      if (entry.value.relayAvailable) {
        _routeStates[entry.key] = entry.value.copyWith(relayAvailable: false);
        changed = true;
      }
    }
    return changed;
  }

  bool _applyPeerPresence(PeerPresenceChanged presenceEvent) {
    final current =
        _routeStates[presenceEvent.peerId] ?? const LanPeerRouteState();
    final isOnline =
        presenceEvent.state == PeerPresenceState.online ||
        presenceEvent.state == PeerPresenceState.updated;
    _routeStates[presenceEvent.peerId] = current.copyWith(
      relayAvailable: isOnline,
    );
    return true;
  }

  bool _applyPresenceSnapshot(PeerPresenceSnapshot snapshotEvent) {
    final snapshotPeerIds = <String>{};
    for (final peer in snapshotEvent.peers) {
      snapshotPeerIds.add(peer.peerId);
      final current = _routeStates[peer.peerId] ?? const LanPeerRouteState();
      final isOnline =
          peer.state == PeerPresenceState.online ||
          peer.state == PeerPresenceState.updated;
      _routeStates[peer.peerId] = current.copyWith(relayAvailable: isOnline);
    }
    for (final entry in _routeStates.entries) {
      if (!snapshotPeerIds.contains(entry.key) && entry.value.relayAvailable) {
        _routeStates[entry.key] = entry.value.copyWith(relayAvailable: false);
      }
    }
    return true;
  }
}
