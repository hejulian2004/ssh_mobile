part of 'lan_transfer_service.dart';

extension LanPairingClient on LanTransferService {
  /// Terminates PIN verification without removing existing trust or runtime.
  void cancelPairingAuthentication(String peerId) {
    _peerPairingEpochs[peerId] = (_peerPairingEpochs[peerId] ?? 0) + 1;
    _discardReciprocalPairing(peerId);
    _pendingPairingHandshakes.removeWhere(
      (_, entry) => entry.senderDeviceId == peerId,
    );
    for (final transport
        in _pairingTransports[peerId]?.toList() ?? <_PairingTransport>[]) {
      transport.cancel();
    }
  }

  /// 发送 V2 握手请求，并校验配对 PIN 响应。
  ///
  /// 单方向成功返回 [LanPairingHandshakeProgress.waitingForPeer]，
  /// 双方证明指向同一对端后才返回 [LanPairingHandshakeProgress.paired]。
  Future<NetworkResult<LanPairingHandshakeProgress>> sendHandshake(
    LanDiscoveredPeer device,
    String pin,
    String localAlias, {
    bool isInitiator = true,
  }) {
    if (_outboundPairingOperations[device.deviceId]?.isNotEmpty == true) {
      return Future.value(
        NetworkFailure(
          NetworkError(
            code: NetworkErrorCode.invalidState,
            message: 'PIN verification is already connecting.',
            operation: NetworkOperation.sendHandshake,
            peerId: device.deviceId,
          ),
        ),
      );
    }
    final operation = _sendHandshake(
      device,
      pin,
      localAlias,
      isInitiator: isInitiator,
    );
    final pending = _outboundPairingOperations.putIfAbsent(
      device.deviceId,
      () => {},
    );
    pending.add(operation);
    return operation.whenComplete(() {
      pending.remove(operation);
      if (pending.isEmpty) {
        _outboundPairingOperations.remove(device.deviceId);
        _pairingTransports.remove(device.deviceId);
      }
    });
  }

  Future<NetworkResult<LanPairingHandshakeProgress>> _sendHandshake(
    LanDiscoveredPeer device,
    String pin,
    String localAlias, {
    bool isInitiator = true,
  }) async {
    final generation = _peerPairingEpochs[device.deviceId] ?? 0;
    Object? lastError;
    for (int attempt = 1; attempt <= 3; attempt++) {
      if (_closing ||
          _closed ||
          generation != (_peerPairingEpochs[device.deviceId] ?? 0)) {
        return _cancelledPairing(device.deviceId);
      }
      try {
        final result = await _sendHandshakeAttempt(
          device,
          pin,
          localAlias,
          isInitiator: isInitiator,
        );
        return result;
      } on _HandshakeConfirmStarted catch (started) {
        if (generation != (_peerPairingEpochs[device.deviceId] ?? 0)) {
          return _cancelledPairing(device.deviceId);
        }
        // The peer may already have stored this attempt's tokens.
        return NetworkFailure(
          lanNetworkError(
            started.cause,
            operation: NetworkOperation.sendHandshake,
            peerId: device.deviceId,
          ),
        );
      } catch (e) {
        lastError = lanNetworkError(
          e,
          operation: NetworkOperation.sendHandshake,
          peerId: device.deviceId,
        );
      }

      if (_closing ||
          _closed ||
          generation != (_peerPairingEpochs[device.deviceId] ?? 0)) {
        return _cancelledPairing(device.deviceId);
      }

      if (attempt < 3) {
        await Future.delayed(Duration(milliseconds: 400 * attempt));
      }
    }

    if (lastError is NetworkError) {
      return NetworkFailure(lastError);
    }
    return NetworkFailure(
      NetworkError(
        code: NetworkErrorCode.ioError,
        message: 'LAN handshake failed.',
        operation: NetworkOperation.sendHandshake,
        peerId: device.deviceId,
      ),
    );
  }

  /// 执行一次 V2 配对握手尝试。
  Future<NetworkResult<LanPairingHandshakeProgress>> _sendHandshakeAttempt(
    LanDiscoveredPeer device,
    String pin,
    String localAlias, {
    required bool isInitiator,
  }) async {
    final epoch = _peerPairingEpochs[device.deviceId] ?? 0;
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      return NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.invalidArgument,
          message: 'LAN pairing PIN format is invalid.',
          operation: NetworkOperation.sendHandshake,
          peerId: device.deviceId,
        ),
      );
    }
    final nonce = LanPairingCrypto.randomToken();
    final localFingerprint =
        (await securityService.getLocalCertificateFingerprint(
          currentDeviceId,
        )).toLowerCase();
    final localX25519PublicKey = await securityService
        .getStaticX25519PublicKeyBytes();
    final providedLocalNetworkIdentityPublicKey =
        await networkIdentityPublicKeyProvider?.call();
    if (providedLocalNetworkIdentityPublicKey == null ||
        providedLocalNetworkIdentityPublicKey.length != 32) {
      throw StateError('LAN network identity is unavailable.');
    }
    final localNetworkIdentityPublicKey = Uint8List.fromList(
      providedLocalNetworkIdentityPublicKey,
    );
    if (_closing ||
        _closed ||
        epoch != (_peerPairingEpochs[device.deviceId] ?? 0)) {
      return _cancelledPairing(device.deviceId);
    }
    final localInboundAccessToken = securityService.createPairingAccessToken();
    final clientContext = LanPairingCrypto.clientContext(
      LanPairingClientContextRequest(
        identity: LanPairingClientIdentity(
          senderDeviceId: currentDeviceId,
          targetDeviceId: device.deviceId,
          nonce: nonce,
          isInitiator: isInitiator,
        ),
        profile: LanPairingClientProfile(
          alias: localAlias,
          os: Platform.operatingSystem,
          port: activePort,
          senderCertFingerprint: localFingerprint,
        ),
        senderKeys: LanPairingSenderKeys(
          x25519PublicKey: localX25519PublicKey,
          networkIdentityPublicKey: localNetworkIdentityPublicKey,
          inboundAccessTokenHash: LanPairingCrypto.accessTokenHash(
            localInboundAccessToken,
          ),
        ),
      ),
    );
    final clientKeys = List<LanPairingEphemeralKeyPair>.generate(
      LanPairingCrypto.maxServerOffers,
      (slot) => LanPairingCrypto.generateClientKeyPair(
        pin: pin,
        clientContext: clientContext,
        slot: slot,
      ),
      growable: false,
    );
    final url = _lanEndpoint(device, '/api/lan/handshake');
    final challenge = await _beginPairingChallenge(
      _PairingChallengeRequest(
        device: device,
        epoch: epoch,
        nonce: nonce,
        clientContext: clientContext,
      ),
      _PairingChallengeMaterial(
        url: url,
        localAlias: localAlias,
        isInitiator: isInitiator,
        clientKeys: clientKeys,
      ),
      _PairingLocalIdentity(
        fingerprint: localFingerprint,
        x25519PublicKey: localX25519PublicKey,
        networkIdentityPublicKey: localNetworkIdentityPublicKey,
        inboundAccessToken: localInboundAccessToken,
      ),
    );
    final stopped = challenge.stopped;
    if (stopped != null) return stopped;
    return _confirmOutgoingPairing(
      _OutgoingPairingConfirmRequest(
        device: device,
        epoch: epoch,
        nonce: nonce,
        clientContext: clientContext,
      ),
      _OutgoingPairingConfirmMaterial(
        acceptedOffer: challenge.offer!,
        localInboundAccessToken: localInboundAccessToken,
        stopwatch: challenge.stopwatch,
        url: url,
      ),
    );
  }

  /// 发送 begin 并选出一个通过证明的服务端 offer。
  Future<_PairingChallengeResult> _beginPairingChallenge(
    _PairingChallengeRequest request,
    _PairingChallengeMaterial material,
    _PairingLocalIdentity identity,
  ) async {
    final device = request.device;
    final epoch = request.epoch;
    final nonce = request.nonce;
    final clientContext = request.clientContext;
    final url = material.url;
    final localAlias = material.localAlias;
    final isInitiator = material.isInitiator;
    final clientKeys = material.clientKeys;
    final localFingerprint = identity.fingerprint;
    final localX25519PublicKey = identity.x25519PublicKey;
    final localNetworkIdentityPublicKey = identity.networkIdentityPublicKey;
    final localInboundAccessToken = identity.inboundAccessToken;
    final encodedClientPublicValues = clientKeys
        .map((keys) => base64.encode(keys.publicValue))
        .toList(growable: false);
    final stopwatch = Stopwatch()..start();
    final beginClient = await _createHttpClient(
      expectedFingerprint: _nearbyPins[device],
      peerDeviceId: device.deviceId,
      allowUntrusted: true,
    );
    final transports = _pairingTransports.putIfAbsent(
      device.deviceId,
      () => {},
    );
    final transport = _PairingTransport()..client = beginClient;
    transports.add(transport);
    try {
      if (epoch != (_peerPairingEpochs[device.deviceId] ?? 0)) {
        return _PairingChallengeResult(
          stopped: _cancelledPairing(device.deviceId),
          stopwatch: stopwatch,
        );
      }
      final httpRequest = await transport.waitFor(
        beginClient.postUrl(url).timeout(const Duration(seconds: 4)),
      );
      httpRequest.followRedirects = false;
      httpRequest.headers.contentType = ContentType.json;
      httpRequest.write(
        jsonEncode({
          'protocolVersion': LanPairingCrypto.protocolVersion,
          'phase': 'begin',
          'deviceId': currentDeviceId,
          'targetDeviceId': device.deviceId,
          'alias': localAlias,
          'os': Platform.operatingSystem,
          'port': activePort,
          'isInitiator': isInitiator,
          'nonce': nonce,
          'certFingerprint': localFingerprint,
          'x25519PubKey': base64UrlEncode(localX25519PublicKey),
          'networkIdentityPubKey': base64UrlEncode(
            localNetworkIdentityPublicKey,
          ),
          'inboundAccessTokenHash': LanPairingCrypto.accessTokenHash(
            localInboundAccessToken,
          ),
          'clientPublicValues': encodedClientPublicValues,
        }),
      );
      final response = await transport.waitFor(
        httpRequest.close().timeout(const Duration(seconds: 4)),
      );
      final json = await transport.waitFor(readBoundedJsonResponse(response));
      if (response.statusCode != HttpStatus.ok) {
        throw lanHttpException(
          response: LanHttpErrorResponse(
            statusCode: response.statusCode,
            body: json,
            peerId: device.deviceId,
            fallbackMessage: 'LAN pairing challenge was rejected.',
          ),
          operation: NetworkOperation.sendHandshake,
        );
      }
      if (json['protocolVersion'] != LanPairingCrypto.protocolVersion) {
        throw LanNetworkException(
          'LAN pairing challenge protocol is invalid.',
          code: NetworkErrorCode.invalidArgument,
          operation: NetworkOperation.sendHandshake,
          peerId: device.deviceId,
          statusCode: response.statusCode,
        );
      }
      final serverFingerprint = json['certFingerprint'];
      final encodedServerX25519Key = json['x25519PubKey'];
      final encodedServerNetworkIdentityKey = json['networkIdentityPubKey'];
      final validForMs = json['validForMs'];
      final offers = json['offers'];
      _rejectInvalidPairingChallenge(
        _PairingChallengeWire(
          serverFingerprint: serverFingerprint,
          encodedServerX25519Key: encodedServerX25519Key,
          encodedServerNetworkIdentityKey: encodedServerNetworkIdentityKey,
          validForMs: validForMs,
        ),
        offers,
        stopwatch.elapsedMilliseconds,
      );
      final normalizedFingerprint = (serverFingerprint as String).toLowerCase();
      final serverX25519PublicKey = LanPairingCrypto.decodePublicKey(
        encodedServerX25519Key as String,
        'server X25519 public key',
      );
      final serverNetworkIdentityPublicKey = LanPairingCrypto.decodePublicKey(
        encodedServerNetworkIdentityKey as String,
        'server network identity public key',
      );
      final advertisedFingerprint =
          (await securityService.getPeerCertificateFingerprint(
            device.deviceId,
          ))?.toLowerCase();
      if (advertisedFingerprint != null &&
          advertisedFingerprint.isNotEmpty &&
          advertisedFingerprint != normalizedFingerprint) {
        throw const FormatException('LAN pairing certificate changed');
      }
      final challengeOffers = offers as List<dynamic>;
      _AcceptedPairingOffer? selected;
      for (final rawOffer in challengeOffers) {
        if (rawOffer is! Map<String, dynamic>) continue;
        final candidate = await _acceptPairingOffer(
          rawOffer,
          _LanPairingOfferContext(
            local: _LanPairingOfferLocal(
              clientKeys: clientKeys,
              clientContext: clientContext,
            ),
            server: _LanPairingOfferServer(
              certificateFingerprint: normalizedFingerprint,
              x25519PublicKey: serverX25519PublicKey,
              networkIdentityPublicKey: serverNetworkIdentityPublicKey,
            ),
          ),
        );
        if (candidate != null) {
          selected = candidate;
          break;
        }
      }
      if (selected == null) {
        return _PairingChallengeResult(
          stopped: NetworkFailure(
            NetworkError(
              code: NetworkErrorCode.authenticationFailed,
              message: 'LAN pairing authentication failed.',
              operation: NetworkOperation.sendHandshake,
              peerId: device.deviceId,
            ),
          ),
          stopwatch: stopwatch,
        );
      }
      return _PairingChallengeResult(offer: selected, stopwatch: stopwatch);
    } finally {
      beginClient.close(force: true);
      transports.remove(transport);
    }
  }
}
