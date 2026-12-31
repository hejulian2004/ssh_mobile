part of 'lan_receiver_coordinator.dart';

/// Stable event streams and ephemeral discovery observations.
extension LanReceiverCoordinatorObservation on LanReceiverCoordinator {
  /// 仅在 Coordinator 仍活跃时通知路由级观察者。
  void _notifyIfActive() {
    if (!_disposed && !_notifierDisposed) _notifyListeners();
  }

  /// 发布唯一 LAN 接收器收到的配对请求。
  Stream<LanPairingRequest> get pairingRequestStream =>
      _pairingRequestController.stream;

  /// Emits a peer ID when a peer newly appears or its advertised endpoint
  /// changes, allowing background input sharing to wake immediately.
  Stream<String> get inputSharingPeerDiscovered =>
      _inputSharingPeerDiscoveredController.stream;

  /// Sends a single lightweight UDP discovery probe while the receiver is active.
  Future<void> probeInputSharingPeers() async {
    if (_disposed || !_receiverActive) return;
    await _discoveryService?.probePeersOnce();
  }

  /// Probes LAN discovery once and waits briefly for a fresher `(ip, port)`
  /// endpoint for [peerId] when [previous] is missing or stale.
  Future<LanDiscoveredPeer?> _refreshPeerEndpoint(
    String peerId,
    LanDiscoveredPeer? previous,
  ) async {
    if (_disposed || !_receiverActive) return null;
    final wake = Completer<void>();
    final sub = inputSharingPeerDiscovered.listen((id) {
      if (id == peerId && !wake.isCompleted) wake.complete();
    });
    try {
      await probeInputSharingPeers();
      await wake.future.timeout(
        const Duration(milliseconds: 350),
        onTimeout: () {},
      );
    } finally {
      await sub.cancel();
    }
    if (_disposed) return null;
    final fresh = _discoveredPeerFor(peerId);
    if (fresh == null) return null;
    if (previous != null &&
        fresh.ip == previous.ip &&
        fresh.controlPort == previous.controlPort) {
      return null;
    }
    return fresh;
  }

  /// Sends one control-plane payload to [peerId], probing discovery and
  /// retrying once if the cached endpoint is missing or stale after a restart.
  Future<NetworkResult<T>> _sendResultWithEndpointRefresh<T>(
    String peerId,
    Future<NetworkResult<T>> Function(LanDiscoveredPeer peer) send,
  ) async {
    final initial = _discoveredPeerFor(peerId);
    if (initial != null) {
      final first = await send(initial);
      if (first is NetworkSuccess<T>) return first;
    }
    final refreshed = await _refreshPeerEndpoint(peerId, initial);
    if (refreshed == null || _disposed) {
      return NetworkFailure<T>(
        const NetworkError(
          code: NetworkErrorCode.noRoute,
          operation: NetworkOperation.sendMeta,
          message: 'Peer endpoint unavailable.',
        ),
      );
    }
    return send(refreshed);
  }

  /// Sends one void control-plane payload with automatic endpoint refresh.
  Future<bool> _sendWithEndpointRefresh(
    String peerId,
    Future<NetworkResult<void>> Function(LanDiscoveredPeer peer) send,
  ) async =>
      await _sendResultWithEndpointRefresh<void>(peerId, send)
          is NetworkSuccess<void>;

  /// Sends layout settings and ingests any peer physical display size echoed
  /// in the HTTP 200 reply (enabling convergence across one-way NAT).
  Future<bool> _sendInputLayoutWithReply(
    String peerId,
    String pairing,
    Map<String, int> layout,
  ) async {
    final transfer = _transferService;
    if (_disposed || transfer == null) return false;
    final key = await _securityService?.getPeerX25519PublicKey(peerId);
    final grant = await nativeTransferCoordinator?.inputSharingGrant(peerId);
    if (_disposed || key == null || grant?.pairing != pairing) return false;
    final result = await _sendResultWithEndpointRefresh<Map<String, dynamic>>(
      peerId,
      // Send layout using the latest discovered endpoint for this peer.
      (peer) =>
          transfer.sendInputLayout(peer, layout, recipientPubKeyBytes: key),
    );
    if (result is! NetworkSuccess<Map<String, dynamic>>) return false;
    final w = result.data['displayWidthMm'];
    final h = result.data['displayHeightMm'];
    if (w is int && h is int && !_disposed) {
      await onInputPeerDisplay?.call(peerId, w, h);
    }
    return true;
  }

  /// Sends a bounded E2E-encrypted wallpaper thumbnail to an authorized peer
  /// and ingests any peer wallpaper echoed in the HTTP 200 reply.
  Future<bool> sendInputWallpaper(
    String peerId,
    String pairing,
    Uint8List bytes,
  ) async {
    final transfer = _transferService;
    if (_disposed ||
        transfer == null ||
        bytes.isEmpty ||
        bytes.length > 65536) {
      return false;
    }
    final key = await _securityService?.getPeerX25519PublicKey(peerId);
    final grant = await nativeTransferCoordinator?.inputSharingGrant(peerId);
    if (_disposed || key == null || grant?.pairing != pairing) return false;
    final result = await _sendResultWithEndpointRefresh<Map<String, dynamic>>(
      peerId,
      // Send wallpaper thumbnail using the latest discovered endpoint.
      (peer) =>
          transfer.sendInputWallpaper(peer, bytes, recipientPubKeyBytes: key),
    );
    if (result is! NetworkSuccess<Map<String, dynamic>>) return false;
    final raw = result.data['image'];
    if (raw is String &&
        raw.isNotEmpty &&
        raw.length <= 96 * 1024 &&
        !_disposed) {
      try {
        final decoded = base64Decode(raw);
        if (decoded.isNotEmpty && decoded.length <= 65536) {
          await onInputWallpaper?.call(peerId, decoded);
        }
      } on FormatException {
        // Ignore malformed optional wallpaper echo.
      }
    }
    return true;
  }

  /// Sends an ephemeral E2E-encrypted edge alignment bar preview to [peerId].
  Future<bool> _sendInputEdgePreview(
    String peerId,
    Map<String, Object> preview,
  ) async {
    final transfer = _transferService;
    if (_disposed || transfer == null) return false;
    final key = await _securityService?.getPeerX25519PublicKey(peerId);
    if (_disposed || key == null) return false;
    final peer = _discoveredPeerFor(peerId);
    if (peer == null) return false;
    final result = await transfer.sendInputEdgePreview(
      peer,
      preview,
      recipientPubKeyBytes: key,
    );
    return result is NetworkSuccess<void>;
  }

  /// 返回 [sessionId] 对应的未过期配对请求。
  LanPairingRequest? pairingRequestForSession(String sessionId) {
    final request = _latestPairingRequests[sessionId];
    if (request == null || request.isExpired) return null;
    return request;
  }

  /// 发布并保留一个未过期配对请求。
  void publishPairingRequest(LanPairingRequest request) {
    if (_disposed || request.isExpired) return;
    _latestPairingRequests.removeWhere((_, value) => value.isExpired);
    _latestPairingRequests[request.sessionId] = request;
    _pairingRequestController.add(request);
  }

  /// 将发现到的传入对端转换为配对请求。
  void _publishIncomingPeer(LanDiscoveredPeer peer) {
    publishPairingRequest(
      LanPairingRequest(
        peer: LanPeerViewState(discovery: peer),
        sessionId: const Uuid().v4(),
        isIncoming: true,
        expiresAt: DateTime.now().add(const Duration(minutes: 1)),
      ),
    );
  }

  /// 创建服务并准备事件订阅；底层服务的创建归生命周期 part 所有。
  void _listenToTransferEvents(
    LanTransferService transfer,
    LanDiscoveryService discovery,
  ) {
    _pairingInviteSubscription = transfer.pairingInviteStream.listen(
      publishPairingRequest,
    );
    _announcedPeerSubscription = transfer.announcedPeerStream.listen(
      _publishIncomingPeer,
    );
    _clipboardSyncSubscription = transfer.incomingClipboardSyncStream.listen((
      event,
    ) {
      if (!_disposed && !_incomingClipboardSyncController.isClosed) {
        _incomingClipboardSyncController.add(event);
      }
    });
    _collaborationMediaSubscription = transfer.incomingCollaborationMediaStream
        .listen((event) {
          if (!_disposed && !_incomingCollaborationMediaController.isClosed) {
            _incomingCollaborationMediaController.add(event);
          }
        });
    _collaborationProgressSubscription = transfer
        .collaborationTransferProgressStream
        .listen((progress) {
          if (!_disposed && !_collaborationProgressController.isClosed) {
            _collaborationProgressController.add(progress);
          }
        });
    _dragOfferSubscription = transfer.incomingDragOfferStream.listen((offer) {
      if (_disposed || _incomingDragOfferController.isClosed) return;
      while (_receivedDragOffers.length >= 8) {
        _receivedDragOffers.remove(_receivedDragOffers.keys.first);
      }
      _receivedDragOffers[offer.offerId] = offer;
      _incomingDragOfferController.add(offer);
    });
    _discoveredPeersSubscription = discovery.discoveredPeersStream.listen(
      (peers) => unawaited(_syncDiscoveredEndpoints(peers)),
      onError: (Object error, StackTrace stackTrace) {
        logger.warning(
          'LAN discovery endpoint synchronization failed',
          details: '$error\n$stackTrace',
        );
      },
    );
  }

  Future<void> _syncDiscoveredEndpoints(
    Iterable<LanDiscoveredPeer> peers,
  ) async {
    try {
      await peerRegistry.syncDiscoveredEndpoints(peers);
    } on Object catch (error, stackTrace) {
      logger.warning(
        'LAN discovery endpoint synchronization failed',
        details: '$error\n$stackTrace',
      );
    }
    _publishDiscoveredInputPeers(peers);
  }

  /// Publishes peer IDs whose discovery endpoint newly appeared or changed.
  void _publishDiscoveredInputPeers(Iterable<LanDiscoveredPeer> peers) {
    if (_disposed || _inputSharingPeerDiscoveredController.isClosed) return;
    final seen = <String>{};
    for (final peer in peers) {
      if (peer.ip.trim().isEmpty) continue;
      seen.add(peer.deviceId);
      final sig =
          '${peer.ip}:${peer.controlPort}:${peer.advertisedNativePort ?? 0}';
      if (_observedInputSharingEndpoints[peer.deviceId] == sig) continue;
      _observedInputSharingEndpoints[peer.deviceId] = sig;
      _inputSharingPeerDiscoveredController.add(peer.deviceId);
    }
    _observedInputSharingEndpoints.removeWhere((id, _) => !seen.contains(id));
  }

  /// 配对完成后同步当前 native runtime 的完整信任注册。
  ///
  /// LanTransferService awaits this callback before publishing pairing
  /// success, so a caller cannot race native peer authentication with the
  /// trust-to-peer registration.
  Future<void> _registerNewlyPairedPeer(LanDiscoveredPeer peer) async {
    final facade = _networkFacade;
    if (facade == null || _disposed) return;
    try {
      if (_disposed || !identical(_networkFacade, facade)) return;
      final trust = await peerTrustStore.read(peer.deviceId);
      if (trust == null) return;
      final registerResult = await peerRegistry.reconcilePersistedTrust(trust);
      if (registerResult is NetworkFailure<void>) {
        logger.warning(
          'Native paired peer registration failed',
          details: registerResult.error.toString(),
        );
        return;
      }
      // The handshake event has no native port. Observing that incomplete
      // peer clears a direct endpoint the discovery record still advertises.
      final endpointPeer = _endpointPeerForPairing(peer);
      if (endpointPeer != null) {
        await peerRegistry.observeDiscoveredEndpoint(endpointPeer);
      }
    } on Object catch (error, stackTrace) {
      logger.warning(
        'Native paired peer synchronization failed',
        details: '$error\n$stackTrace',
      );
    }
  }

  /// 把每一代 Facade 的 offer 事件桥接到 Coordinator 稳定生命周期流。
  Future<void> _bindNativeOfferStream(
    LanNativeTransferCoordinator nativeTransfer,
  ) async {
    await _nativeOfferSubscription?.cancel();
    _nativeOfferSubscription = nativeTransfer.incomingOffers.listen(
      (offer) => unawaited(_publishTrustedIncomingOffer(offer)),
      onError: (Object error, StackTrace stackTrace) {
        logger.warning(
          'Native incoming transfer stream failed',
          details: '$error\n$stackTrace',
        );
      },
    );
  }

  Future<void> _publishTrustedIncomingOffer(IncomingTransferOffer offer) async {
    if (_disposed || _incomingTransferController.isClosed) return;
    final trust = await peerTrustStore.read(offer.peerId);
    if (trust == null ||
        !isIncomingRouteAuthorized(trust.authorization, offer.routeType)) {
      return;
    }
    if (!_disposed && !_incomingTransferController.isClosed) {
      _incomingTransferController.add(offer);
    }
  }

  /// 已有发现记录优先。没有 native 端口的事件不能拿来更新数据面。
  LanDiscoveredPeer? _endpointPeerForPairing(LanDiscoveredPeer event) {
    final peers = _discoveryService?.currentDiscoveredPeers;
    if (peers != null) {
      for (final candidate in peers) {
        if (candidate.deviceId != event.deviceId) continue;
        return _hasAdvertisedDirectEndpoint(candidate) ? candidate : null;
      }
    }
    return _hasAdvertisedDirectEndpoint(event) ? event : null;
  }

  /// 取消接收器持有的 LAN 事件订阅。
  Future<void> _cancelReceiverSubscriptions() async {
    await _pairingInviteSubscription?.cancel();
    _pairingInviteSubscription = null;
    await _announcedPeerSubscription?.cancel();
    _announcedPeerSubscription = null;
    await _clipboardSyncSubscription?.cancel();
    _clipboardSyncSubscription = null;
    await _collaborationMediaSubscription?.cancel();
    _collaborationMediaSubscription = null;
    await _collaborationProgressSubscription?.cancel();
    _collaborationProgressSubscription = null;
    await _dragOfferSubscription?.cancel();
    _dragOfferSubscription = null;
    await _discoveredPeersSubscription?.cancel();
    _discoveredPeersSubscription = null;
  }

  /// 撤销 Feature 对 App-owned Facade 的借用与订阅；不停止或释放共享 Runtime。
  Future<void> _detachBorrowedNetworkFacade() async {
    _networkFacade = null;
    peerRegistry.detachFacade();
    await _nativeOfferSubscription?.cancel();
    _nativeOfferSubscription = null;
    await _nativeTransferCoordinator?.dispose();
    _nativeTransferCoordinator = null;
    await _relayCoordinator?.detachFacade();
  }
}

bool _hasAdvertisedDirectEndpoint(LanDiscoveredPeer peer) {
  final port = peer.advertisedNativePort;
  return port != null &&
      port >= 1 &&
      port <= 65535 &&
      peer.ip.trim().isNotEmpty;
}
