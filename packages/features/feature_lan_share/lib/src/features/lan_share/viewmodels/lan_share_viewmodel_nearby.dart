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
    if (previous == null) registerDiscoveredPeer(peer);
    return peer;
  }
}
