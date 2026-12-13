// 验证单次任务取消的隔离、资源清理与迟到错误处理。
import 'dart:async';
import 'package:app_core/app_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 取消一个任务不能终止兄弟任务或已移交的资源。
void main() {
  test('cancellation wakes waiters and releases only this attempt', () async {
    final a = OperationCancellation();
    final b = OperationCancellation();
    final gate = Completer<int>();
    var releases = 0;
    final pending = a.run(() {
      expect(OperationCancellation.current, same(a));
      a.onCancel(() => releases++);
      return gate.future;
    });
    expect(OperationCancellation.current, isNull);
    expect(
      await b.run(() async {
        b.onCancel(() => releases++);
        a.cancel();
        return 3;
      }),
      3,
    );
    a.cancel();
    b.cancel();
    expect(await pending, isNull);
    expect(releases, 1);
    a.onCancel(() => releases++);
    expect(releases, 2);
    gate.completeError(StateError('late'));
    await Future<void>.delayed(Duration.zero);
  });

  test(
    'pre-cancelled work never starts and completed scopes cannot restart',
    () async {
      final token = OperationCancellation()..cancel();
      expect(await token.run<int>(() async => 1), isNull);
      final done = OperationCancellation();
      await expectLater(
        done.run<int>(() async => throw StateError('failure')),
        throwsStateError,
      );
      await expectLater(done.run<int>(() async => 2), throwsStateError);
    },
  );
}
