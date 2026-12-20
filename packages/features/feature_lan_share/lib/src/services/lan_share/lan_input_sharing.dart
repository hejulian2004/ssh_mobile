// Projects LAN pairing trust into a grant for direct desktop input sharing.
part of 'lan_native_transfer_coordinator.dart';

/// A pairing projection for desktop input authorization. Bearer credentials and
/// the trust store stay with LAN Share.
final class LanInputSharingGrant {
  const LanInputSharingGrant._(this.peerId, this.pairing, this.pinnedKeys);

  final String peerId;
  final String pairing;
  final Uint8List pinnedKeys;
}

extension LanInputSharingControl on LanNativeTransferCoordinator {
  /// Returns a grant only while the peer remains eligible for direct input.
  Future<LanInputSharingGrant?> inputSharingGrant(String peerId) async {
    final trust = await _inputTrust(peerId);
    return trust == null ? null : _inputGrant(trust);
  }

  /// Confirms capabilities via pinned HTTPS and sets the existing registered
  /// peer's local endpoint. The desktop input session selects its own Direct
  /// lease without a generic ConnectPeer intent or a Relay fallback.
  /// A transient discovery owner may withdraw its offer via [isCurrent].
  Future<bool> prepareInputSharing(
    LanInputSharingGrant grant,
    LanDiscoveredPeer? discovery, {
    bool Function()? isCurrent,
  }) async {
    if (discovery == null || discovery.deviceId != grant.peerId) return false;
    final trust = await _inputTrust(grant.peerId);
    if (trust == null || _inputGrant(trust).pairing != grant.pairing) {
      return false;
    }
    final resolved = _transferService.resolvePeer(discovery);
    final address = InternetAddress.tryParse(resolved.ip);
    if (address == null || !_inputAddress(address, allowedNetworks?.call())) {
      return false;
    }
    if (isCurrent?.call() == false) return false;
    final result = await _fetchCapabilities(resolved, trust);
    if (result is! NetworkSuccess<_NativeCapability> ||
        result.data.desktopInputVersion !=
            LanControlProtocol.desktopInputVersion) {
      return false;
    }
    final current = await inputSharingGrant(grant.peerId);
    if (current?.pairing != grant.pairing || isCurrent?.call() == false) {
      return false;
    }
    final update = await _policyPort.updateDirectEndpoint(
      grant.peerId,
      LanNativeTransferCoordinator._formatEndpoint(
        resolved.ip,
        result.data.nativePort,
      ),
    );
    return update is NetworkSuccess<void> &&
        (await inputSharingGrant(grant.peerId))?.pairing == grant.pairing;
  }

  /// Rejects self, revoked, blocked and non-direct peers before exposing trust.
  Future<LanPeerTrustRecord?> _inputTrust(String peerId) async {
    if (_disposed || peerId == _transferService.currentDeviceId) return null;
    final result = await _policyPort.getPeerPolicy(peerId);
    if (_disposed || result is! NetworkSuccess<LanPeerPolicySnapshot>) {
      return null;
    }
    final policy = result.data;
    final trust = policy.trust;
    return policy.isTrusted &&
            !policy.runtimeBlocked &&
            !policy.revoked &&
            trust?.authorization.localDirect == true
        ? trust
        : null;
  }
}

/// Binds approval to the pairing generation, credentials and pinned keys.
LanInputSharingGrant _inputGrant(LanPeerTrustRecord trust) {
  final keys = Uint8List.fromList([
    ...trust.networkIdentityPublicKey,
    ...trust.x25519PublicKey,
  ]).asUnmodifiableView();
  final pairing = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            trust.deviceId,
            trust.createdAt.toUtc().microsecondsSinceEpoch,
            trust.certificateFingerprint,
            base64Encode(keys),
            trust.inboundAccessToken,
            trust.outboundAccessToken,
          ]),
        ),
      )
      .toString();
  return LanInputSharingGrant._(trust.deviceId, pairing, keys);
}

/// Link-local stays eligible for input. A null list keeps today's private check.
bool _inputAddress(InternetAddress address, List<LanAllowedNetwork>? allowed) {
  if (address.type != InternetAddressType.IPv4 ||
      address.isLoopback ||
      address.isMulticast) {
    return false;
  }
  final bytes = address.rawAddress;
  if (bytes[0] == 169 && bytes[1] == 254) return true;
  if (allowed == null) {
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }
  return allowed.any((network) => network.contains(address));
}
