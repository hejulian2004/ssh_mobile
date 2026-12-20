import 'package:app_core/app_core.dart';
import 'package:feature_mcp/feature_mcp.dart' show McpServerRunStatus;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:ssh_mobile/app/ssh_mobile_app.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/terminal_ssh_capability_adapter.dart';
import 'package:ssh_mobile/services/telemetry/app_crash_telemetry_bridge.dart';

import '../../../../test/support/await_widget_shutdown.dart';
import 'support/app_runtime_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('lightweight desktop defers the server catalog until full mode', (
    tester,
  ) async {
    final previousDebugPrint = debugPrint;
    mockRuntimeConnectivityEvents(tester);
    final repository = HangingConnectionRepository(completeImmediately: true);
    final harness = (await tester.runAsync(
      () => newRuntimeHarness(
        lightweightMode: true,
        connectionRepository: repository,
        hostKeyRepository: FakeHostKeyRepository(),
        networkRuntime: FakeNetworkRuntime(),
        disposeLogger: false,
      ),
    ))!;
    addTearDown(harness.close);
    final runtime = (await tester.runAsync(() => harness.createFuture))!;
    try {
      await runtime.appSettings.setMcpServerEnabled(true);
      await tester.pumpWidget(SshMobileApp(runtime: runtime));
      await tester.pump();
      expect(runtime.appSettings.lightweightMode, isTrue);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(runtime.aiStorageAdapter.initialized, isFalse);
      expect(repository.initializeCalls, 0);
      expect(repository.catalogLoads, 0);
      expect(runtime.playbookModule.state, ModuleState.registered);
      expect(runtime.ragModule.state, ModuleState.registered);
      expect(runtime.mcpModule.state, ModuleState.registered);
      expect(runtime.developerDiagnosticsAdapter.activeSubscriptionCount, 3);
      expect(runtime.appSettings.mcpServerEnabled, isTrue);
      await runtime.appSettings.setMcpServerEnabled(false);
      await tester.runAsync(
        () => runtime.appSettings.setLightweightMode(false),
      );
      expect(runtime.playbookModule.state, ModuleState.active);
      expect(runtime.ragModule.state, ModuleState.active);
      expect(runtime.mcpModule.state, ModuleState.active);
      expect(runtime.mcpServerController.status, McpServerRunStatus.stopped);
      expect(runtime.developerDiagnosticsAdapter.activeSubscriptionCount, 5);
      await tester.pump();
      await tester.pump();
      expect(repository.catalogLoads, 1);
      await awaitWidgetShutdown(tester, runtime.aiStorageAdapter.initFuture);
      expect(repository.initializeCalls, 2);
      final opened = runtime.playbookModule;
      await tester.runAsync(() => runtime.appSettings.setLightweightMode(true));
      await tester.pump();
      expect(opened.state, ModuleState.disposed);
      expect(
        find.byKey(const ValueKey('home-lightweight-lan-share')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await awaitWidgetShutdown(tester, runtime.dispose());
      debugDefaultTargetPlatformOverride = null;
      debugPrint = previousDebugPrint;
    }
  });

  test(
    'full mode releases desktop databases and reopens with the same LAN owner',
    () async {
      final harness = await newRuntimeHarness(
        networkRuntime: FakeNetworkRuntime(),
        disposeLogger: false,
      );
      addTearDown(harness.close);
      final runtime = await harness.createFuture;
      final lan = runtime.lanShareModule;
      final old = [
        runtime.playbookModule,
        runtime.ragModule,
        runtime.mcpModule,
      ];
      final oldChat = runtime.aiChatRuntimeFactory;
      await runtime.appSettings.setLightweightMode(true);
      expect(old.map((m) => m.state), everyElement(ModuleState.disposed));
      expect(runtime.developerDiagnosticsAdapter.activeSubscriptionCount, 3);
      expect(runtime.lanShareModule, same(lan));
      expect(runtime.networkRuntime, isNotNull);
      await runtime.appSettings.setLightweightMode(false);
      expect(runtime.aiChatRuntimeFactory, isNot(same(oldChat)));
      expect(runtime.playbookModule.state, ModuleState.active);
      expect(runtime.mcpModule.state, ModuleState.active);
      expect(runtime.ragModule.state, ModuleState.active);
      expect(runtime.developerDiagnosticsAdapter.activeSubscriptionCount, 5);
      expect(runtime.lanShareModule, same(lan));
      await runtime.appSettings.setLightweightMode(true);
      await runtime.dispose();
      expect(runtime.developerDiagnosticsAdapter.activeSubscriptionCount, 0);
    },
  );

  test(
    'a failed full-mode open preserves sharing and permits a clean retry',
    () async {
      var opens = 0;
      final harness = await newRuntimeHarness(
        lightweightMode: true,
        networkRuntime: FakeNetworkRuntime(),
        disposeLogger: false,
        beforeRagOpen: () {
          if (++opens == 1) throw StateError('store unavailable');
        },
      );
      addTearDown(harness.close);
      final runtime = await harness.createFuture;
      addTearDown(runtime.dispose);
      final lan = runtime.lanShareModule;
      expect(opens, 0);
      await expectLater(
        runtime.appSettings.setLightweightMode(false),
        throwsStateError,
      );
      expect(runtime.appSettings.lightweightMode, isTrue);
      expect(runtime.mcpModule.state, ModuleState.registered);
      expect(runtime.lanShareModule, same(lan));
      await Future.wait([
        runtime.appSettings.setLightweightMode(false),
        runtime.appSettings.setLightweightMode(false),
      ]);
      expect(opens, 2);
      expect(runtime.ragModule.state, ModuleState.active);
      expect(runtime.appSettings.lightweightMode, isFalse);
      expect(runtime.lanShareModule, same(lan));
    },
  );

  test(
    'AppRuntimeFactory creates one app scope and disposes idempotently',
    () async {
      final network = FakeNetworkRuntime();
      final harness = await newRuntimeHarness(
        networkRuntime: network,
        disposeLogger: false,
      );
      try {
        final runtime = await harness.createFuture;

        expect(runtime.isDisposed, isFalse);
        expect(runtime.monitoringWidgetAdapter, isNull);
        expect(runtime.appLogService, isNotNull);
        expect(runtime.logger, same(runtime.appLogService));
        expect(runtime.aiStorageAdapter, isNotNull);
        expect(runtime.connectionDatabase, isNotNull);
        expect(runtime.connectionRepository, isNotNull);
        expect(runtime.credentialRepository, isNotNull);
        expect(runtime.hostKeyRepository, same(runtime.connectionRepository));
        expect(runtime.networkRuntime, isNotNull);
        expect(runtime.networkIdentityService, isNotNull);
        expect(runtime.realtimeClient, isA<RealtimeClient>());
        expect(runtime.networkFacade, isA<NetworkFacade>());
        expect(runtime.telemetryClient, isNotNull);
        expect(runtime.telemetryConnectivityMonitor, isNotNull);
        expect(network.ensureCapabilityCalls, 0);
        expect(network.openCommandGatewayCalls, 0);
        expect(network.gateway.commands, isEmpty);
        expect(runtime.sshService, isNotNull);
        expect(
          runtime.sshService.initialized,
          isFalse,
          reason: 'SSH background bridge must remain lazy until first use',
        );
        expect(runtime.sshSessionManager, isA<AppTerminalSshSessionManager>());
        final terminalManager =
            runtime.sshSessionManager as AppTerminalSshSessionManager;
        expect(terminalManager.service, same(runtime.sshService));
        expect(
          runtime.sshSessionManager.terminalCapability,
          same(terminalManager.terminal),
        );
        expect(runtime.lanReceiverCoordinator, isNotNull);
        final policies = await runtime.mcpServerController
            .loadToolPolicySnapshot();
        expect(policies, isNotEmpty);
        expect(runtime.ragModule.service, same(runtime.ragService));

        await runtime.ragModule.deactivate();
        final diagnostics = runtime.developerDiagnosticsPort.snapshot;
        expect(diagnostics.databases, isNotEmpty);
        expect(
          diagnostics.databases
              .where((database) => database.moduleId == 'feature_ai')
              .single
              .opened,
          isFalse,
        );

        final firstDispose = runtime.dispose();
        final secondDispose = runtime.dispose();

        expect(identical(firstDispose, secondDispose), isTrue);
        await firstDispose;
        expect(runtime.isDisposed, isTrue);
        expect(network.disposeCalls, 1);
      } finally {
        await harness.close();
      }
    },
  );

  test(
    'custom connection repositories require an explicit host-key port',
    () async {
      final harness = await newRuntimeHarness(
        connectionRepository: HangingConnectionRepository(),
        disposeLogger: false,
      );
      try {
        await expectLater(harness.createFuture, throwsArgumentError);
      } finally {
        await harness.close();
      }
    },
  );

  test(
    'telemetry disposal still runs when its flush cannot read storage',
    () async {
      final events = <String>[];
      final harness = await newRuntimeHarness(
        disposeLogger: false,
        lifecycleObserver: events.add,
      );
      try {
        final runtime = await harness.createFuture;
        final telemetryStorage = runtime.telemetryClient!.storage;
        // Close the owned store early to force the flush read to fail while
        // leaving the Runtime's normal disposal path under test.
        await telemetryStorage.close();

        await expectLater(runtime.dispose(), completes);

        expect(events, contains('telemetry.flush.start'));
        expect(events, contains('telemetry.flush.end'));
        expect(events, contains('telemetry.dispose.start'));
        expect(events, contains('telemetry.dispose.end'));
      } finally {
        await harness.close();
      }
    },
  );

  test(
    'telemetry remains disabled when a Relay endpoint has no enrollment',
    () async {
      final harness = await newRuntimeHarness(
        relayEndpoint: 'https://relay.example.test',
        disposeLogger: false,
      );
      try {
        final runtime = await harness.createFuture;

        expect(runtime.telemetryClient, isNotNull);
        expect(runtime.telemetryClient!.telemetryEnabled, isFalse);

        await runtime.dispose();
      } finally {
        await harness.close();
      }
    },
  );

  test(
    'telemetry enables when the configured Relay device is enrolled',
    () async {
      final harness = await newRuntimeHarness(
        relayEndpoint: 'https://relay.example.test',
        relayCredential: 'runtime-test-relay-credential',
        disposeLogger: false,
      );
      try {
        final runtime = await harness.createFuture;

        expect(runtime.telemetryClient, isNotNull);
        expect(runtime.telemetryClient!.telemetryEnabled, isTrue);

        await runtime.dispose();
      } finally {
        await harness.close();
      }
    },
  );

  test('telemetry disables when Relay enrollment is cleared', () async {
    final harness = await newRuntimeHarness(
      relayEndpoint: 'https://relay.example.test',
      relayCredential: 'runtime-test-relay-credential',
      disposeLogger: false,
    );
    try {
      final runtime = await harness.createFuture;

      expect(runtime.telemetryClient!.telemetryEnabled, isTrue);

      await const FlutterSecureStorage().delete(
        key: 'relay_device_credential_v1',
      );
      runtime.lanReceiverCoordinator.notifyListeners();
      await pumpEventQueue();

      expect(runtime.telemetryClient!.telemetryEnabled, isFalse);

      await runtime.dispose();
    } finally {
      await harness.close();
    }
  });

  test('late zone errors after Runtime disposal are ignored', () async {
    late AppRuntime runtime;
    Future<void>? lateReport;
    Future<List<TelemetryEventRecord>>? storageSnapshot;
    final events = <String>[];
    final harness = await newRuntimeHarness(
      disposeLogger: false,
      lifecycleObserver: (event) {
        events.add(event);
        if (event == 'crash-telemetry-bridge.dispose.start') {
          lateReport = reportUncaughtErrorToRuntime(
            runtime,
            error: StateError('late zone error'),
            stackTrace: StackTrace.current,
          );
        }
        if (event == 'telemetry.dispose.start') {
          storageSnapshot = runtime.telemetryClient!.storage
              .fetchAllForReplay();
        }
      },
    );
    try {
      runtime = await harness.createFuture;
      await runtime.dispose();
      await lateReport;

      final records = await storageSnapshot;
      expect(
        records!.where(
          (record) => record.eventName == TelemetryEvents.appErrorCaptured.name,
        ),
        isEmpty,
      );
    } finally {
      await harness.close();
    }
  });
}
