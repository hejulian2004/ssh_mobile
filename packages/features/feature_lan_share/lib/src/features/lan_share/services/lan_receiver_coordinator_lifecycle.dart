part of 'lan_receiver_coordinator.dart';

/// Receiver initialization, activation, and release ownership.
extension LanReceiverCoordinatorLifecycle on LanReceiverCoordinator {
  /// 初始化接收器资源一次，并让并发调用方共享同一个 Future。
  Future<void> ensureInitialized() {
    if (_disposed) {
      return Future<void>.error(
        StateError('LAN receiver coordinator is disposed.'),
      );
    }
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _doInit();
  }

  /// 激活监听、广播和可选的原生网络数据面。
  Future<void> activateReceiver() {
    if (_disposed) {
      return Future<void>.error(
        StateError('LAN receiver coordinator is disposed.'),
      );
    }
    return _activationFuture ??= _activateReceiver();
  }

  Future<void> _activateReceiver() async {
    try {
      await ensureInitialized();
      if (_receiverActive) return;
      await _startReceiverRuntime();
      final vm = await ensureViewModel();
      await vm.initialize();
      unawaited(vm.startNearby());
      _receiverActive = true;
      _notifyListeners();
    } finally {
      _activationFuture = null;
    }
  }

  /// 停止 Feature listener/discovery 活动但保留 App-owned network runtime。
  Future<void> deactivateReceiver() async {
    await nearby?.stop();
    await nearby?.network?.stop();
    if (!_receiverActive) return;
    await _viewModel?.shutdown();
    await _transferService?.stopListening();
    await _discoveryService?.stopAdvertising();
    await _detachBorrowedNetworkFacade();
    _receiverActive = false;
    _notifyListeners();
  }

  /// 创建或返回功能范围的 ViewModel。
  Future<LanShareViewModel> ensureViewModel() {
    if (_disposed) {
      return Future<LanShareViewModel>.error(
        StateError('LAN receiver coordinator is disposed.'),
      );
    }
    final existing = _viewModel;
    if (existing != null) return Future<LanShareViewModel>.value(existing);
    return _viewModelFuture ??= _createViewModel();
  }

  /// 使用共享接收器依赖构建 ViewModel。
  Future<LanShareViewModel> _createViewModel() async {
    LanShareViewModel? viewModel;
    try {
      await ensureInitialized();
      viewModel = LanShareViewModel(
        discoveryService: _discoveryService!,
        securityService: _securityService!,
        storageService: _lanStorageService!,
        transferService: _transferService!,
        nativeTransferCoordinator: _nativeTransferCoordinator,
        historyDao: historyRepository.dao,
        pairingMetadataDao: historyRepository.database.lanPairingMetadataDao,
        appSettings: appSettings,
        dataProtection: dataProtection,
        logger: logger,
        ownsRuntime: false,
        pairingRequestPublisher: publishPairingRequest,
      );
      if (nearby case final owner?) viewModel.bindNearby(owner);
      if (_receiverActive) await viewModel.initialize();
      if (_disposed) {
        throw StateError('LAN receiver coordinator is disposed.');
      }
      for (final request in _latestPairingRequests.values) {
        if (!request.isExpired && request.peer.discovery != null) {
          viewModel.registerDiscoveredPeer(request.peer.discovery!);
        }
      }
      _viewModel = viewModel;
      _notifyListeners();
      return viewModel;
    } catch (_) {
      viewModel?.dispose();
      _viewModelFuture = null;
      rethrow;
    }
  }

  /// 创建服务并准备一次性身份、事件订阅和历史依赖。
  Future<void> _doInit() async {
    LanDiscoveryService? discovery;
    LanTransferService? transfer;
    LanRelayCoordinator? relay;
    try {
      await appSettings.ensureLanIdentity();
      final deviceId = appSettings.lanDeviceId;
      final deviceAlias = appSettings.lanDeviceAlias;
      discovery =
          discoveryServiceOverride ??
          (LanDiscoveryService(
              currentDeviceId: deviceId,
              currentDeviceAlias: deviceAlias,
              localAddressSelectionPort: localAddressSelectionPort,
              discoveryBridge: discoveryBridge,
            )
            ..shareAddressAllowed = (address) =>
                _shareAddressAllowed(appSettings, address));
      // Network identity belongs to App Scope and is needed by LAN security
      // even when this Feature's listener/runtime activation is disabled.
      // `initializeNetwork` only gates native capability/listener borrowing.
      final identity = await networkIdentity.loadOrCreate();
      final security = LanSecurityService(
        appOwnedX25519PrivateSeed: identity.x25519PrivateSeed,
        peerTrustStore: peerTrustStore,
      );
      final lanStorage =
          storageServiceOverride ?? LanStorageService(logger: logger);
      await ensureRelayEnrollment();
      if (_disposed) throw StateError('LAN receiver coordinator is disposed.');
      final relayEnrollmentService = _enrollmentService!;
      relay = LanRelayCoordinator(
        appSettings: appSettings,
        logger: logger,
        enrollmentService: relayEnrollmentService,
        capability: _LanRelayCapabilityAdapter(networkRuntime),
        onChanged: _notifyIfActive,
      );
      transfer =
          transferServiceOverride ??
          (LanTransferService(
              currentDeviceId: deviceId,
              securityService: security,
              storageService: lanStorage,
              networkIdentityPublicKeyProvider: () async => identity.publicKey,
              nativeTransferPortProvider: () => networkRuntime.boundLocalPort,
              onPairingCommitted: _registerNewlyPairedPeer,
              discoveryBridge: discoveryBridge,
            )
            ..onInputLayout = (peer, layout) async {
              return !_disposed &&
                  await onInputLayout?.call(peer, layout) == true;
            }
            ..onReadLocalInputDisplay = (peer) async {
              return _disposed
                  ? null
                  : await onReadLocalInputDisplay?.call(peer);
            }
            ..onInputWallpaper = (peer, bytes) async {
              return !_disposed &&
                  await onInputWallpaper?.call(peer, bytes) == true;
            }
            ..onReadLocalInputWallpaper = (peer) async {
              return _disposed
                  ? null
                  : await onReadLocalInputWallpaper?.call(peer);
            }
            ..onInputEdgePreview = (peer, preview) async {
              return !_disposed &&
                  await onInputEdgePreview?.call(peer, preview) == true;
            }
            ..shareAddressAllowed = (address) =>
                _shareAddressAllowed(appSettings, address));
      if (nearby != null) transfer.nearbyNonce = () => nearby?.activeNonce;
      final configuredTransfer = transfer;
      configuredTransfer.onPairingCommitted ??= _registerNewlyPairedPeer;
      transfer = configuredTransfer;

      _discoveryService = discovery;
      _securityService = security;
      _lanStorageService = lanStorage;
      _transferService = transfer;
      _relayCoordinator = relay;
      _listenToTransferEvents(transfer, discovery);
      if (security.activePin == null) security.generate6DigitPin();

      _initialized = true;
      final startReceiver = initializeNetwork && startReceiverOnInitialization;
      if (startReceiver) await _startReceiverRuntime();
      _receiverActive = startReceiver;
      _notifyListeners();
      if (startReceiver) relay.connectConfiguredInBackground();
    } catch (_) {
      await _cancelReceiverSubscriptions();
      await discovery?.close();
      await transfer?.close();
      await _detachBorrowedNetworkFacade();
      await relay?.close();
      _discoveryService = null;
      _securityService = null;
      _lanStorageService = null;
      _transferService = null;
      _relayCoordinator = null;
      _initialized = false;
      _initFuture = null;
      rethrow;
    }
  }

  /// 启动 HTTPS/mDNS 和按需原生网络能力。
  Future<void> _startReceiverRuntime() async {
    if (!initializeNetwork) return;
    final transfer = _transferService;
    final discovery = _discoveryService;
    if (transfer == null || discovery == null) return;

    // The App Scope has already configured the shared native runtime. Borrow
    // its facade and restore the complete trust snapshot before starting the
    // HTTPS listener: once the control listener can accept trusted traffic,
    // the corresponding native peers must already be registered. The native
    // endpoint is independent of the HTTPS listener's bound port, so a
    // control-listener failure must not suppress inbound trust restoration.
    final nativePort = await _borrowNativePort(transfer, discovery);
    final boundPort = await _bindTransferListener(transfer);
    await _advertiseListener(
      discovery: discovery,
      boundPort: boundPort,
      nativePort: nativePort,
    );
  }

  Future<int?> _borrowNativePort(
    LanTransferService transfer,
    LanDiscoveryService discovery,
  ) async {
    if (_networkFacade != null) return networkRuntime.boundLocalPort;
    final storage = _lanStorageService;
    if (storage == null) return null;
    try {
      await networkRuntime.ensureRuntime();
      final facade = await networkAccess.borrowFacade();
      if (facade == null) return null;
      return await _attachNativeFacade(transfer, discovery, storage, facade);
    } on Object catch (error, stackTrace) {
      logger.warning(
        'Native network runtime initialization failed',
        details: '$error\n$stackTrace',
      );
      await _detachBorrowedNetworkFacade();
      return null;
    }
  }

  Future<int?> _attachNativeFacade(
    LanTransferService transfer,
    LanDiscoveryService discovery,
    LanStorageService storage,
    NetworkFacade facade,
  ) async {
    _networkFacade = facade;
    peerRegistry.attachFacade(facade);
    await peerRegistry.restoreAll();
    _nativeTransferCoordinator = LanNativeTransferCoordinator(
      transferService: transfer,
      networkFacade: facade,
      policyPort: peerRegistry,
      storageService: storage,
    )..allowedNetworks = () => appSettings.allowedNetworks;
    await _bindNativeOfferStream(_nativeTransferCoordinator!);
    final discoveredPeers = discovery.currentDiscoveredPeers;
    if (discoveredPeers.isNotEmpty) {
      await peerRegistry.syncDiscoveredEndpoints(discoveredPeers);
    }
    await _relayCoordinator?.attachFacade(facade);
    _relayCoordinator?.connectConfiguredInBackground();
    return networkRuntime.boundLocalPort;
  }

  Future<int?> _bindTransferListener(LanTransferService transfer) async {
    if (!transfer.isListening) {
      final listenerResult = await transfer.startListening();
      if (listenerResult is NetworkFailure<int>) {
        logger.warning(
          'LAN listener failed',
          details: listenerResult.error.toString(),
        );
        return null;
      }
      return (listenerResult as NetworkSuccess<int>).data;
    }
    return transfer.activePort;
  }

  Future<void> _advertiseListener({
    required LanDiscoveryService discovery,
    required int? boundPort,
    required int? nativePort,
  }) async {
    if (boundPort != null && nativePort == null) {
      final advertisingResult = await discovery.startAdvertising(
        port: boundPort,
      );
      if (advertisingResult is NetworkFailure<void>) {
        logger.warning(
          'LAN advertising failed',
          details: advertisingResult.error.toString(),
        );
      }
    }
    if (boundPort != null && nativePort != null) {
      final nativeAdvertisingResult = await discovery.startAdvertising(
        port: boundPort,
        nativePort: nativePort,
      );
      if (nativeAdvertisingResult is NetworkFailure<void>) {
        logger.warning(
          'LAN native endpoint advertising failed',
          details: nativeAdvertisingResult.error.toString(),
        );
      }
    }
  }

  /// 异步关闭所有由 Coordinator 使用的网络、传输、订阅和 ViewModel。
  Future<void> close() => _closeFuture ??= _closeResources();

  Future<void> _closeResources() async {
    if (_disposed) return;
    _disposed = true;
    Object? firstError;
    StackTrace? firstStackTrace;

    Future<void> attempt(FutureOr<void> Function() action) async {
      try {
        await action();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    final viewModel = _viewModel;
    final transferService = _transferService;
    final discoveryService = _discoveryService;
    final relayCoordinator = _relayCoordinator;
    await attempt(() => nearby?.stop());
    await attempt(() => viewModel?.shutdown());
    await attempt(() => viewModel?.dispose());
    _viewModel = null;
    await attempt(_cancelReceiverSubscriptions);
    await attempt(() => transferService?.stopListening());
    await attempt(() => discoveryService?.stopAdvertising());
    await attempt(_detachBorrowedNetworkFacade);
    await attempt(() => relayCoordinator?.close());
    _relayCoordinator = null;
    _enrollmentService = null;
    await attempt(
      () => discoveryService != null
          ? discoveryService.close()
          : discoveryBridge?.close(),
    );
    await attempt(() => transferService?.close());
    if (_ownsPeerTrustStore) {
      await attempt(peerTrustStore.dispose);
    }
    _transferService = null;
    _discoveryService = null;
    _securityService = null;
    _lanStorageService = null;
    _initialized = false;
    _receiverActive = false;
    await _closeEventStreams(attempt);
    _observedInputSharingEndpoints.clear();
    _receivedDragOffers.clear();
    _disposeNotifier();
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }

  /// Closes all coordinator broadcast stream controllers safely.
  Future<void> _closeEventStreams(
    Future<void> Function(FutureOr<void> Function()) attempt,
  ) async {
    final controllers = <StreamController<Object?>>[
      _pairingRequestController,
      _incomingTransferController,
      _incomingClipboardSyncController,
      _incomingCollaborationMediaController,
      _collaborationProgressController,
      _incomingDragOfferController,
      _inputSharingPeerDiscoveredController,
    ];
    for (final controller in controllers) {
      if (!controller.isClosed) {
        await attempt(controller.close);
      }
    }
  }
}

/// Re-reads the saved allowlist so a settings edit applies on the next lookup.
bool _shareAddressAllowed(LanShareSettingsPort settings, String address) {
  return settings.allowedNetworks.any(
    (network) => network.containsHost(address),
  );
}

/// 将 App Scope Runtime 端口收窄为 Relay Owner 可借用的单一能力。
final class _LanRelayCapabilityAdapter implements LanRelayCapabilityPort {
  const _LanRelayCapabilityAdapter(this._runtime);

  final LanShareNetworkRuntimePort _runtime;

  @override
  Future<void> ensureWebSocketRelay() => _runtime.ensureWebSocketRelay();
}
