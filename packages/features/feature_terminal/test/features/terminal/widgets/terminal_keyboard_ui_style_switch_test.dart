// 终端底部自定义键盘（页面底栏）的界面体系契约：
// 开关关闭时每个键帽都保持既有 1px 描边；开关打开时整条描边去掉，
// 键帽改由底色明度读出，尺寸与热区一格都不许动。
import 'package:app_ui/app_ui.dart';
import 'package:feature_terminal/feature_terminal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget host(AppUiStyle style, TextEditingController controller) =>
      MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: AppTheme.lightThemeFor().copyWith(
          extensions: [AppUiStyleExtension(style)],
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: TerminalCustomKeyboard(
              strings: const TerminalStrings('en'),
              controller: controller,
              onTerminalStroke: (_) {},
              onSubmit: (_) {},
              onCustomizeQuickKeys: () {},
            ),
          ),
        ),
      );

  // 键帽由本包自己声明底色与描边；底栏里其它按钮两者都不声明。
  // 于是真正的不变量是：声明了底色的按钮，旧体系必须同时声明描边。
  List<FilledButton> paintedCaps(WidgetTester tester) => tester
      .widgetList<FilledButton>(find.byType(FilledButton))
      .where(
        (button) =>
            button.style?.backgroundColor?.resolve(const <WidgetState>{}) !=
            null,
      )
      .toList();

  testWidgets('the switch drops the outline from every keycap', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = TextEditingController(text: 'uptime');
    addTearDown(controller.dispose);

    await tester.pumpWidget(host(AppUiStyle.legacy, controller));
    await tester.pumpAndSettle();

    final legacyCaps = paintedCaps(tester);
    expect(legacyCaps, isNotEmpty, reason: '这张底栏就是由键帽组成的');
    for (final cap in legacyCaps) {
      final side = cap.style?.side?.resolve(const <WidgetState>{});
      expect(side, isNotNull, reason: '开关关闭时每个键帽都必须保持既有描边');
      expect(side!.width, 1.0);
    }
    final legacyCount = legacyCaps.length;
    final legacyLayerSize = tester.getSize(
      find.byKey(const ValueKey('terminal-keyboard-layer-letters')),
    );

    await tester.pumpWidget(host(AppUiStyle.redesigned, controller));
    await tester.pumpAndSettle();

    final redesignedCaps = paintedCaps(tester);
    expect(redesignedCaps, hasLength(legacyCount), reason: '去线不许增减键帽数量');
    for (final cap in redesignedCaps) {
      expect(
        cap.style?.side?.resolve(const <WidgetState>{}),
        isNull,
        reason: '新体系键帽一律不描边',
      );
    }

    expect(
      tester.getSize(
        find.byKey(const ValueKey('terminal-keyboard-layer-letters')),
      ),
      legacyLayerSize,
      reason: '去线不改布局，触控热区一格都不许动',
    );
    expect(tester.takeException(), isNull);
  });
}
