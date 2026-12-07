import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Drives the fake clock while allowing real database and I/O work to finish.
Future<void> awaitWidgetShutdown(
  WidgetTester tester,
  Future<void> shutdown,
) async {
  var finished = false;
  final completion = shutdown.then<AsyncError?>(
    (_) {
      finished = true;
      return null;
    },
    onError: (Object error, StackTrace stack) {
      finished = true;
      return AsyncError(error, stack);
    },
  );

  for (var turn = 0; turn < 200 && !finished; turn++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (!finished) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
  }
  expect(finished, isTrue, reason: 'Owned resources must finish shutting down');
  final failure = await completion;
  if (failure != null) {
    Error.throwWithStackTrace(failure.error, failure.stackTrace);
  }
}
