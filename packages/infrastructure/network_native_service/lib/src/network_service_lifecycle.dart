// NetworkService 运行时启停与销毁生命周期端口 part。

part of 'network_service.dart';

/// [_NetworkRuntimeLifecycle] 依赖聚合。
typedef _RuntimeLifecycleDeps = ({
  NativeNetworkRuntime? ownedRuntime,
  NetworkProtocolV2Codec codec,
  _NetworkCommandCoordinator commands,
  _NetworkEventRouter eventRouter,
  _NetworkEventHub eventHub,
  _NetworkServiceState state,
});

/// Runtime 生命周期端口：唯一决定何时停止/释放 App-owned native runtime。
final class _NetworkRuntimeLifecycle {
  /// 基于依赖聚合创建运行时生命周期控制器。
  _NetworkRuntimeLifecycle(_RuntimeLifecycleDeps deps)
    : ownedRuntime = deps.ownedRuntime,
      codec = deps.codec,
      commands = deps.commands,
      eventRouter = deps.eventRouter,
      eventHub = deps.eventHub,
      state = deps.state;

  final NativeNetworkRuntime? ownedRuntime;
  final NetworkProtocolV2Codec codec;
  final _NetworkCommandCoordinator commands;
  final _NetworkEventRouter eventRouter;
  final _NetworkEventHub eventHub;
  final _NetworkServiceState state;

  /// 幂等下发运行时配置并等待启动确认；已配置直接成功，已停止返回取消。
  Future<NetworkResult<void>> start(NetworkRuntimeConfig config) async {
    state.ensureUsable();
    if (state.stopped) return _networkCancelled(NetworkOperation.start);
    if (state.configured) return const NetworkSuccess<void>(null);
    final result = await commands.submit(
      codec.configureRuntimeCommand(
        commandId: const Uuid().v4(),
        config: config,
      ),
      operation: NetworkOperation.start,
      timeout: const Duration(seconds: 15),
    );
    if (result is NetworkSuccess<void>) state.configured = true;
    return result;
  }

  /// 幂等停止服务：取消待处理命令，停止自有 runtime 并关闭事件流。
  Future<NetworkResult<void>> stop() async {
    state.ensureUsable();
    if (state.stopped) return const NetworkSuccess<void>(null);
    state.stopped = true;
    commands.cancelPending(operation: NetworkOperation.stop);
    final runtime = ownedRuntime;
    final status = runtime == null
        ? NativeOperationStatus.success
        : await runtime.stop();
    if (!status.isSuccess) {
      return _networkFailure(
        _networkNativeStatusError(status, operation: NetworkOperation.stop),
      );
    }
    await eventRouter.close();
    await eventHub.close();
    return const NetworkSuccess<void>(null);
  }

  /// 幂等释放订阅、自有 runtime 与事件流；不重复抛出已释放状态。
  Future<void> dispose() async {
    if (state.disposed) return;
    state.disposed = true;
    state.stopped = true;
    commands.cancelPending(operation: NetworkOperation.stop);
    await eventRouter.close();
    await ownedRuntime?.dispose();
    await eventHub.close();
  }
}
