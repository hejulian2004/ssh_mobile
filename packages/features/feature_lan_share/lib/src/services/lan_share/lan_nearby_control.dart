// Bind a single foreground radio observation to a local HTTPS listener.
part of 'lan_transfer_service.dart';

/// HTTPS control operations shared with the LAN service.
extension LanNearbyControl on LanTransferService {
  /// Only resolve nonces issued during this foreground visibility window.
  Future<void> _handleNearby(HttpRequest request) async {
    final nonce = nearbyNonce?.call();
    if (nonce == null ||
        nonce.isEmpty ||
        request.headers.value('x-nearby-nonce') != nonce) {
      throw const LanHttpException(HttpStatus.notFound, 'Discovery expired.');
    }
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'deviceId': currentDeviceId}));
    await request.response.close();
  }

  /// Probes only LAN Share control ports. No credentials are sent before pinning.
  Future<LanDiscoveredPeer> resolveNearby(
    NearbyDescriptor hint, {
    required bool Function() active,
    required Set<String> local,
  }) async {
    if (!LanTransferService.httpPortCandidates.contains(hint.port)) {
      throw NearbyIssue.unreachable;
    }
    for (final address in hint.addresses) {
      if (!active() || _closing || _closed) break;
      if (local.contains(address) || !NearbyDescriptor.isLocal(address)) {
        continue;
      }
      final allowed = shareAddressAllowed;
      if (allowed != null && !allowed(address)) continue;
      final client = await _createHttpClient(allowUntrusted: true);
      const limit = Duration(seconds: 4);
      try {
        final uri = Uri(
          scheme: 'https',
          host: address,
          port: hint.port,
          path: '/api/lan/nearby',
        );
        final request = await client.getUrl(uri).timeout(limit);
        request.followRedirects = false;
        request.headers.set('x-nearby-nonce', hint.nonce);
        final response = await request.close().timeout(limit);
        final cert = response.certificate;
        if (response.statusCode != HttpStatus.ok || cert == null) continue;
        final body = await readBoundedJsonResponse(response, timeout: limit);
        final fingerprint = crypto.sha256.convert(cert.der).toString();
        final id = await _verifyNearbyIdentity(
          hint,
          body['deviceId'],
          fingerprint,
        );
        if (!active()) break;
        final peer = LanDiscoveredPeer(
          deviceId: id,
          alias: hint.alias,
          ip: address,
          controlPort: hint.port,
          deviceType: _guessDeviceType(hint.os),
          os: hint.os,
          lastSeen: DateTime.now(),
        );
        _nearbyPins[peer] = fingerprint;
        return peer;
      } on IOException {
        continue;
      } on TimeoutException {
        continue;
      } on FormatException {
        throw NearbyIssue.conflict;
      } finally {
        client.close(force: true);
      }
    }
    throw NearbyIssue.unreachable;
  }

  /// Bind the advertised identity to the certificate and existing local trust.
  Future<String> _verifyNearbyIdentity(
    NearbyDescriptor hint,
    Object? id,
    String fingerprint,
  ) async {
    if (id is! String ||
        id.isEmpty ||
        id.length > 128 ||
        id == currentDeviceId ||
        !hint.matches(id, fingerprint)) {
      throw NearbyIssue.conflict;
    }
    final trust = await securityService.peerTrustStore.read(id);
    if (trust != null &&
        (trust.certificateFingerprint.toLowerCase() != fingerprint ||
            !trust.authorization.localDirect)) {
      throw NearbyIssue.conflict;
    }
    return id;
  }
}
