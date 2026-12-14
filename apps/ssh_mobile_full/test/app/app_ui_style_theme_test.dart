// 界面体系开关在 App 壳主题上的落点。
//
// 新体系把 Material 组件主题（Card / Divider）一次性对齐到卡片规范，
// 因此全仓没走 AppCard 的裸 Card 不用改调用点就会翻面；
// 这里锁住两端：默认 legacy 时壳**不注入**任何组件主题，开启后注入连续曲率面。

import 'package:flutter/foundation.dart'
    show debugPrint, debugPrintSynchronously;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show ShadTheme;
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/ssh_mobile_app.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import 'package:app_ui/app_ui.dart';

import 'support/app_runtime_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RuntimeHarness harness;
  late AppRuntime runtime;

  setUp(() async {
    harness = await newRuntimeHarness(
      disposeLogger: false,
      networkRuntime: FakeNetworkRuntime(),
    );
    runtime = await harness.createFuture;
  });

  tearDown(() async {
    await harness.close();
  });

  Future<ThemeData> shellTheme(WidgetTester tester) async {
    await tester.pumpWidget(SshMobileApp(runtime: runtime));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // 取 MaterialApp 之下任意元素的 ambient theme，即壳真正下发的主题。
    return Theme.of(tester.element(find.byType(Scaffold).first));
  }

  // 与 test/app/ssh_mobile_app_shell_test.dart 相同的收尾纪律：先卸载壳，
  // 再把 AppLogService 装上的 debugPrint 桥接还原给测试绑定。
  Future<void> disposeTree(WidgetTester tester) async {
    // 启动页排了一个 2 秒的电源引导检查；不把假时钟推过去，测试绑定会以
    // 「pending timers」判失败。
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    debugPrint = debugPrintSynchronously;
  }

  testWidgets('system dark glass uses matching Material and Shad surfaces', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await runtime.appSettings.setVisualStyle(AppVisualStyle.liquidGlass);
    runtime.appSettings.setThemeMode(ThemeMode.system);
    try {
      final material = await shellTheme(tester);
      final context = tester.element(find.byType(Scaffold).first);
      expect(material.brightness, Brightness.dark);
      expect(ShadTheme.of(context).brightness, material.brightness);
      expect(
        ShadTheme.of(context).colorScheme.popover,
        material.popupMenuTheme.color,
      );
    } finally {
      await disposeTree(tester);
    }
  });

  testWidgets('the legacy shell injects no redesigned component themes', (
    tester,
  ) async {
    final theme = await shellTheme(tester);
    expect(runtime.appSettings.uiStyle, AppUiStyle.legacy);
    expect(
      theme.cardTheme.shape,
      isA<RoundedRectangleBorder>(),
      reason: '默认必须还是 app_ui 既有绘制（radiusMedium + 1px 描边）',
    );
    expect(theme.appBarTheme.centerTitle, isFalse, reason: '旧顶栏保持左对齐标题');
    expect(
      theme.chipTheme.side,
      isA<BorderSide>(),
      reason: '旧 chip 的描边是它唯一的可见边界，不许被动',
    );
    expect(theme.chipTheme.side!.width, 1);
    expect(
      theme.chipTheme.showCheckmark,
      isNull,
      reason: 'legacy 保持 Material 默认表现（含 avatar 上的选中遮罩），不随新体系漂移',
    );
    expect(
      theme.segmentedButtonTheme.style!.side!
          .resolve(const <WidgetState>{})!
          .width,
      1,
      reason: '旧分段控件的描边（外框 + 段间分隔线）不许被动',
    );
    expect(
      (theme.cardTheme.shape! as RoundedRectangleBorder).side.width,
      1,
      reason: '旧描边不许被这次改动削弱',
    );
    expect(
      theme.extension<AppUiStyleExtension>(),
      isNull,
      reason: 'legacy 不注入扩展，由 appUiStyleOf 的默认值兜底',
    );
    await disposeTree(tester);
  });

  testWidgets('the redesigned shell restyles bare Cards app-wide', (
    tester,
  ) async {
    await runtime.appSettings.setUiStyle(AppUiStyle.redesigned);
    final theme = await shellTheme(tester);

    expect(
      theme.extension<AppUiStyleExtension>()?.style,
      AppUiStyle.redesigned,
    );
    expect(
      theme.cardTheme.shape,
      isA<AppContinuousBorder>(),
      reason: '裸 Card 也要落到全站一档连续曲率，且不改调用点',
    );
    expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
    expect(theme.dividerTheme.color, isNotNull);
    expect(
      theme.appBarTheme.centerTitle,
      isTrue,
      reason: '32 处裸 AppBar 一起换成 iOS 的居中标题，不改调用点',
    );
    expect(
      theme.appBarTheme.titleTextStyle?.fontSize,
      20,
      reason: '顶栏标题用 pageTitle 字号，而不是旧的 16',
    );
    expect(theme.chipTheme.side, BorderSide.none, reason: 'chip 少线');
    expect(
      theme.chipTheme.showCheckmark,
      isFalse,
      reason: '选中的 chip 不许在装饰图标上盖 Material 的圆盘遮罩 + 对勾',
    );
    expect(
      theme.segmentedButtonTheme.style!.side!.resolve(const <WidgetState>{
        WidgetState.selected,
      }),
      BorderSide.none,
      reason: '7 处 SegmentedButton 一起丢掉外框与段间分隔线，不改调用点',
    );

    // 关掉开关必须立刻回到 app_ui 既有绘制。
    await runtime.appSettings.setUiStyle(AppUiStyle.legacy);
    final reverted = await shellTheme(tester);
    expect(reverted.cardTheme.shape, isA<RoundedRectangleBorder>());
    expect(reverted.appBarTheme.centerTitle, isFalse);
    expect(reverted.chipTheme.side!.width, 1);
    expect(
      reverted.segmentedButtonTheme.style!.side!.resolve(const <WidgetState>{
        WidgetState.selected,
      })!.width,
      1,
    );
    expect(
      reverted.extension<AppUiStyleExtension>(),
      isNull,
      reason: '关掉开关后连扩展都不该留下',
    );
    await disposeTree(tester);
  });

  testWidgets(
    'standard visual style covers standard light, dark, oled, and redesigned themes',
    (tester) async {
      await runtime.appSettings.setVisualStyle(AppVisualStyle.standard);
      await runtime.appSettings.setUiStyle(AppUiStyle.redesigned);
      runtime.appSettings.setThemeMode(ThemeMode.dark);
      await runtime.appSettings.setOledDark(true);
      final darkTheme = await shellTheme(tester);

      expect(darkTheme.brightness, Brightness.dark);
      expect(darkTheme.cardTheme.shape, isA<AppContinuousBorder>());

      await runtime.appSettings.setOledDark(false);
      runtime.appSettings.setThemeMode(ThemeMode.light);
      final lightTheme = await shellTheme(tester);
      expect(lightTheme.brightness, Brightness.light);
      expect(lightTheme.cardTheme.shape, isA<AppContinuousBorder>());

      await disposeTree(tester);
    },
  );
}
