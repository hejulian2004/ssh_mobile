import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/app_bootstrap.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/utils/startup_instrumentation.dart';

import '../../../../test/support/await_widget_shutdown.dart';
import 'support/app_runtime_test_support.dart';

class _TimingTestBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  Future<void> get waitUntilFirstFrameRasterized => Future<void>.value();
}

void main() {
  _TimingTestBinding();

  testWidgets('records startup phase timings through the bootstrap handoff', (
    tester,
  ) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    final previousDebugPrint = debugPrint;
    final probe = StartupInstrumentation.instance;
    final powerReady = Completer<bool>();
    final runtimeReady = Completer<AppRuntime>();
    RuntimeHarness? harness;
    AppRuntime? runtime;
    const powerChannel = MethodChannel('ssh_mobile/power');
    mockRuntimeConnectivityEvents(tester);
    const timingPrefix = 'startup_timings ';
    final printedTimings = <String>[];
    try {
      probe.reset();
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.runAsync(() async {
        harness = await newRuntimeHarness(disposeLogger: false);
        runtime = await harness!.createFuture;
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        powerChannel,
        (call) async {
          if (call.method == 'isIgnoringBatteryOptimizations') {
            return powerReady.future;
          }
          return null;
        },
      );
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null && message.startsWith(timingPrefix)) {
          printedTimings.add(message.substring(timingPrefix.length));
        }
      };
      Widget? shell;
      unawaited(
        AppBootstrap.run(
          runtimeFactory: () => runtimeReady.future,
          startApp: (app) => shell = app,
        ),
      );
      await tester.pumpWidget(shell!);
      await tester.pump();
      runtimeReady.complete(runtime!);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      powerReady.complete(false);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(
        find.byKey(const ValueKey<String>('app-bootstrap-loading')),
        findsNothing,
      );

      final timings = Map<String, int>.from(
        probe.snapshot()['timings_ms']! as Map,
      );
      expect(timings['main_start'], equals(0));
      expect(timings['run_app_start'], greaterThanOrEqualTo(0));
      expect(timings['core_ready'], greaterThanOrEqualTo(0));
      expect(timings['runtime_ready'], greaterThanOrEqualTo(0));
      expect(
        timings['home_ready']!,
        greaterThanOrEqualTo(timings['runtime_ready']!),
      );

      expect(printedTimings, hasLength(1));
      final reported =
          jsonDecode(printedTimings.single) as Map<String, dynamic>;
      expect(reported['runtime_ready'], isNotNull);
      expect(reported['home_ready'], isNotNull);
    } finally {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      if (!powerReady.isCompleted) powerReady.complete(false);
      await tester.pumpWidget(const SizedBox.shrink());
      if (runtime case final ownedRuntime?) {
        await awaitWidgetShutdown(tester, ownedRuntime.dispose());
      }
      await tester.runAsync(() async => harness?.close());
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        powerChannel,
        null,
      );
      debugDefaultTargetPlatformOverride = previousPlatform;
      debugPrint = previousDebugPrint;
    }
  });
}
