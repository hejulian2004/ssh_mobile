import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feature_connection/feature_connection.dart' as feature;
import 'package:feature_developer/feature_developer.dart' as developer;
import 'package:ssh_mobile/app/connection_runtime_adapters.dart';
import 'package:ssh_mobile/app/developer_feature_adapters.dart';
import 'package:ssh_mobile/features/home/views/home_screen.dart';
import 'package:ssh_mobile/features/settings/viewmodels/settings_viewmodel.dart';
import 'package:ssh_mobile/services/app_log_service.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:ssh_mobile/services/ssh_service.dart';
import 'package:app_ui/app_ui.dart';

import '../../../../test_utils/test_storage_adapter.dart';
import '../../../../test_utils/ai_port_adapters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorageAdapter storage;
  late AppSettings appSettings;
  late SettingsViewModel settingsViewModel;
  late SshService sshService;
  late feature.ConnectionViewModel connectionViewModel;
  late AppDeveloperLogAdapter developerLogAdapter;
  late AppDeveloperSettingsAdapter developerSettingsAdapter;
  late _FakeDeveloperDiagnostics developerDiagnostics;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    storage = TestStorageAdapter();
    await storage.init();
    attachTestAiRepository(storage);
    appSettings = AppSettings();
    await appSettings.init();
    await appSettings.toggleLanguage();
    settingsViewModel = SettingsViewModel(
      appSettings: appSettings,
      aiStorage: storage.aiStorage,
    );
    sshService = createTestSshService(storage, appSettings: appSettings);
    developerLogAdapter = AppDeveloperLogAdapter(AppLogService.instance);
    developerSettingsAdapter = AppDeveloperSettingsAdapter(appSettings);
    developerDiagnostics = _FakeDeveloperDiagnostics();
    connectionViewModel = feature.ConnectionViewModel(
      connectionRepository: storage.connectionRepository,
      credentialRepository: storage.credentialRepository,
      hostKeyRepository: storage.hostKeyRepository,
      runtimePort: AppConnectionRuntimeAdapter(
        sshServiceFactory: () => sshService,
      ),
      verificationPort: AppConnectionVerificationAdapter(
        credentialRepository: storage.credentialRepository,
        hostKeyRepository: storage.hostKeyRepository,
        logger: AppLogService.instance,
      ),
    );
  });

  tearDown(() async {
    connectionViewModel.dispose();
    settingsViewModel.dispose();
    sshService.dispose();
    developerLogAdapter.dispose();
    developerSettingsAdapter.dispose();
    developerDiagnostics.dispose();
    await storage.shutdown();
    storage.dispose();
    appSettings.dispose();
  });

  Future<void> pumpHome(WidgetTester tester, {ThemeData? theme}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettings>.value(value: appSettings),
          ChangeNotifierProvider<SettingsViewModel>.value(
            value: settingsViewModel,
          ),
          ChangeNotifierProvider<feature.ConnectionViewModel>.value(
            value: connectionViewModel,
          ),
          ChangeNotifierProvider<SshService>.value(value: sshService),
          ListenableProvider<developer.DeveloperLogPort>.value(
            value: developerLogAdapter,
          ),
          ListenableProvider<developer.DeveloperSettingsPort>.value(
            value: developerSettingsAdapter,
          ),
          ListenableProvider<developer.DeveloperDiagnosticsPort>.value(
            value: developerDiagnostics,
          ),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.lightThemeFor(),
          themeAnimationDuration: Duration.zero,
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-ai')), findsOneWidget);
    expect(find.text('Language'), findsNothing);
    expect(find.byKey(const ValueKey('app-card-gallery-entry')), findsNothing);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop settings show SSH routing and return from About', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final routing = find.widgetWithText(ListTile, 'SSH outbound network');
    expect(
      find.descendant(of: routing, matching: find.text('System default')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ListTile, 'Files'), findsNothing);
    await tester.tap(find.text('About SSH Mobile'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AboutDialog),
        matching: find.textContaining('1.0.0'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AboutDialog),
        matching: find.textContaining('Apache License, Version 2.0'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AboutDialog),
        matching: find.text('https://github.com/hejulian2004/ssh_mobile'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AboutDialog),
        matching: find.text('Close'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AboutDialog), findsNothing);
    expect(routing, findsOneWidget);
  });

  testWidgets('Apple settings open the independent Files page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);
    await openSettings(tester);
    final files = find.widgetWithText(ListTile, 'Files');
    await tester.scrollUntilVisible(
      files,
      220,
      scrollable: find
          .ancestor(
            of: find.text('Appearance'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(files);
    await tester.pumpAndSettle();

    expect(find.text('Open file…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'settings panel drives appearance, security, backup, and developer state',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpHome(tester);
      await openSettings(tester);

      expect(find.text('Language'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Switch to dark mode'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('app-color-palette-selector')),
        findsOneWidget,
      );

      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(appSettings.language, AppLanguage.zh);
      expect(find.text('语言'), findsOneWidget);

      // Switch back to English so the remaining assertions exercise the same
      // labels while still covering the language toggle in both directions.
      await tester.tap(find.text('语言'));
      await tester.pumpAndSettle();
      expect(appSettings.language, AppLanguage.en);

      await tester.tap(find.text('Switch to dark mode'));
      await tester.pumpAndSettle();
      expect(appSettings.isDarkMode, isTrue);
      expect(find.text('OLED Black Mode'), findsOneWidget);

      final paletteSelector = find.byKey(
        const ValueKey('app-color-palette-selector'),
      );
      await tester.drag(paletteSelector, const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app-color-palette-amber')));
      await tester.pumpAndSettle();
      expect(appSettings.colorPalette, AppColorPalette.amber);

      await tester.tap(find.text('OLED Black Mode'));
      await tester.pumpAndSettle();
      expect(appSettings.oledDark, isTrue);

      await tester.ensureVisible(find.text('Security & privacy'));
      await tester.tap(find.text('Security & privacy'));
      await tester.pumpAndSettle();
      final cacheSwitch = find.widgetWithText(
        SwitchListTile,
        'Cache SSH credentials',
      );
      expect(cacheSwitch, findsOneWidget);
      expect(settingsViewModel.secretCacheEnabled, isTrue);
      await tester.tap(cacheSwitch);
      await tester.pumpAndSettle();
      expect(settingsViewModel.secretCacheEnabled, isFalse);
      await tester.tap(cacheSwitch);
      await tester.pumpAndSettle();
      expect(settingsViewModel.secretCacheEnabled, isTrue);

      final cacheDropdown = find.byType(DropdownButton<int>);
      expect(cacheDropdown, findsOneWidget);
      final settingsList = find.byType(ListView);
      expect(settingsList, findsOneWidget);
      await tester.drag(settingsList, const Offset(0, -420));
      await tester.pumpAndSettle();
      await tester.tap(cacheDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('15m').last);
      await tester.pumpAndSettle();
      expect(settingsViewModel.secretCacheTtlMinutes, 15);

      final notificationSwitch = find.widgetWithText(
        SwitchListTile,
        'Show server names in background notifications',
      );
      expect(notificationSwitch, findsOneWidget);
      await tester.tap(notificationSwitch);
      await tester.pumpAndSettle();
      expect(appSettings.showServerNamesInNotifications, isTrue);

      await tester.drag(settingsList, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Developer Mode'));
      await tester.tap(find.text('Developer Mode'));
      await tester.pumpAndSettle();
      final dev = find.widgetWithText(SwitchListTile, 'Developer Mode');
      await tester.ensureVisible(dev);
      await tester.tap(dev);
      await tester.pumpAndSettle();
      expect(appSettings.developerMode, isTrue);
      expect(find.text('Developer Panel'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('app-card-gallery-entry')),
        findsOneWidget,
      );
      expect(find.text('Developer logs'), findsOneWidget);

      await tester.drag(settingsList, const Offset(0, -1000));
      await tester.pumpAndSettle();
      // The gallery must have its own visible path back to this drawer.
      final gallery = find.byKey(const ValueKey('app-card-gallery-entry'));
      await tester.ensureVisible(gallery);
      await tester.pumpAndSettle();
      await tester.tap(gallery);
      // The preview contains a continuously animated activity indicator.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(gallery, findsOneWidget);
      await tester.ensureVisible(find.text('Developer Panel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Developer Panel'));
      await tester.pumpAndSettle();
      expect(find.byType(developer.DeveloperPanelScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Developer logs'));
      await tester.pumpAndSettle();
      expect(find.byType(developer.DeveloperLogPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('appearance section switches the app visual style', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpHome(tester);
    await openSettings(tester);

    expect(find.text('Visual Style'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('app-visual-style-selector')),
      findsOneWidget,
    );
    expect(appSettings.visualStyle, AppVisualStyle.liquidGlass);
    expect(
      find.text(
        'Translucent surfaces and blur. May use more GPU on low-end devices.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('app-visual-style-standard')));
    await tester.pumpAndSettle();
    expect(appSettings.visualStyle, AppVisualStyle.standard);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('visual_style'), 'standard');

    await tester.tap(
      find.byKey(const ValueKey('app-visual-style-liquidGlass')),
    );
    await tester.pumpAndSettle();
    expect(appSettings.visualStyle, AppVisualStyle.liquidGlass);
    expect(preferences.getString('visual_style'), 'liquidGlass');
    expect(tester.takeException(), isNull);
  });

  test(
    'previous Bluetooth opt-in now prefers LAN and retains fallback',
    () async {
      SharedPreferences.setMockInitialValues({
        'input_sharing_route': 'bluetoothFirst',
      });
      final settings = AppSettings();
      addTearDown(settings.dispose);
      await settings.init();
      expect(settings.inputSharingRoute, InputSharingRoute.lanFirst);
    },
  );

  testWidgets('desktop route selection persists after reload', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpHome(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final control = find.byKey(const ValueKey('settings-input-sharing-route'));
    expect(find.text('LAN only'), findsOneWidget);
    for (final label in ['LAN first', 'LAN only']) {
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth first'), findsNothing);
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      final next = AppSettings();
      await next.init();
      expect(next.inputSharingRoute, settingsViewModel.inputSharingRoute);
      next.dispose();
    }
  });

  testWidgets('the interface switch groups the settings drawer into faces', (
    tester,
  ) async {
    // 分组之间的 Divider 属于「交给留白」的分隔：新体系里每个分组各占一张
    // 内容面，Divider 全部消失；旧抽屉必须逐像素保持原样。
    Finder groupSeparators() => find.byWidgetPredicate(
      (widget) => widget is Divider && widget.height == 24,
    );

    // 抽屉列表是懒建的：给一个足够高的视口，保证 8 个分组与它们之间的分隔都入树。
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);
    await openSettings(tester);
    expect(
      find.byKey(const ValueKey('settings-lightweight-mode')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-input-sharing-auto-connect')),
      findsNothing,
    );
    expect(groupSeparators(), findsNWidgets(7), reason: '旧抽屉用 Divider 分隔八个分组');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    final legacyTheme = AppTheme.lightThemeFor();
    await pumpHome(
      tester,
      theme: legacyTheme.copyWith(
        extensions: const [AppUiStyleExtension(AppUiStyle.redesigned)],
      ),
    );
    await openSettings(tester);
    expect(
      find.byKey(const ValueKey('settings-lightweight-mode')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-input-sharing-auto-connect')),
      findsNothing,
    );
    expect(groupSeparators(), findsNothing, reason: '少线：分组之间不再画线');
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsNWidgets(8),
      reason: '轻量模式/AI/外观/安全/功能/备份/开发者/关于 各自一张内容面',
    );
    expect(find.text('Appearance'), findsOneWidget, reason: '翻面不许丢内容');
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance section switches the card system app-wide', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpHome(tester);
    await openSettings(tester);

    expect(find.text('UI System'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-ui-style-selector')), findsOneWidget);
    expect(appSettings.uiStyle, AppUiStyle.legacy);

    await tester.tap(find.byKey(const ValueKey('app-ui-style-redesigned')));
    await tester.pumpAndSettle();
    expect(appSettings.uiStyle, AppUiStyle.redesigned);
    expect(
      appSettings.visualSettings.uiStyle,
      AppUiStyle.redesigned,
      reason: 'App 壳只消费 visualSettings，开关必须进快照',
    );
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('ui_style'), 'redesigned');

    await tester.tap(find.byKey(const ValueKey('app-ui-style-legacy')));
    await tester.pumpAndSettle();
    expect(appSettings.uiStyle, AppUiStyle.legacy);
    expect(preferences.getString('ui_style'), 'legacy');
    expect(tester.takeException(), isNull);
  });
}

final class _FakeDeveloperDiagnostics extends ChangeNotifier
    implements developer.DeveloperDiagnosticsPort {
  @override
  List<developer.DeveloperComponentStatus> get componentStatuses => const [];

  @override
  developer.DeveloperDiagnosticsSnapshot get snapshot =>
      developer.DeveloperDiagnosticsSnapshot(
        capturedAt: DateTime(2024),
        modules: const [],
        ssh: const developer.DeveloperSshSnapshot(
          activeSessions: 0,
          idleSessions: 0,
          leaseCount: 0,
        ),
        network: const developer.DeveloperNetworkSnapshot(
          activeConnections: 0,
          nativeHandles: 0,
        ),
        databases: const [],
        resources: const developer.DeveloperResourceSnapshot(
          activeTimers: 0,
          activeSubscriptions: 0,
        ),
      );

  @override
  Future<developer.DeveloperNativeMemorySnapshot?> readNativeMemory() async =>
      null;

  @override
  Future<int> replayTelemetry() async => 0;

  @override
  Future<int> retryRejectedTelemetry() async => 0;

  @override
  Future<void> flushTelemetry() async {}

  @override
  Future<bool> refreshTelemetryPolicy() async => false;
}
