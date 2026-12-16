// User-initiated nearby discovery and endpoint resolution.
part of 'lan_share_viewmodel.dart';

/// Keeps transient BLE observations outside the LAN online device list.
extension LanShareNearbyActions on LanShareViewModel {
  /// Bind once, before this view model is exposed to routes.
  void bindNearby(LanNearbyCoordinator owner) {
    if (_nearby != null || _disposed) {
      throw StateError('Invalid nearby binding');
    }
    _nearby = owner;
    if (_isInitialized) _attachNearbyAutoResolve();
  }

  /// Subscribes to BLE observations so already-trusted peers resolve without
  /// manual taps, while untrusted observations stay isolated in nearby UI.
  void _attachNearbyAutoResolve() {
    final owner = _nearby;
    if (owner == null || _nearbyListener != null) return;
    // Re-check matching trusted hints whenever the nearby snapshot changes.
    void listener() => _autoResolveTrustedNearby();
    _nearbyListener = listener;
    owner.addListener(listener);
    _autoResolveTrustedNearby();
  }

  /// Removes the BLE auto-resolve listener and clears in-flight nonce tracking.
  void _detachNearbyAutoResolve() {
    final listener = _nearbyListener;
    if (listener != null) {
      _nearby?.removeListener(listener);
      _nearbyListener = null;
    }
    _autoResolvedNearbyNonces.clear();
  }

  /// Resolves BLE hints that cryptographically match a trusted local-direct
  /// peer whose endpoint is missing or has moved to a different IP/port.
  void _autoResolveTrustedNearby() {
    if (_disposed || !_isInitialized) return;
    final owner = _nearby;
    if (owner == null) return;
    final observations = owner.observations;
    final liveNonces = {for (final hint in observations) hint.nonce};
    _autoResolvedNearbyNonces.retainAll(liveNonces);
    for (final hint in observations) {
      if (_autoResolvedNearbyNonces.contains(hint.nonce)) continue;
      final trusted = _matchingTrustedNearbyRecord(hint);
      if (trusted == null) continue;
      _autoResolvedNearbyNonces.add(hint.nonce);
      final existing = peerStateFor(trusted.deviceId)?.discovery;
      if (existing != null &&
          hint.addresses.contains(existing.ip) &&
          existing.controlPort == hint.port) {
        continue;
      }
      _trackBackgroundOperation(
        _resolveTrustedNearbyHint(hint),
        'LAN trusted nearby auto-resolve failed',
      );
    }
  }

  /// Returns the trusted local-direct peer whose identity and certificate
  /// fingerprint match [hint], or null when [hint] is untrusted.
  LanPeerTrustRecord? _matchingTrustedNearbyRecord(NearbyDescriptor hint) {
    for (final record in _trustRecords.values) {
      if (!record.authorization.localDirect) continue;
      if (hint.matches(record.deviceId, record.certificateFingerprint)) {
        return record;
      }
    }
    return null;
  }

  /// Verifies [hint] over certificate-pinned HTTPS and ignores transient
  /// reachability errors so unreachable subnets stay quiet.
  Future<void> _resolveTrustedNearbyHint(NearbyDescriptor hint) async {
    try {
      await resolveNearby(hint);
    } on NearbyIssue {
      // Peer may be on an isolated subnet or its visibility window expired.
    }
  }

  /// Publish only when the LAN listener is ready.
  Future<void> startNearby() async {
    final owner = nearby;
    if (owner == null || !transferService.isListening) return;
    await owner.start(() async {
      if (!transferService.isListening) throw NearbyIssue.unavailable;
      final id = transferService.currentDeviceId;
      return NearbyDescriptor.create(
        identity: (
          deviceId: id,
          fingerprint: await securityService.getLocalCertificateFingerprint(id),
        ),
        profile: (
          alias: appSettings.lanDeviceAlias,
          os: Platform.operatingSystem,
        ),
        // isLocal still rejects malformed payloads. This list only chooses
        // which of this device's own addresses the window may publish.
        addresses: (await localIpInterfaces()).keys.where((address) {
          return appSettings.allowedNetworks.any(
            (network) => network.containsHost(address),
          );
        }),
        port: transferService.activePort,
      );
    });
  }

  /// Keep LAN routing independent but invite only the exact verified endpoint.
  Future<LanDiscoveredPeer> resolveNearby(NearbyDescriptor hint) async {
    final owner = nearby;
    if (owner == null || !owner.contains(hint)) throw NearbyIssue.unreachable;
    final peer = await transferService.resolveNearby(
      hint,
      active: () => !_disposed && owner.contains(hint),
      local: (await localIpInterfaces()).keys.toSet(),
    );
    if (_disposed || !owner.contains(hint)) throw NearbyIssue.unreachable;
    final previous = peerStateFor(peer.deviceId)?.discovery;
    if (previous == null ||
        previous.ip != peer.ip ||
        previous.controlPort != peer.controlPort) {
      registerDiscoveredPeer(peer);
    }
    return peer;
  }
}
