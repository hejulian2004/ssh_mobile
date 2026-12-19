// Route aggregation coverage for lib/app/ssh_mobile_app_routes.dart.
//
// Drives every named route case exposed by the App Shell and proves each
// pushed page mounts without throwing. The default switch branch is not
// reachable through the public Navigator API: every accepted route name is
// either an explicit case or rejected by the contribution assert, so that
// branch stays intentionally uncovered.

import 'package:connection_core/connection_core.dart';
import 'package:feature_ai/feature_ai.dart' as feature_ai;
import 'package:feature_connection/feature_connection.dart'
    as feature_connection;
import 'package:feature_mcp/feature_mcp.dart' as feature_mcp;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_rag/feature_rag.dart' as feature_rag;
import 'package:feature_sftp/feature_sftp.dart' as feature_sftp;
import 'package:feature_system_admin/feature_system_admin.dart'
    as feature_system_admin;
import 'package:feature_terminal/feature_terminal.dart' as feature_terminal;
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service_platform_interface/flutter_background_service_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/connection_feature_adapters.dart';
import 'package:ssh_mobile/app/navigation/app_route_contributions.dart';
import 'package:ssh_mobile/app/sftp_feature_adapters.dart';
import 'package:ssh_mobile/app/ssh_mobile_app.dart';
import 'package:ssh_mobile/app/screen_share_route_scope.dart';
import 'package:ssh_mobile/app/terminal_feature_adapters.dart';
import 'package:ssh_mobile/features/home/views/home_screen.dart';
import 'package:ssh_mobile/features/startup/views/startup_screen.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import 'support/app_runtime_test_support.dart';
import 'support/monitoring_widget_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RuntimeHarness harness;
  late AppRuntime runtime;

  setUp(() async {
    harness = await newRuntimeHarness(
      disposeLogger: false,
      // Route aggregation is UI coverage; do not start a native transport
      // or background startup initializers per test.
      networkRuntime: FakeNetworkRuntime(),
      startPendingInitialization: false,
    );
    runtime = await harness.createFuture;
  });

  tearDown(() async {
    await harness.close();
  });

  NavigatorState navigator(WidgetTester tester) =>
      tester.state<NavigatorState>(find.byType(Navigator));

  Future<void> withWindowsPlatform(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    try {
      await body();
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(SshMobileApp(runtime: runtime));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }

  Future<void> pushRoute(
    WidgetTester tester,
    String name, {
    Object? arguments,
  }) async {
    navigator(tester).pushNamed(name, arguments: arguments);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> popRoute(WidgetTester tester) async {
    navigator(tester).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  void expectRoute(WidgetTester tester, Type screenType) {
    expect(tester.takeException(), isNull);
    expect(find.byType(screenType), findsOneWidget);
  }

  void expectBlockedPush(
    WidgetTester tester,
    String name, {
    Object? arguments,
  }) {
    expect(
      () => navigator(tester).pushNamed(name, arguments: arguments),
      throwsA(anyOf(isA<StateError>(), isA<ArgumentError>())),
    );
    expect(tester.takeException(), isNull);
  }

  Future<void> disposeTree(WidgetTester tester) async {
    // Push the fake clock past any timer the route tree scheduled and give the
    // Runtime teardown one more frame: tearDown runs outside the fake-async
    // zone, so an unfinished timer-driven teardown step makes
    // RuntimeHarness.close() wait forever on ConnectionDatabase.dispose().
    // Same discipline as test/app/app_ui_style_theme_test.dart.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The AppLogService singleton installs a debugPrint bridge; with
    // disposeLogger: false the runtime never restores it. The test binding
    // asserts foundation debug variables are unchanged, so restore the
    // synchronous callback the automated binding installs for widget tests.
    debugPrint = debugPrintSynchronously;
  }

  Future<void> tapRailIconOnce(WidgetTester tester, IconData icon) async {
    final rail = find.byType(NavigationRail);
    expect(rail, findsOneWidget);
    final destination = find.descendant(of: rail, matching: find.byIcon(icon));
    expect(destination, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(destination));
    await gesture.up();
    await tester.pump();
  }

  testWidgets('mounts the shell and rejects unknown or invalid route args', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      expectRoute(tester, StartupScreen);

      // Unknown names fail the contribution contract instead of reaching the
      // default branch; invalid arguments fail closed with a typed error.
      expectBlockedPush(tester, '/definitely-not-a-route');
      expectBlockedPush(
        tester,
        feature_connection.ConnectionRouteNames.edit,
        arguments: 42,
      );

      await pushRoute(tester, AppShellRouteNames.performance);
      expectRoute(tester, HomeScreen);
      await popRoute(tester);
      expectRoute(tester, StartupScreen);

      await pushRoute(tester, AppShellRouteNames.monitoringDetails);
      expectRoute(tester, HomeScreen);
      await popRoute(tester);
      expectRoute(tester, StartupScreen);

      await disposeTree(tester);
    });
  });

  testWidgets('screen-share navigation preserves live native textures', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      final session = runtime.realtimeClient.createSession(
        realtimeId: '00112233445566778899aabbccddeeff',
        peerId: 'public-test-peer',
      );
      await pushRoute(
        tester,
        AppShellRouteNames.screenShare,
        arguments: AppScreenShareRouteArguments(
          session: session,
          localPeerId: 'public-local-peer',
        ),
      );
      final page = tester.element(find.byType(AppScreenShareRouteScope));
      expect(ModalRoute.of(page)!.allowSnapshotting, isFalse);
      expect(tester.takeException(), isNull);
      await popRoute(tester);
      await disposeTree(tester);
    });
  });

  testWidgets('terminal routes mount the terminal module scope', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);

      await pushRoute(
        tester,
        feature_terminal.TerminalRouteNames.terminal,
        arguments: <String, dynamic>{'id': 'conn-1', 'sessionId': 's-1'},
      );
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await pushRoute(tester, feature_terminal.TerminalRouteNames.history);
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_terminal.TerminalRouteNames.windows,
        arguments: 'conn-2',
      );
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_terminal.TerminalRouteNames.windows,
        arguments: <String, dynamic>{'connectionId': 'conn-3'},
      );
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_terminal.TerminalRouteNames.windows,
        arguments: <String, dynamic>{'connectionId': 99},
      );
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_terminal.TerminalRouteNames.windows,
        arguments: 42,
      );
      expectRoute(tester, AppTerminalModuleScope);
      await popRoute(tester);

      await disposeTree(tester);
    });
  });

  testWidgets('sftp and AI routes mount their screens', (tester) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);

      await pushRoute(tester, feature_sftp.SftpRouteNames.browser);
      expectRoute(tester, AppSftpModuleScope);
      await popRoute(tester);

      await pushRoute(tester, feature_ai.AiRouteNames.skills);
      expectRoute(tester, feature_ai.AiSkillsScreen);
      await popRoute(tester);

      final skillsViewModel = feature_ai.AiSkillsViewModel(
        storageService: runtime.aiStorageAdapter,
        appSettings: runtime.aiSettingsAdapter,
      );
      addTearDown(skillsViewModel.dispose);
      await pushRoute(
        tester,
        feature_ai.AiRouteNames.skillEdit,
        arguments: <String, dynamic>{'viewModel': skillsViewModel},
      );
      expectRoute(tester, feature_ai.AiSkillEditScreen);
      await popRoute(tester);

      await disposeTree(tester);
    });
  });

  testWidgets('AI settings back returns to the drawer and original tab', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      FlutterBackgroundServicePlatform.instance =
          WidgetStoppedBackgroundPlatform();
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);
      final original = tester
          .widget<IndexedStack>(find.byType(IndexedStack))
          .index;
      await tester.tap(find.byIcon(Icons.settings_outlined).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final entry = find.byKey(const ValueKey('settings-ai'));
      await tester.tap(entry);
      final back = find.byKey(const ValueKey('llm-settings-close'));
      // The chat host bootstraps storage before presenting the settings route.
      for (var frame = 0; frame < 40 && back.evaluate().isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(back, findsOneWidget);
      expect(
        find.descendant(of: back, matching: find.byType(BackButtonIcon)),
        findsOneWidget,
      );
      await tester.tap(back);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(entry, findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(entry, findsNothing);
      expect(
        tester.widget<IndexedStack>(find.byType(IndexedStack)).index,
        original,
      );
      await disposeTree(tester);
      // Flush asynchronous module teardown after the chat storage was opened.
      for (var frame = 0; frame < 8; frame++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(runtime.isDisposed, isTrue);
    });
  });

  testWidgets('lightweight home keeps LAN and settings across window sizes', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await runtime.appSettings.setVisualStyle(AppVisualStyle.liquidGlass);
      await runtime.appSettings.setLightweightMode(true);
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);
      expectRoute(tester, HomeScreen);
      final lan = find.byKey(const ValueKey('home-lightweight-lan-share'));
      final rail = find.byKey(const ValueKey('home-lightweight-rail'));
      expect(lan, findsOneWidget);
      expect(rail, findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(runtime.appSettings.visualStyle, AppVisualStyle.liquidGlass);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      expect(lan, findsOneWidget);
      expect(rail, findsNothing);
      expect(
        find.byTooltip(AppStrings(runtime.appSettings.language).settings),
        findsOneWidget,
      );
      await disposeTree(tester);
    });
  });

  testWidgets('home AI tab activates in the same rendered frame', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);

      await tapRailIconOnce(tester, Icons.psychology_outlined);

      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);
      expect(tester.takeException(), isNull);
      final aiFinder = find.byType(
        feature_ai.LlmChatScreen,
        skipOffstage: false,
      );
      expect(aiFinder, findsOneWidget);
      expect(tester.widget<feature_ai.LlmChatScreen>(aiFinder).active, isTrue);

      await tapRailIconOnce(tester, Icons.dns_outlined);
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
      expect(aiFinder, findsOneWidget);
      expect(tester.widget<feature_ai.LlmChatScreen>(aiFinder).active, isFalse);

      await tapRailIconOnce(tester, Icons.psychology_outlined);
      expect(tester.widget<feature_ai.LlmChatScreen>(aiFinder).active, isTrue);

      await disposeTree(tester);
    });
  });

  testWidgets('home enters no-connection states without feature shell flash', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      final strings = AppStrings(runtime.appSettings.language);

      await tapRailIconOnce(tester, Icons.folder_open_outlined);
      expect(find.byType(feature_sftp.SftpScreen), findsNothing);
      expect(find.text(strings.sftpEmptyTitle), findsOneWidget);

      await tapRailIconOnce(tester, Icons.monitor_heart_outlined);
      expect(find.byType(feature_system_admin.SystemAdminScreen), findsNothing);
      expect(find.text(strings.systemOmAdmin), findsOneWidget);

      await disposeTree(tester);
    });
  });

  testWidgets('home empty-state add action reuses its connection ViewModel', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();

      final homeViewModel = tester
          .element(find.byType(HomeScreen))
          .read<feature_connection.ConnectionViewModel>();
      final strings = AppStrings(runtime.appSettings.language);

      Future<void> expectAddRouteReusesHomeViewModel(IconData icon) async {
        await tapRailIconOnce(tester, icon);
        final addAction = find
            .widgetWithText(FilledButton, strings.addConnection)
            .hitTestable();
        expect(addAction, findsOneWidget);
        await tester.tap(addAction);
        await tester.pumpAndSettle();
        expectRoute(tester, feature_connection.AddEditScreen);

        final addViewModel = tester
            .element(find.byType(feature_connection.AddEditScreen))
            .read<feature_connection.ConnectionViewModel>();
        expect(identical(addViewModel, homeViewModel), isTrue);

        await popRoute(tester);
      }

      await expectAddRouteReusesHomeViewModel(Icons.folder_open_outlined);
      await expectAddRouteReusesHomeViewModel(Icons.monitor_heart_outlined);

      await disposeTree(tester);
    });
  });

  testWidgets('home retains server selection across distant tab switches', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await tester.runAsync(() async {
        await runtime.connectionRepository.addConnection(
          ConnectionConfig(
            id: 'navigation-retention-server',
            name: 'Navigation retention server',
            host: 'navigation-retention.example.test',
            username: 'tester',
          ),
        );
      });
      await pumpApp(tester);
      await pushRoute(tester, AppShellRouteNames.performance);

      await tapRailIconOnce(tester, Icons.dns_outlined);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      final card = find.byKey(
        const ValueKey<String>('server-card-navigation-retention-server'),
      );
      expect(card, findsOneWidget);

      await tester.longPress(card);
      await tester.pump();
      final checkbox = find.descendant(
        of: card,
        matching: find.byType(Checkbox),
      );
      expect(checkbox, findsOneWidget);
      expect(tester.widget<Checkbox>(checkbox).value, isTrue);

      await tapRailIconOnce(tester, Icons.monitor_heart_outlined);
      await tester.pump(const Duration(milliseconds: 400));
      await tapRailIconOnce(tester, Icons.dns_outlined);
      await tester.pump(const Duration(milliseconds: 400));

      final returnedCard = find.byKey(
        const ValueKey<String>('server-card-navigation-retention-server'),
      );
      expect(returnedCard, findsOneWidget);
      final returnedCheckbox = find.descendant(
        of: returnedCard,
        matching: find.byType(Checkbox),
      );
      expect(returnedCheckbox, findsOneWidget);
      expect(tester.widget<Checkbox>(returnedCheckbox).value, isTrue);

      await disposeTree(tester);
    });
  });

  testWidgets('playbook and connection routes mount their screens', (
    tester,
  ) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);

      await pushRoute(tester, feature_playbook.PlaybookRouteNames.list);
      expectRoute(tester, feature_playbook.PlaybookScreen);
      await popRoute(tester);

      final connectionViewModel = feature_connection.ConnectionViewModel(
        connectionRepository: runtime.connectionRepository,
        credentialRepository: runtime.credentialRepository,
        hostKeyRepository: runtime.hostKeyRepository,
        runtimePort: AppConnectionRuntimeAdapter(),
        verificationPort: AppConnectionVerificationAdapter(
          credentialRepository: runtime.credentialRepository,
          hostKeyRepository: runtime.hostKeyRepository,
          logger: runtime.appLogService,
        ),
      );
      addTearDown(connectionViewModel.dispose);

      await pushRoute(tester, feature_connection.ConnectionRouteNames.add);
      expectRoute(tester, feature_connection.AddEditScreen);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_connection.ConnectionRouteNames.add,
        arguments: connectionViewModel,
      );
      expectRoute(tester, feature_connection.AddEditScreen);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_connection.ConnectionRouteNames.edit,
        arguments: 'conn-9',
      );
      expectRoute(tester, feature_connection.AddEditScreen);
      await popRoute(tester);

      await pushRoute(
        tester,
        feature_connection.ConnectionRouteNames.edit,
        arguments: AppConnectionEditRouteArguments(
          connectionId: 'conn-10',
          viewModel: connectionViewModel,
        ),
      );
      expectRoute(tester, feature_connection.AddEditScreen);
      await popRoute(tester);

      await disposeTree(tester);
    });
  });

  testWidgets('rag and MCP routes mount their screens', (tester) async {
    await withWindowsPlatform(tester, () async {
      await pumpApp(tester);

      await pushRoute(tester, feature_rag.RagRouteNames.knowledge);
      expectRoute(tester, feature_rag.RagKnowledgeScreen);
      await popRoute(tester);

      await pushRoute(tester, feature_mcp.McpRouteNames.console);
      expectRoute(tester, feature_mcp.McpConsoleScreen);
      await popRoute(tester);

      await pushRoute(tester, feature_mcp.McpRouteNames.settings);
      expectRoute(tester, feature_mcp.McpSettingsScreen);
      await popRoute(tester);

      await disposeTree(tester);
    });
  });
}
