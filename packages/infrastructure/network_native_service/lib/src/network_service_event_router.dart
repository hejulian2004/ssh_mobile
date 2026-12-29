// NetworkService 原生帧事件路由器 part。

part of 'network_service.dart';

/// Native frame 路由端口：把命令结果交给 coordinator，把业务事件交给
/// projection 与公开 event hub。
final class _NetworkEventRouter {
  _NetworkEventRouter({
    required NetworkCommandGateway gateway,
    required this.commands,
    required this.projection,
    required this.eventHub,
  }) {
    _nativeSubscription = gateway.events.listen(_handleNativeEvent);
  }

  final _NetworkCommandCoordinator commands;
  final _NetworkStateProjection projection;
  final _NetworkEventHub eventHub;
  late final StreamSubscription<Uint8List> _nativeSubscription;

  /// 解析单个原生帧：消费命令响应，否则更新投影并补发 Relay 断连事件。
  void _handleNativeEvent(Uint8List bytes) {
    try {
      final frame = commands.handleNativeFrame(bytes);
      if (frame == null) return;
      final event = frame.event;
      if (event == null) return;
      final update = projection.apply(event);
      eventHub.add(event);
      for (final peerId in update.invalidatedRelayPeers) {
        eventHub.add(
          PeerStateChanged(
            eventId:
                '$peerId/relay-disconnected/${event.timestamp.millisecondsSinceEpoch}',
            timestamp: event.timestamp,
            peerId: peerId,
            state: PeerConnectionState.disconnected,
            routeType: NetworkRouteType.unspecified,
            error: update.relayError,
          ),
        );
      }
    } on FormatException {
      // 格式错误的原生帧在事件边界被忽略。待完成调用只能由原生命令结果完成。
    }
  }

  /// 取消底层 gateway 事件订阅。
  Future<void> close() => _nativeSubscription.cancel();
}
