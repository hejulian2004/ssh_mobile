// NetworkService 对端配置、连接等待与断开适配器 part。

part of 'network_service.dart';

/// [_NetworkPeerAdapter] 依赖聚合。
typedef _PeerAdapterDeps = ({
  NetworkProtocolV2Codec codec,
  _NetworkCommandCoordinator commands,
  _NetworkEventHub eventHub,
  _NetworkStateProjection projection,
  NetworkTracePort? traceRegistry,
});

/// Peer 命令适配器：只负责 peer registration 与连接状态终态等待。
final class _NetworkPeerAdapter {
  /// 基于依赖聚合创建对端命令适配器。
  _NetworkPeerAdapter(_PeerAdapterDeps deps)
    : codec = deps.codec,
      commands = deps.commands,
      eventHub = deps.eventHub,
      projection = deps.projection,
      traceRegistry = deps.traceRegistry;

  final NetworkProtocolV2Codec codec;
  final _NetworkCommandCoordinator commands;
  final _NetworkEventHub eventHub;
  final _NetworkStateProjection projection;
  final NetworkTracePort? traceRegistry;

  /// 下发对端配置新增或替换命令并等待确认。
  Future<NetworkResult<void>> upsertPeer(PeerConfig peer) => commands.submit(
    codec.upsertPeerCommand(commandId: const Uuid().v4(), peer: peer),
    operation: NetworkOperation.upsertPeer,
  );

  /// 校验 `peerId` 非空后下发删除对端命令。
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

  /// 发起对端连接并等待终态事件；若已有活跃路由则直接完成追踪并返回成功。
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

  /// 构造空 `peerId` 连接请求的 invalidArgument 失败结果。
  NetworkResult<void> _invalidPeerConnect() {
    return _networkFailure(
      const NetworkError(
        code: NetworkErrorCode.invalidArgument,
        message: 'peer_id is required',
        operation: NetworkOperation.connect,
      ),
    );
  }

  /// 对端已有路由时提前完结 trace 并返回成功，避免重复建连。
  NetworkResult<void>? _resultIfPeerAlreadyRouted(String peerId) {
    if (!projection.hasRoute(peerId)) return null;
    final traceId = _peerTraceId(peerId);
    if (traceId != null) {
      traceRegistry?.completePeer(peerId, traceId: traceId);
    }
    return const NetworkSuccess<void>(null);
  }

  /// 查询当前绑定在 [peerId] 上的追踪标识（如未注入 trace 端口则返回 `null`）。
  String? _peerTraceId(String peerId) => traceRegistry?.traceForPeer(peerId);

  /// 判断事件是否为目标对端的连接终态（connected、failed 或 disconnected）。
  bool _isTerminalPeerState(NetworkEvent event, String peerId) {
    return event is PeerStateChanged &&
        event.peerId == peerId &&
        (event.state == PeerConnectionState.connected ||
            event.state == PeerConnectionState.failed ||
            event.state == PeerConnectionState.disconnected);
  }

  /// 命令被拒绝时短时等待先到的终态事件，优先保留更具体的错误原因。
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

  /// 在 [timeout] 内等待对端终态事件；超时返回 `null`。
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

  /// 等待连接命令受理后的终态事件，并在结束时清理订阅与 trace。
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

  /// 取消连接终态订阅，并按是否观测到终态完结或释放 trace。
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

  /// 校验 `peerId` 非空后下发对端断开命令。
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

  /// 仅在尚未完成时写入首个观测到的终态事件。
  void completeIfPending(PeerStateChanged event) {
    if (!terminal.isCompleted) terminal.complete(event);
  }

  /// 记录终态事件并标记已观测到终态，供 trace 清理分支判断。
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
