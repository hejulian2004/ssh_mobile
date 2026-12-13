// 单次异步操作的取消范围，调用方持有控制权，资源所有者注册清理动作。
import 'dart:async';

/// 沿当前异步调用链传递取消信号，不修改共享服务或其他并发任务。
final class OperationCancellation {
  static final _key = Object();
  final _cancelled = Completer<void>();
  final _callbacks = <void Function()>[];
  bool _started = false;
  bool _finished = false;

  /// 只在受控任务及其尚未结束的异步分支中可见。
  static OperationCancellation? get current {
    final scope = Zone.current[_key] as OperationCancellation?;
    return scope?._finished == true && !scope!.isCancelled ? null : scope;
  }

  /// 已取消的操作不得再发布数据或接管资源。
  bool get isCancelled => _cancelled.isCompleted;

  /// 后到的资源也必须立即释放。
  void onCancel(void Function() cleanup) {
    if (isCancelled) {
      cleanup();
    } else if (!_finished) {
      _callbacks.add(cleanup);
    }
  }

  /// 取消不等待网络返回，重复触发无副作用。
  void cancel() {
    if (_finished || isCancelled) return;
    _cancelled.complete();
    for (final callback in _callbacks) {
      Zone.current.runGuarded(callback);
    }
    _callbacks.clear();
  }

  /// 正常结束后解除取消绑定。取消返回空值，仍消费底层的迟到错误。
  Future<T?> run<T>(Future<T> Function() work) async {
    if (_started) throw StateError('A cancellation scope is single-use');
    _started = true;
    if (isCancelled) return null;
    try {
      final task = runZoned(
        () => Future<T>.sync(work),
        zoneValues: {_key: this},
      );
      final result = await Future.any<T?>([
        task,
        _cancelled.future.then<T?>((_) => null),
      ]);
      return isCancelled ? null : result;
    } finally {
      _finished = true;
      _callbacks.clear();
    }
  }
}
