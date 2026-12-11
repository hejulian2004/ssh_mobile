import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';

ThemeData _glass({Brightness brightness = Brightness.light}) =>
    brightness == Brightness.light
    ? LiquidGlassTheme.light(
        base: AppTheme.lightThemeFor(palette: AppColorPalette.indigo),
        palette: AppColorPalette.indigo,
      )
    : LiquidGlassTheme.dark(
        base: AppTheme.darkThemeFor(palette: AppColorPalette.indigo),
        palette: AppColorPalette.indigo,
      );

void main() {
  tearDown(() {
    LiquidGlassProfile.debugForceBlurOff = false;
  });

  group('standard mode is untouched', () {
    testWidgets('backdrop returns the child subtree unchanged', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: const LiquidGlassBackdrop(
            enabled: false,
            child: Scaffold(body: Text('shell')),
          ),
        ),
      );

      expect(find.text('shell'), findsOneWidget);
      expect(find.byType(LiquidGlassScope), findsNothing);
      expect(find.byType(BackdropGroup), findsNothing);
    });

    testWidgets('surfaces keep app_ui default painting without a scope', (
      tester,
    ) async {
      // 标准主题（未玻璃化）：即便组件树里存在接缝查询，也必须走默认绘制。
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeFor(),
          home: const Scaffold(
            body: AppSectionCard(title: 'Group', child: Text('row')),
          ),
        ),
      );

      expect(find.byType(Card), findsOneWidget);
      expect(find.text('row'), findsOneWidget);
    });
  });

  group('liquid glass surfaces', () {
    testWidgets('page surface paints the frosted veil', (tester) async {
      final theme = _glass();
      final spec = theme.extension<LiquidGlassSpecExtension>()!.spec;

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: LiquidGlassScope(
              enabled: true,
              child: AppPageSurface(child: Text('page')),
            ),
          ),
        ),
      );

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppPageSurface),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.type, MaterialType.canvas);
      expect(material.color, spec.pageVeil);
      // 页面底板背后只有壁纸，不做 backdrop 模糊。
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('section card becomes a glass panel instead of a Card', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: const Scaffold(
            body: LiquidGlassScope(
              enabled: true,
              child: AppSectionCard(title: 'Group', child: Text('row')),
            ),
          ),
        ),
      );

      expect(find.byType(Card), findsNothing);
      expect(find.text('row'), findsOneWidget);
      // 卡片不共享 backdrop 模糊，只着色 + 镜面层。
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppSectionCard),
          matching: find.byType(CustomPaint),
        ),
        findsWidgets,
      );
    });

    testWidgets('a disabled scope restores the default Card', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: const Scaffold(
            body: LiquidGlassScope(
              enabled: false,
              child: AppSectionCard(title: 'Group', child: Text('row')),
            ),
          ),
        ),
      );

      expect(find.byType(Card), findsOneWidget);
    });
  });

  group('selected pill geometry', () {
    test('pill centers on the icon block, not on the slot', () {
      // 「图标 + 间距 + 文字」整块垂直居中，所以图标中心在槽位中心之上。
      final center = LiquidGlassTabPill.iconBandCenter(
        height: 56,
        iconSize: 20,
        labelHeight: 11 * 1.3,
        gap: 3,
      );

      expect(center, lessThan(28));
      expect(center, closeTo((56 - (20 + 3 + 14.3)) / 2 + 10, 0.001));
    });

    test('center falls back to the slot when there is no label', () {
      expect(
        LiquidGlassTabPill.iconBandCenter(
          height: 56,
          iconSize: 20,
          labelHeight: 0,
          gap: 0,
        ),
        28,
      );
    });

    test('center falls back to the slot when the block does not fit', () {
      expect(
        LiquidGlassTabPill.iconBandCenter(
          height: 40,
          iconSize: 28,
          labelHeight: 16,
          gap: 4,
        ),
        20,
      );
    });

    test('pill height hugs the icon and never exceeds the slot', () {
      expect(
        LiquidGlassTabPill.iconBandHeight(
          height: 56,
          iconSize: 20,
          iconPadding: 7,
        ),
        34,
      );
      expect(
        LiquidGlassTabPill.iconBandHeight(
          height: 20,
          iconSize: 20,
          iconPadding: 7,
        ),
        20,
      );
    });

    test('content band wraps icon + label and never exceeds the slot', () {
      expect(
        LiquidGlassTabPill.contentBandHeight(
          height: 56,
          iconSize: 20,
          labelHeight: 11 * 1.3,
          gap: 3,
          contentPadding: 5,
        ),
        closeTo(20 + 3 + 14.3 + 10, 0.001),
      );
      expect(
        LiquidGlassTabPill.contentBandHeight(
          height: 40,
          iconSize: 20,
          labelHeight: 14.3,
          gap: 3,
          contentPadding: 5,
        ),
        40,
      );
    });

    test('pill tint is dense enough to ignore the backdrop gradient', () {
      final spec = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.light,
      );

      final tint = LiquidGlassTabPill.pillTintFor(spec);

      // 太透会把底栏左右不对称的极光梯度复印进胶囊，重心就跟着往暗的一侧倒。
      expect(tint.a, greaterThanOrEqualTo(0.72));
      expect(tint.a, lessThan(spec.sheetTint.a));
      expect(tint, isNot(spec.chromeTint));
    });

    test('pill tint catches light in both themes, never greys out', () {
      // 选中态靠「受光」不靠「压暗」：白色页面上任何压暗都会被读成一颗灰色药丸（实测
      // 压 13% 时 L=199 而底栏 247，用户否掉了）。两个主题同向 —— 往白里提。
      for (final brightness in Brightness.values) {
        final spec = LiquidGlassSpec.resolve(
          palette: AppColorPalette.monochrome,
          brightness: brightness,
        );
        final bar = Color.alphaBlend(spec.chromeTint, spec.wallpaperBase);
        final delta =
            LiquidGlassTabPill.pillTintFor(spec).computeLuminance() -
            bar.computeLuminance();
        if (brightness == Brightness.dark) {
          expect(delta, greaterThan(0.06), reason: '深色里明显提亮，才凸得起');
        } else {
          expect(delta, greaterThanOrEqualTo(0.0), reason: '浅色绝不能再压暗');
        }
      }

      final light = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.light,
      );
      expect(
        LiquidGlassTabPill.pillTintFor(light).computeLuminance(),
        greaterThan(0.9),
        reason: '浅色胶囊必须是一块受光白片，不是灰芯片',
      );
    });

    testWidgets('pill wrapping the content is symmetric in the slot', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: Scaffold(
            bottomNavigationBar: LiquidGlassNavBar(
              selectedIndex: 0,
              height: 56,
              iconSize: 20,
              labelSize: 11,
              children: const <Widget>[
                Expanded(child: Text('A')),
                Expanded(child: Text('B')),
              ],
            ),
          ),
        ),
      );

      final positioned = tester.widget<AnimatedPositioned>(
        find.descendant(
          of: find.byType(LiquidGlassNavBar),
          matching: find.byType(AnimatedPositioned),
        ),
      );
      final band = 20 + 3 + 11 * 1.3 + 5 * 2;

      expect(positioned.top! + positioned.bottom!, closeTo(56 - band, 0.001));
      // 整块内容居中 ⇒ 胶囊上下留白相等。
      expect(positioned.top!, closeTo(positioned.bottom!, 0.001));
    });

    testWidgets('capsule shares the row padding with the nav items', (
      tester,
    ) async {
      // 800 − 底栏左右 margin 10 = 780 面板宽；innerPadding 4 → 槽位从 4 开始。
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: Scaffold(
            bottomNavigationBar: LiquidGlassNavBar(
              selectedIndex: 0,
              height: 56,
              innerPadding: const EdgeInsets.symmetric(horizontal: 4),
              children: const <Widget>[
                Expanded(child: Text('A')),
                Expanded(child: Text('B')),
              ],
            ),
          ),
        ),
      );

      const stackWidth = 780.0;
      final slot = (stackWidth - 8) / 2;
      final positioned = tester.widget<AnimatedPositioned>(
        find.descendant(
          of: find.byType(LiquidGlassNavBar),
          matching: find.byType(AnimatedPositioned),
        ),
      );
      final capsuleCenter =
          (positioned.left! + (stackWidth - positioned.right!)) / 2;

      // 槽位若按整宽等分，首槽胶囊会偏左 innerPadding/2 = 2 逻辑px（两端最明显）。
      expect(positioned.left, 4 + 7);
      expect(capsuleCenter, closeTo(4 + slot / 2, 0.001));
    });

    testWidgets('icon scope lifts the pill onto the icon', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: Scaffold(
            bottomNavigationBar: LiquidGlassNavBar(
              selectedIndex: 0,
              height: 56,
              scope: LiquidGlassPillScope.icon,
              iconSize: 20,
              labelSize: 11,
              children: const <Widget>[
                Expanded(child: Text('A')),
                Expanded(child: Text('B')),
              ],
            ),
          ),
        ),
      );

      final positioned = tester.widget<AnimatedPositioned>(
        find.descendant(
          of: find.byType(LiquidGlassNavBar),
          matching: find.byType(AnimatedPositioned),
        ),
      );

      // 上方留白小于下方：胶囊贴着图标，而不是整槽居中。
      expect(positioned.top!, lessThan(positioned.bottom!));
    });
  });

  group('chrome blur budget', () {
    testWidgets('nav bar shares one grouped backdrop filter', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: LiquidGlassBackdrop(
            enabled: true,
            child: Scaffold(
              body: const SizedBox.expand(),
              bottomNavigationBar: LiquidGlassNavBar(
                selectedIndex: 1,
                height: 56,
                children: const <Widget>[
                  Expanded(child: Text('A')),
                  Expanded(child: Text('B')),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropGroup), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
    });

    testWidgets('reduced rendering profile drops the blur', (tester) async {
      LiquidGlassProfile.debugForceBlurOff = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: LiquidGlassBackdrop(
            enabled: true,
            child: Scaffold(
              body: const SizedBox.expand(),
              bottomNavigationBar: LiquidGlassNavBar(
                height: 56,
                children: const <Widget>[Expanded(child: Text('A'))],
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('A'), findsOneWidget);
    });

    testWidgets('high contrast weakens blur sigma through the profile', (
      tester,
    ) async {
      late LiquidGlassSpec resolved;

      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(),
          home: MediaQuery(
            data: const MediaQueryData(highContrast: true),
            child: Builder(
              builder: (context) {
                resolved = LiquidGlassTheme.maybeOf(context)!;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(resolved.blurSigma, 0);
    });
  });

  group('dark skin', () {
    testWidgets('dark scope keeps text on frosted panels', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _glass(brightness: Brightness.dark),
          home: const Scaffold(
            body: LiquidGlassScope(
              enabled: true,
              child: AppSectionCard(title: 'Group', child: Text('row')),
            ),
          ),
        ),
      );

      expect(find.text('row'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
