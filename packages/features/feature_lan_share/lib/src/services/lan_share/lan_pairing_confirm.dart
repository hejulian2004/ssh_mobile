// 从传输服务拆出的 LAN Control Protocol V2 配对确认处理逻辑。

part of 'lan_transfer_service.dart';

extension _LanPairingConfirmationOperations on LanTransferService {
  /// 校验配对证明并返回加密凭据。
  Future<void> _handleSecureHandshakeConfirm(
    HttpRequest request,
    Map<String, dynamic> json,
  ) async {
    final handshakeId = _trimmedPairingField(json, 'handshakeId');
    final senderDeviceId = _trimmedPairingField(json, 'deviceId');
    final targetDeviceId = _trimmedPairingField(json, 'targetDeviceId');
    final nonce = _trimmedPairingField(json, 'nonce');
    final clientProof = _trimmedPairingField(json, 'clientProof');
    final encryptedInboundCredential = _trimmedPairingField(json, 'credential');
    _rejectMalformedPairingConfirm(
      _LanPairingConfirmFields(
        handshakeId: handshakeId,
        senderDeviceId: senderDeviceId,
        targetDeviceId: targetDeviceId,
        nonce: nonce,
      ),
      _LanPairingConfirmProof(
        clientProof: clientProof,
        encryptedInboundCredential: encryptedInboundCredential,
      ),
      currentDeviceId,
    );

    _prunePendingPairingHandshakes();
    final pending = _pendingPairingHandshakes[handshakeId];
    final remoteAddress = _pairingRemoteAddress(request);
    if (pending == null ||
        pending.isExpired ||
        pending.senderDeviceId != senderDeviceId ||
        pending.nonce != nonce ||
        pending.remoteAddress != remoteAddress) {
      throw const LanHttpException(
        HttpStatus.unauthorized,
        'LAN pairing confirmation is invalid or expired.',
      );
    }
    _pendingPairingHandshakes.remove(handshakeId);
    if (!LanPairingCrypto.verifyClientProof(
      pending.sessionSecrets,
      clientProof,
    )) {
      _failPairingAuthentication(senderDeviceId);
    }

    final credentialAssociatedData = LanPairingCrypto.credentialAssociatedData(
      handshakeId: handshakeId,
      nonce: nonce,
      issuerDeviceId: senderDeviceId,
      recipientDeviceId: currentDeviceId,
    );
    late final String senderInboundAccessToken;
    try {
      final decodedCredential = await LanPairingCrypto.decryptCredential(
        encryptedInboundCredential,
        pending.sessionSecrets.sessionKey,
        associatedData: credentialAssociatedData,
      );
      final token = decodedCredential['inboundAccessToken'];
      if (token is! String || token.isEmpty || token.length > 256) {
        throw const FormatException();
      }
      senderInboundAccessToken = token;
    } catch (_) {
      _failPairingAuthentication(senderDeviceId);
    }

    if (!LanPairingCrypto.verifyAccessTokenHash(
      senderInboundAccessToken,
      pending.senderInboundAccessTokenHash,
    )) {
      _failPairingAuthentication(senderDeviceId);
    }

    _protocolGuard.checkPairingNonce(senderDeviceId, nonce);
    final accessToken = securityService.createPairingAccessToken();
    const status = 'paired';
    final requestHash = LanPairingCrypto.requestHash(pending.clientContext);
    final associatedData = LanPairingCrypto.credentialAssociatedData(
      handshakeId: handshakeId,
      nonce: nonce,
      issuerDeviceId: currentDeviceId,
      recipientDeviceId: senderDeviceId,
    );
    final encryptedCredential = await LanPairingCrypto.encryptCredential(
      {
        'protocolVersion': LanPairingCrypto.protocolVersion,
        'accessToken': accessToken,
        'status': status,
        'certFingerprint': pending.serverCertFingerprint,
        'requestNonce': nonce,
        'handshakeId': handshakeId,
        'requestHash': requestHash,
        'issuerDeviceId': currentDeviceId,
        'recipientDeviceId': senderDeviceId,
        'x25519PubKey': base64UrlEncode(pending.serverX25519PublicKey),
        'networkIdentityPubKey': base64UrlEncode(
          pending.serverNetworkIdentityPublicKey,
        ),
        'validForMs': LanPairingCrypto.credentialTtlMillis,
      },
      pending.sessionSecrets.sessionKey,
      associatedData: associatedData,
    );

    // One verified PIN is held in memory. Trust is written only when the
    // opposite direction proves the same certificate and public keys.
    final proof = LanPairingDirectionProof(
      peerDeviceId: senderDeviceId,
      initiatorDeviceId: senderDeviceId,
      certificateFingerprint: pending.senderCertFingerprint,
      x25519PublicKey: pending.senderX25519PublicKey,
      networkIdentityPublicKey: pending.senderNetworkIdentityPublicKey,
      inboundAccessToken: accessToken,
      outboundAccessToken: senderInboundAccessToken,
      alias: pending.alias,
      ip: remoteAddress,
      controlPort: pending.port,
      os: pending.os,
      notedAt: DateTime.now(),
    );
    final update = _reciprocalPairing.noteInbound(proof);
    try {
      final progress = await _applyReciprocalUpdate(
        update: update,
        observed: proof,
      );
      if (progress == null) {
        throw const LanHttpException(
          HttpStatus.unauthorized,
          'LAN pairing authentication failed.',
          discardPairingProofs: true,
        );
      }
    } on StateError {
      _discardReciprocalPairing(senderDeviceId);
      throw const LanHttpException(
        HttpStatus.conflict,
        'The device certificate changed. Unpair the device before re-pairing.',
        discardPairingProofs: true,
      );
    }

    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'protocolVersion': LanPairingCrypto.protocolVersion,
        'status': status,
        'credential': encryptedCredential,
      }),
    );
    await request.response.close();
  }
}

class _LanPairingConfirmFields {
  final String handshakeId;
  final String senderDeviceId;
  final String targetDeviceId;
  final String nonce;

  const _LanPairingConfirmFields({
    required this.handshakeId,
    required this.senderDeviceId,
    required this.targetDeviceId,
    required this.nonce,
  });
}

class _LanPairingConfirmProof {
  final String clientProof;
  final String encryptedInboundCredential;

  const _LanPairingConfirmProof({
    required this.clientProof,
    required this.encryptedInboundCredential,
  });
}

void _rejectMalformedPairingConfirm(
  _LanPairingConfirmFields fields,
  _LanPairingConfirmProof proof,
  String currentDeviceId,
) {
  final handshakeId = fields.handshakeId;
  final senderDeviceId = fields.senderDeviceId;
  final targetDeviceId = fields.targetDeviceId;
  final nonce = fields.nonce;
  final clientProof = proof.clientProof;
  final encryptedInboundCredential = proof.encryptedInboundCredential;
  if (handshakeId.length < 16 ||
      handshakeId.length > 128 ||
      senderDeviceId.isEmpty ||
      senderDeviceId.length > 128 ||
      targetDeviceId != currentDeviceId ||
      nonce.length < 16 ||
      nonce.length > 128 ||
      clientProof.isEmpty ||
      clientProof.length > 256 ||
      encryptedInboundCredential.isEmpty ||
      encryptedInboundCredential.length > 4096) {
    throw const LanHttpException(
      HttpStatus.badRequest,
      'Invalid LAN pairing confirmation.',
    );
  }
}

class _OutgoingPairingConfirmRequest {
  final LanDiscoveredPeer device;
  final int epoch;
  final String nonce;
  final String clientContext;

  const _OutgoingPairingConfirmRequest({
    required this.device,
    required this.epoch,
    required this.nonce,
    required this.clientContext,
  });
}

class _OutgoingPairingConfirmMaterial {
  final _AcceptedPairingOffer acceptedOffer;
  final String localInboundAccessToken;
  final Stopwatch stopwatch;
  final Uri url;

  const _OutgoingPairingConfirmMaterial({
    required this.acceptedOffer,
    required this.localInboundAccessToken,
    required this.stopwatch,
    required this.url,
  });
}

extension _LanPairingOutgoingConfirm on LanTransferService {
  /// 发送 confirm，校验凭据，并记下本方向的配对证明。
  Future<NetworkResult<LanPairingHandshakeProgress>> _confirmOutgoingPairing(
    _OutgoingPairingConfirmRequest confirmRequest,
    _OutgoingPairingConfirmMaterial material,
  ) async {
    final device = confirmRequest.device;
    final epoch = confirmRequest.epoch;
    final nonce = confirmRequest.nonce;
    final clientContext = confirmRequest.clientContext;
    final acceptedOffer = material.acceptedOffer;
    final localInboundAccessToken = material.localInboundAccessToken;
    final stopwatch = material.stopwatch;
    final url = material.url;
    final transports = _pairingTransports.putIfAbsent(
      device.deviceId,
      () => {},
    );
    final confirmClient = await _createHttpClient(
      peerDeviceId: device.deviceId,
      expectedFingerprint: acceptedOffer.certFingerprint,
    );
    final transport = _PairingTransport()..client = confirmClient;
    transports.add(transport);
    var confirmSent = false;
    try {
      if (epoch != (_peerPairingEpochs[device.deviceId] ?? 0)) {
        return _cancelledPairing(device.deviceId);
      }
      final request = await transport.waitFor(
        confirmClient.postUrl(url).timeout(const Duration(seconds: 4)),
      );
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      final credentialAssociatedData =
          LanPairingCrypto.credentialAssociatedData(
            handshakeId: acceptedOffer.handshakeId,
            nonce: nonce,
            issuerDeviceId: currentDeviceId,
            recipientDeviceId: device.deviceId,
          );
      final encryptedInboundCredential =
          await LanPairingCrypto.encryptCredential(
            {'inboundAccessToken': localInboundAccessToken},
            acceptedOffer.sessionSecrets.sessionKey,
            associatedData: credentialAssociatedData,
          );
      request.write(
        jsonEncode({
          'protocolVersion': LanPairingCrypto.protocolVersion,
          'phase': 'confirm',
          'handshakeId': acceptedOffer.handshakeId,
          'deviceId': currentDeviceId,
          'targetDeviceId': device.deviceId,
          'nonce': nonce,
          'credential': encryptedInboundCredential,
          'clientProof': LanPairingCrypto.createClientProof(
            acceptedOffer.sessionSecrets,
          ),
        }),
      );
      confirmSent = true;
      final response = await transport.waitFor(
        request.close().timeout(const Duration(seconds: 4)),
      );
      final json = await transport.waitFor(readBoundedJsonResponse(response));
      if (response.statusCode != HttpStatus.ok) {
        // Only an explicit proof failure drops the opposite direction.
        // A stale confirm leaves that proof in place on the peer.
        if (json['discardPairingProofs'] == true) {
          _discardReciprocalPairing(device.deviceId);
        }
        throw lanHttpException(
          response: LanHttpErrorResponse(
            statusCode: response.statusCode,
            body: json,
            peerId: device.deviceId,
            fallbackMessage: 'LAN pairing confirmation was rejected.',
          ),
          operation: NetworkOperation.sendHandshake,
        );
      }
      final encryptedCredential = json['credential'];
      if (encryptedCredential is! String || encryptedCredential.isEmpty) {
        throw const FormatException(
          'Pairing response omitted its encrypted credential',
        );
      }
      final associatedData = LanPairingCrypto.credentialAssociatedData(
        handshakeId: acceptedOffer.handshakeId,
        nonce: nonce,
        issuerDeviceId: device.deviceId,
        recipientDeviceId: currentDeviceId,
      );
      final credential = await LanPairingCrypto.decryptCredential(
        encryptedCredential,
        acceptedOffer.sessionSecrets.sessionKey,
        associatedData: associatedData,
      );
      final requestHash = LanPairingCrypto.requestHash(clientContext);
      final validatedCredential = _validatePairingCredential(
        credential,
        _LanPairingCredentialExpectation(
          binding: _LanPairingCredentialBinding(
            nonce: nonce,
            handshakeId: acceptedOffer.handshakeId,
            requestHash: requestHash,
            elapsed: stopwatch.elapsed,
          ),
          parties: _LanPairingCredentialParties(
            issuerDeviceId: device.deviceId,
            recipientDeviceId: currentDeviceId,
          ),
        ),
      );
      if (validatedCredential.certFingerprint.toLowerCase() !=
          acceptedOffer.certFingerprint) {
        throw const FormatException('LAN pairing certificate changed');
      }
      if (!_constantTimeBytesEqual(
            validatedCredential.x25519PublicKey,
            acceptedOffer.serverX25519PublicKey,
          ) ||
          !_constantTimeBytesEqual(
            validatedCredential.networkIdentityPublicKey,
            acceptedOffer.serverNetworkIdentityPublicKey,
          )) {
        throw const FormatException('LAN pairing identity changed');
      }
      // Tokens stay in memory until the opposite PIN direction verifies the
      // same peer. Network timeouts above do not reach this write.
      final proof = LanPairingDirectionProof(
        peerDeviceId: device.deviceId,
        initiatorDeviceId: currentDeviceId,
        certificateFingerprint: acceptedOffer.certFingerprint,
        x25519PublicKey: validatedCredential.x25519PublicKey,
        networkIdentityPublicKey: validatedCredential.networkIdentityPublicKey,
        inboundAccessToken: localInboundAccessToken,
        outboundAccessToken: validatedCredential.accessToken,
        alias: device.alias,
        ip: device.ip,
        controlPort: device.controlPort,
        os: device.os,
        notedAt: DateTime.now(),
      );
      if (_closing ||
          _closed ||
          epoch != (_peerPairingEpochs[device.deviceId] ?? 0)) {
        return _cancelledPairing(device.deviceId);
      }
      final update = _reciprocalPairing.noteOutbound(proof);
      try {
        final progress = await _applyReciprocalUpdate(
          update: update,
          observed: proof,
        );
        if (progress == null) {
          return NetworkFailure(
            NetworkError(
              code: NetworkErrorCode.authenticationFailed,
              message: 'LAN pairing authentication failed.',
              operation: NetworkOperation.sendHandshake,
              peerId: device.deviceId,
            ),
          );
        }
        return NetworkSuccess(progress);
      } on StateError {
        _discardReciprocalPairing(device.deviceId);
        return NetworkFailure(
          NetworkError(
            code: NetworkErrorCode.identityConflict,
            message:
                'The device certificate changed. Unpair the device before re-pairing.',
            operation: NetworkOperation.sendHandshake,
            peerId: device.deviceId,
          ),
        );
      }
    } catch (error) {
      if (confirmSent) throw _HandshakeConfirmStarted(error);
      rethrow;
    } finally {
      confirmClient.close(force: true);
      transports.remove(transport);
    }
  }
}
