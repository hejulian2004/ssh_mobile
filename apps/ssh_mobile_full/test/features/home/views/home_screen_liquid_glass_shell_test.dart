import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';
import 'package:ssh_mobile/app/connection_route_scope.dart';
import 'package:ssh_mobile/app/connection_runtime_adapters.dart';
import 'package:ssh_mobile/features/home/views/home_screen.dart';
import 'package:ssh_mobile/features/settings/viewmodels/settings_viewmodel.dart';
import 'package:ssh_mobile/services/app_log_service.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:ssh_mobile/services/ssh_service.dart';

import '../../../test_utils/test_storage_adapter.dart';

/// 移动端外壳在两种视觉风格下的结构一致性：玻璃皮肤只替换底栏容器，
/// 五个导航项（语义节点与顺序）必须原样保留。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorageAdapter storage;
  late AppSettings appSettings;
  late SettingsViewModel settingsViewModel;
  late SshService sshService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    storage = TestStorageAdapter();
    await storage.init();
    appSettings = AppSettings();
    await appSettings.init();
    await appSettings.toggleLanguage();
    settingsViewModel = SettingsViewModel(
      appSettings: appSettings,
      aiStorage: storage.aiStorage,
    );
    sshService = createTestSshService(storage, appSettings: appSettings);
  });

  tearDown(() async {
    settingsViewModel.dispose();
    sshService.dispose();
    await storage.shutdown();
    storage.dispose();
    appSettings.dispose();
  });

  Future<void> pumpMobileShell(
    WidgetTester tester, {
    required bool glass,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = AppTheme.lightThemeFor(palette: AppColorPalette.indigo);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettings>.value(value: appSettings),
          ChangeNotifierProvider<SettingsViewModel>.value(
            value: settingsViewModel,
          ),
          ChangeNotifierProvider<SshService>.value(value: sshService),
        ],
        child: MaterialApp(
          theme: glass
              ? LiquidGlassTheme.light(
                  base: base,
                  palette: AppColorPalette.indigo,
                )
              : base,
          home: LiquidGlassBackdrop(
            enabled: glass,
            child: AppConnectionRouteScope(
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
              child: const HomeScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  }

  Future<void> expectFiveNavigationItems(WidgetTester tester) async {
    for (var index = 0; index < 5; index++) {
      expect(
        find.byKey(ValueKey<String>('home-nav-$index')),
        findsOneWidget,
        reason: 'navigation item $index must stay present',
      );
    }
  }

  testWidgets('standard shell keeps the flat bottom bar', (tester) async {
    await pumpMobileShell(tester, glass: false);

    expect(find.byType(LiquidGlassNavBar), findsNothing);
    expect(find.byType(BackdropGroup), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    await expectFiveNavigationItems(tester);
  });

  testWidgets('liquid glass shell swaps in the floating glass bar', (
    tester,
  ) async {
    await pumpMobileShell(tester, glass: true);

    expect(find.byType(LiquidGlassNavBar), findsOneWidget);
    expect(find.byType(BackdropGroup), findsOneWidget);
    // 模糊预算：整屏只有一处真实 backdrop 采样（浮岛底栏）。
    expect(find.byType(BackdropFilter), findsOneWidget);
    await expectFiveNavigationItems(tester);
  });

  testWidgets('liquid glass pages paint the frosted veil, not blur', (
    tester,
  ) async {
    await pumpMobileShell(tester, glass: true);

    final spec = LiquidGlassTheme.rawOf(
      tester.element(find.byType(HomeScreen)),
    );
    expect(spec, isNotNull);
    final materials = tester
        .widgetList<Material>(find.byType(Material))
        .where((material) => material.color == spec!.pageVeil);
    expect(materials, isNotEmpty);
  });

  testWidgets('wide shell wraps NavigationRail in LiquidGlassRail when glass', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = AppTheme.lightThemeFor(palette: AppColorPalette.indigo);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettings>.value(value: appSettings),
          ChangeNotifierProvider<SettingsViewModel>.value(
            value: settingsViewModel,
          ),
          ChangeNotifierProvider<SshService>.value(value: sshService),
        ],
        child: MaterialApp(
          theme: LiquidGlassTheme.light(
            base: base,
            palette: AppColorPalette.indigo,
          ),
          home: LiquidGlassBackdrop(
            enabled: true,
            child: AppConnectionRouteScope(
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
              child: const HomeScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(LiquidGlassRail), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
