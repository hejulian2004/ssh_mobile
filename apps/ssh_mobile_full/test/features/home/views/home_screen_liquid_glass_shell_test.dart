import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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
    bool dark = false,
    bool oled = false,
    Size size = const Size(420, 900),
    AppUiStyle style = AppUiStyle.legacy,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final paletteTheme = dark
        ? AppTheme.darkThemeFor(palette: AppColorPalette.indigo, oledDark: oled)
        : AppTheme.lightThemeFor(palette: AppColorPalette.indigo);
    final base = paletteTheme.copyWith(
      extensions: [
        ...paletteTheme.extensions.values,
        AppUiStyleExtension(style),
      ],
    );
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
              ? dark
                    ? LiquidGlassTheme.dark(
                        base: base,
                        palette: AppColorPalette.indigo,
                        oledDark: oled,
                      )
                    : LiquidGlassTheme.light(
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

  for (final entry in [
    ('light', const Size(390, 844)),
    ('dark', const Size(1100, 720)),
    ('oled', const Size(360, 740)),
  ]) {
    testWidgets('glass shell golden ${entry.$1}', (tester) async {
      await pumpMobileShell(
        tester,
        glass: true,
        size: entry.$2,
        style: AppUiStyle.redesigned,
        dark: entry.$1 != 'light',
        oled: entry.$1 == 'oled',
      );
      final spec = LiquidGlassTheme.rawOf(
        tester.element(find.byType(HomeScreen)),
      )!;
      expect(
        tester
            .widgetList<Material>(find.byType(Material))
            .where((m) => m.color == spec.pageVeil),
        hasLength(1),
      );
      // Linux and macOS rasterize glyph edges differently at the same DPR.
      // Compare each renderer against its own fixtures at the normal tolerance.
      final suffix = Platform.isLinux ? '_linux' : '';
      await expectLater(
        find.byType(LiquidGlassBackdrop),
        matchesGoldenFile('goldens/glass_${entry.$1}$suffix.png'),
      );
    });
  }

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

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets('Apple glass navigation opens the existing feature pages', (
      tester,
    ) async {
      const name = 'ssh_mobile/apple_glass_navigation';
      const codec = StandardMethodCodec();
      final messenger = tester.binding.defaultBinaryMessenger;
      final desktop = platform == TargetPlatform.macOS;
      final created = <int>[];
      messenger.setMockMethodCallHandler(
        const MethodChannel(name),
        (_) async => true,
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final args = call.arguments as Map<Object?, Object?>;
          final id = args['id']! as int;
          created.add(id);
          messenger.setMockMethodCallHandler(
            MethodChannel('$name/$id'),
            (_) async => null,
          );
        }
        return null;
      });
      await pumpMobileShell(
        tester,
        glass: true,
        size: desktop ? const Size(1600, 820) : const Size(420, 900),
      );
      expect(find.byType(desktop ? AppKitView : UiKitView), findsOneWidget);

      Future<void> send(MethodCall call) async {
        await messenger.handlePlatformMessage(
          '$name/${created.single}',
          codec.encodeMethodCall(call),
          (_) {},
        );
        await tester.pump();
      }

      await send(const MethodCall('select', 1));
      expect(
        tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
        1,
      );
      if (desktop) {
        await send(const MethodCall('settings'));
        expect(
          tester.state<ScaffoldState>(find.byType(Scaffold).first).isDrawerOpen,
          isTrue,
        );
      }
    }, variant: TargetPlatformVariant({platform}));
  }

  testWidgets('standard desktop and redesigned mobile keep Flutter controls', (
    tester,
  ) async {
    await pumpMobileShell(tester, glass: false, size: const Size(800, 820));
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    expect(
      tester.state<ScaffoldState>(find.byType(Scaffold).first).isDrawerOpen,
      isTrue,
    );
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  testWidgets('redesigned mobile keeps the flat navigation layout', (
    tester,
  ) async {
    await pumpMobileShell(tester, glass: false, style: AppUiStyle.redesigned);
    expect(
      find.byKey(const ValueKey('app-bottom-nav-elevation')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('home-nav-1')));
    await tester.pump();
    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
      1,
    );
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
