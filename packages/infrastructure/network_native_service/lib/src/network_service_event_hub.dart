// NetworkService 公开广播事件流枢纽 part。

part of 'network_service.dart';

/// 公开事件的唯一发布点；订阅者不拥有 native subscription。
final class _NetworkEventHub {
  final StreamController<NetworkEvent> _controller =
      StreamController<NetworkEvent>.broadcast();

  /// 公开的网络事件广播流。
  Stream<NetworkEvent> get stream => _controller.stream;

  /// 向未关闭的广播流发布一个事件。
  void add(NetworkEvent event) {
    if (!_controller.isClosed) _controller.add(event);
  }

  /// 幂等关闭公开事件广播流。
  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}
