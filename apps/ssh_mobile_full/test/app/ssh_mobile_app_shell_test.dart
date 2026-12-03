// SshMobileApp shell widget coverage.
//
// Pumping the real app shell initializes the Material/Shad theme catalogs and
// the route aggregation in lib/app/ssh_mobile_app*.dart. Theme switching and
// app lifecycle transitions exercise the shell state that ordinary feature
// widget tests never reach.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/ssh_mobile_app.dart';

import 'support/app_runtime_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RuntimeHarness harness;
  late AppRuntime runtime;

  setUp(() async {
    harness = await newRuntimeHarness(
      disposeLogger: false,
      // These tests exercise the shell and lifecycle observer, not native
      // transport startup. Keep the widget process isolated from the native
      // runtime; the normal initialization barrier is still started so the
      // shell's post-frame services do not race Runtime teardown.
      networkRuntime: FakeNetworkRuntime(),
    );
    runtime = await harness.createFuture;
  });

  tearDown(() async {
    await harness.close();
  });

  Future<void> withWindowsPlatform(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(SshMobileApp(runtime: runtime));
    await tester.pump();
  }

  Future<void> disposeTree(WidgetTester tester) async {
    // Drive the fake clock past every timer the shell scheduled (the startup
    // page's battery-exemption guard) before unmounting, then hand the teardown
    // graph one more frame. tearDown runs outside the fake-async zone, so a
    // teardown step still waiting on a timer would never run and
    // RuntimeHarness.close() would block forever on
    // ConnectionDatabase.dispose(). Same discipline as
    // test/app/app_ui_style_theme_test.dart.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    expect(runtime.isDisposed, isTrue);
    // The shell's State.dispose already starts the AppRuntime teardown. Do
    // not await that Future here: the widget test intentionally exercises the
    // engine-facing shell boundary, while Runtime owns an asynchronous,
    // process-wide shutdown graph. Waiting for that graph from the same frame
    // can deadlock the Flutter tester before the isolated process exits.
    // The AppLogService singleton installs a debugPrint bridge; with
    // disposeLogger: false the runtime never restores it. The test binding
    // asserts foundation debug variables are unchanged, so restore the
    // synchronous callback the automated binding installs for widget tests.
    debugPrint = debugPrintSynchronously;
  }

  void expectNoShellErrors(WidgetTester tester) {
    final error = tester.takeException();
    expect(error, isNull);
  }

  testWidgets('pumps the app shell and mounts the MaterialApp navigator', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);

      expectNoShellErrors(tester);
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(Navigator), findsOneWidget);

      await tester.pump();
      expectNoShellErrors(tester);

      await disposeTree(tester);
    });
  });

  testWidgets('theme catalogs cover light, dark, and OLED dark palettes', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      expectNoShellErrors(tester);

      // Theme switching runs through the shell's visual-settings select and
      // rebuilds all Material/Shad theme catalogs (also in dark and OLED mode).
      runtime.appSettings.setThemeMode(ThemeMode.dark);
      await tester.pump();
      expectNoShellErrors(tester);

      unawaited(runtime.appSettings.setOledDark(true));
      await tester.pump();
      expectNoShellErrors(tester);

      unawaited(runtime.appSettings.setOledDark(false));
      runtime.appSettings.setThemeMode(ThemeMode.light);
      await tester.pump();
      expectNoShellErrors(tester);

      await disposeTree(tester);
    });
  });

  testWidgets('the shell tracks app lifecycle transitions', (tester) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      expectNoShellErrors(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expectNoShellErrors(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expectNoShellErrors(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expectNoShellErrors(tester);

      // `detached` represents engine shutdown. Injecting that terminal state
      // into a live Flutter tester tears down platform-owned services while
      // coverage is still attached and can crash the tester subprocess. The
      // real platform lifecycle covers this terminal transition; this widget
      // test keeps the repeatable in-process transitions above.
      await disposeTree(tester);
    });
  });
}
