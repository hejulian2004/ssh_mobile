part of 'network_service.dart';

/// Peer 命令适配器：只负责 peer registration 与连接状态终态等待。
final class _NetworkPeerAdapter {
  _NetworkPeerAdapter({
    required this.codec,
    required this.commands,
    required this.eventHub,
    required this.projection,
    this.traceRegistry,
  });

  final NetworkProtocolV2Codec codec;
  final _NetworkCommandCoordinator commands;
  final _NetworkEventHub eventHub;
  final _NetworkStateProjection projection;
  final TelemetryTraceRegistry? traceRegistry;

  Future<NetworkResult<void>> upsertPeer(PeerConfig peer) => commands.submit(
    codec.upsertPeerCommand(commandId: const Uuid().v4(), peer: peer),
    operation: NetworkOperation.upsertPeer,
  );

  Future<NetworkResult<void>> removePeer(String peerId) {
    commands.ensureUsable();
    if (peerId.trim().isEmpty) {
      return Future.value(
        _networkFailure(
          const NetworkError(
            code: NetworkErrorCode.invalidArgument,
            message: 'peer_id is required',
            operation: NetworkOperation.removePeer,
          ),
        ),
      );
    }
    return commands.submit(
      codec.removePeerCommand(commandId: const Uuid().v4(), peerId: peerId),
      operation: NetworkOperation.removePeer,
    );
  }

  Future<NetworkResult<void>> connect(
    String peerId, {
    required CommunicationClass communicationClass,
  }) async {
    commands.ensureUsable();
    if (peerId.trim().isEmpty) return _invalidPeerConnect();
    final routed = _resultIfPeerAlreadyRouted(peerId);
    if (routed != null) return routed;

    final wait = _PeerConnectWait();
    final command = _PeerConnectCommand(
      peerId: peerId,
      traceId: _peerTraceId(peerId),
      wait: wait,
      subscription: eventHub.stream
          .where((event) => _isTerminalPeerState(event, peerId))
          .cast<PeerStateChanged>()
          .listen(wait.completeIfPending),
    );
    final result = await commands.submit(
      codec.connectPeerCommand(
        commandId: const Uuid().v4(),
        peerId: peerId,
        communicationClass: communicationClass,
      ),
      operation: NetworkOperation.connect,
      timeout: const Duration(seconds: 12),
      peerId: peerId,
    );
    if (result is NetworkFailure<void>) {
      return _failedConnectCommand(command, result);
    }
    return _awaitPeerConnect(command);
  }

  NetworkResult<void> _invalidPeerConnect() {
    return _networkFailure(
      const NetworkError(
        code: NetworkErrorCode.invalidArgument,
        message: 'peer_id is required',
        operation: NetworkOperation.connect,
      ),
    );
  }

  NetworkResult<void>? _resultIfPeerAlreadyRouted(String peerId) {
    if (!projection.hasRoute(peerId)) return null;
    final traceId = _peerTraceId(peerId);
    if (traceId != null) {
      traceRegistry?.completePeer(peerId, traceId: traceId);
    }
    return const NetworkSuccess<void>(null);
  }

  String? _peerTraceId(String peerId) => traceRegistry?.traceForPeer(peerId);

  bool _isTerminalPeerState(NetworkEvent event, String peerId) {
    return event is PeerStateChanged &&
        event.peerId == peerId &&
        (event.state == PeerConnectionState.connected ||
            event.state == PeerConnectionState.failed ||
            event.state == PeerConnectionState.disconnected);
  }

  Future<NetworkResult<void>> _failedConnectCommand(
    _PeerConnectCommand command,
    NetworkFailure<void> result,
  ) async {
    // Native may publish the terminal peer failure immediately before the
    // command rejection. Preserve that typed authentication/route error;
    // otherwise the command layer's generic rejection hides the reason the
    // user needs to fix pairing.
    final terminalEvent = await _peerTerminalEvent(
      command,
      const Duration(milliseconds: 250),
    );
    await command.subscription.cancel();
    traceRegistry?.releasePeerTrace(
      peerId: command.peerId,
      traceId: command.traceId,
    );
    final terminalError = terminalEvent?.error;
    if (terminalError != null) return _networkFailure(terminalError);
    return result;
  }

  Future<PeerStateChanged?> _peerTerminalEvent(
    _PeerConnectCommand command,
    Duration timeout,
  ) async {
    try {
      return await command.wait.terminal.future.timeout(timeout);
    } on TimeoutException {
      // No terminal peer event: retain the command-level failure below.
      return null;
    }
  }

  Future<NetworkResult<void>> _awaitPeerConnect(
    _PeerConnectCommand command,
  ) async {
    final wait = command.wait;
    try {
      final event = await wait.terminal.future.timeout(
        const Duration(seconds: 12),
      );
      wait.remember(event);
      if (event.state == PeerConnectionState.connected) {
        return const NetworkSuccess<void>(null);
      }
      return _networkFailure(
        event.error ??
            NetworkError(
              code: NetworkErrorCode.noRoute,
              message: 'peer connection failed',
              operation: NetworkOperation.connect,
              peerId: command.peerId,
            ),
      );
    } on TimeoutException {
      return _networkFailure(
        NetworkError(
          code: NetworkErrorCode.timeout,
          message: 'peer connection state timed out',
          operation: NetworkOperation.connect,
          peerId: command.peerId,
        ),
      );
    } finally {
      await _finishPeerConnectTrace(command);
    }
  }

  Future<void> _finishPeerConnectTrace(_PeerConnectCommand command) async {
    await command.subscription.cancel();
    final traceId = command.traceId;
    final terminalEvent = command.wait.terminalEvent;
    if (traceId != null &&
        terminalEvent?.state == PeerConnectionState.connected) {
      // The bridge also observes this event, but it must not be the only
      // cleanup path: tests or another consumer may use the facade without
      // installing telemetry. The exact trace guard preserves a newer
      // same-peer operation.
      traceRegistry?.completePeer(command.peerId, traceId: traceId);
    } else if (traceId != null && !command.wait.terminalObserved) {
      traceRegistry?.releasePeerTrace(peerId: command.peerId, traceId: traceId);
    }
  }

  Future<NetworkResult<void>> disconnect(String peerId) {
    commands.ensureUsable();
    if (peerId.trim().isEmpty) {
      return Future.value(
        _networkFailure(
          const NetworkError(
            code: NetworkErrorCode.invalidArgument,
            message: 'peer_id is required',
            operation: NetworkOperation.disconnect,
          ),
        ),
      );
    }
    return commands.submit(
      codec.disconnectPeerCommand(commandId: const Uuid().v4(), peerId: peerId),
      operation: NetworkOperation.disconnect,
    );
  }
}

final class _PeerConnectWait {
  final Completer<PeerStateChanged> terminal = Completer<PeerStateChanged>();
  PeerStateChanged? terminalEvent;
  var terminalObserved = false;

  void completeIfPending(PeerStateChanged event) {
    if (!terminal.isCompleted) terminal.complete(event);
  }

  void remember(PeerStateChanged event) {
    terminalEvent = event;
    terminalObserved = true;
  }
}

final class _PeerConnectCommand {
  const _PeerConnectCommand({
    required this.peerId,
    required this.traceId,
    required this.wait,
    required this.subscription,
  });

  final String peerId;
  final String? traceId;
  final _PeerConnectWait wait;
  final StreamSubscription<PeerStateChanged> subscription;
}
