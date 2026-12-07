import 'dart:async';

import '../../../../test/support/widget_leak_tracking.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  enableWidgetLeakTrackingWithUpstreamExceptions();
  await testMain();
}
