import 'dart:math' show pow;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';

double _luminance(Color color) {
  double channel(double v) =>
      v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.5).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

void main() {
  // 这套组件主题只服务「没走 AppCard 的存量 Material 组件」：
  // 一处注入让全仓裸 Card 落在同一规范上，legacy 不注入因此旧界面不变。

  test('card faces use the one-tier continuous radius', () {
    final theme = AppTheme.lightThemeFor();
    final card = AppUiComponentTheme.cardTheme(theme.colorScheme);
    final shape = card.shape!;
    expect(shape, isA<AppContinuousBorder>());
    expect(
      (shape as AppContinuousBorder).radius,
      AppTheme.radiusLarge,
      reason: '全站一档：卡片半径不随角色变化，空隙才看着均匀',
    );
    expect(shape.side, BorderSide.none, reason: '少线：容器不描边');
  });

  test('card faces never take the M3 primary surface tint', () {
    final light = AppTheme.lightThemeFor().colorScheme;
    final card = AppUiComponentTheme.cardTheme(light);
    expect(
      card.surfaceTintColor,
      Colors.transparent,
      reason: '黑白灰基调：elevation 不许用 primary 给表面染色',
    );
    expect(card.elevation, 0, reason: '层次交给底色差，不靠弥散阴影');
    expect(card.color, light.surface);
  });

  test('dark card faces stay distinguishable from the page background', () {
    final theme = AppTheme.darkThemeFor(oledDark: true);
    final card = AppUiComponentTheme.cardTheme(theme.colorScheme);
    // Material 默认取 surfaceContainerLow，在 OLED 纯黑下与页面底同为黑色。
    expect(
      _luminance(card.color!) - _luminance(theme.scaffoldBackgroundColor),
      greaterThan(0.004),
      reason: '深色下没有可见明度差就等于没有分层',
    );
  });

  test(
    'the only remaining line is a hair line, lighter than Material default',
    () {
      final scheme = AppTheme.lightThemeFor().colorScheme;
      final divider = AppUiComponentTheme.dividerTheme(scheme);
      expect(divider.thickness, 1);
      expect(
        divider.color!.a,
        lessThanOrEqualTo(0.6),
        reason: '剩余的线只保留发丝一档，且要比 Material 默认更轻',
      );
      expect(divider.color, scheme.outlineVariant.withValues(alpha: 0.55));
    },
  );

  test('the redesigned bar centers the page title like iOS', () {
    final base = AppTheme.lightThemeFor();
    // 旧主题：左对齐、16/w600 的自定义标题。
    expect(base.appBarTheme.centerTitle, isFalse);
    expect(base.appBarTheme.titleTextStyle?.fontSize, 16);

    final bar = AppUiComponentTheme.appBarTheme(base);
    expect(bar.centerTitle, isTrue, reason: 'iOS 的顶栏标题居中');
    expect(
      bar.titleTextStyle,
      AppTypography.fromTheme(base).pageTitle,
      reason: '标题走 pageTitle 令牌，不在组件主题里另立字号',
    );
    expect(bar.titleTextStyle?.fontSize, 20);
  });

  test('the redesigned bar inherits every other bar property unchanged', () {
    final base = AppTheme.darkThemeFor();
    final legacy = base.appBarTheme;
    final bar = AppUiComponentTheme.appBarTheme(base);
    // 只改「居左→居中 + 标题字号」，其余（含状态栏 overlay）必须原样继承。
    expect(bar.backgroundColor, legacy.backgroundColor);
    expect(bar.foregroundColor, legacy.foregroundColor);
    expect(bar.elevation, legacy.elevation);
    expect(bar.scrolledUnderElevation, legacy.scrolledUnderElevation);
    expect(bar.surfaceTintColor, legacy.surfaceTintColor);
    expect(bar.shadowColor, legacy.shadowColor);
    expect(bar.systemOverlayStyle, legacy.systemOverlayStyle);
    expect(bar.iconTheme, legacy.iconTheme);
    expect(bar.actionsIconTheme, legacy.actionsIconTheme);
  });

  // Chip：少线之后，可见性必须完全交给底色与明度差。
  test('the redesigned chip drops its outline', () {
    final base = AppTheme.lightThemeFor();
    expect(
      (base.chipTheme.side as BorderSide).width,
      1,
      reason: '旧 chip 的 1px 描边不许被削弱',
    );
    final chip = AppUiComponentTheme.chipTheme(base);
    expect(chip.side, BorderSide.none, reason: '少线：chip 不描边');
    expect(
      (chip.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
      reason: 'chip 不是容器，仍用 radiusSmall 一档',
    );
    expect(chip.labelStyle, base.chipTheme.labelStyle);
    expect(chip.padding, base.chipTheme.padding);
  });

  test('outline-free chips stay visible and keep luminance-ordered states', () {
    for (final base in [
      AppTheme.lightThemeFor(),
      AppTheme.darkThemeFor(),
      AppTheme.darkThemeFor(oledDark: true),
    ]) {
      final chip = AppUiComponentTheme.chipTheme(base);
      // chip 可能坐在页面底上，也可能坐在内容面上：两种底都要看得见。
      for (final face in [
        base.scaffoldBackgroundColor,
        base.colorScheme.surface,
        base.colorScheme.surfaceContainerHighest,
      ]) {
        final rest = _luminance(Color.alphaBlend(chip.backgroundColor!, face));
        final picked = _luminance(Color.alphaBlend(chip.selectedColor!, face));
        final back = _luminance(face);
        expect(
          (rest - back).abs(),
          greaterThan(0.004),
          reason: '不描边的未选中 chip 在 ${base.brightness} 下仍要看得见',
        );
        expect(
          (picked - back).abs(),
          greaterThan((rest - back).abs()),
          reason: '选中必须比未选中更强（强度走明度）',
        );
      }
    }
  });

  // Material 3 给「选中且有 avatar」的 chip 在 avatar 方块上盖一层圆形遮罩，
  // 再压一个对勾（chip.dart `_paintSelectionOverlay`：遮罩直径 = avatar 布局盒，
  // 本应用里比那个 16px 装饰图标大一整圈）。设置页 / AI 轨迹 / MCP 控制台那些
  // 开关的 avatar 只是装饰图标，于是选中态看着像「图标上糊了一团玻璃」。
  // 新体系的选中本来就只走明度，这层遮罩在 redesigned 下必须整体关掉。
  test(
    'the redesigned chip never stamps Material selection over its avatar',
    () {
      for (final base in [
        AppTheme.lightThemeFor(),
        AppTheme.darkThemeFor(),
        AppTheme.darkThemeFor(oledDark: true),
      ]) {
        // 对照基线：既有主题从没管过这个属性，Material 默认就会画遮罩 + 对勾。
        expect(
          base.chipTheme.showCheckmark,
          isNull,
          reason: 'legacy 必须仍是 Material 默认表现，不随本次改动漂移',
        );

        final chip = AppUiComponentTheme.chipTheme(base);
        expect(chip.showCheckmark, isFalse, reason: '选中只走明度：不许在装饰图标上盖圆盘 + 对勾');
        // 关掉遮罩不许顺手动掉别的：半径、内距、字号仍是既有 chip 规范。
        expect(chip.side, BorderSide.none);
        expect(
          (chip.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
        );
        expect(chip.padding, base.chipTheme.padding);
        expect(chip.labelStyle, base.chipTheme.labelStyle);
      }
    },
  );

  // 只锁主题数值还不够：这里确认这层遮罩确实被**绘制那枚 chip** 收到了
  // （`ChipTheme.of(context)` → `RawChip.showCheckmark`，Material 就是按它决定
  // 画不画遮罩 + 对勾），并留下 legacy 对照。
  testWidgets(
    'the theme value reaches the chip widget that would paint the scrim',
    (tester) async {
      Future<bool?> resolvedWith(ChipThemeData data) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true, chipTheme: data),
            home: Scaffold(
              body: ChoiceChip(
                label: const Text('液态玻璃'),
                avatar: const Icon(Icons.filter_b_and_w_outlined, size: 16),
                selected: true,
                onSelected: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final chip =
            tester
                    .widgetList<Widget>(
                      find.byWidgetPredicate((widget) => widget is RawChip),
                    )
                    .single
                as RawChip;
        return chip.showCheckmark;
      }

      final base = AppTheme.lightThemeFor();
      expect(
        await resolvedWith(base.chipTheme),
        isTrue,
        reason: '既有主题下 Material 把选中遮罩解析为 true（对照基线）',
      );
      expect(
        await resolvedWith(AppUiComponentTheme.chipTheme(base)),
        isFalse,
        reason: '新体系里这枚 chip 必须收不到遮罩',
      );
    },
  );

  // 分段控件：7 处生产调用点（服务器表单 / SFTP 预览 / 端口 / 服务 / 终端键盘…）。
  test('the redesigned segmented control drops outline and separators', () {
    final base = AppTheme.lightThemeFor(palette: AppColorPalette.indigo);
    const unselected = <WidgetState>{};
    const selected = <WidgetState>{WidgetState.selected};
    // 旧主题：每段都描边，相邻描边叠起来就是「段间分隔线」。
    expect(
      base.segmentedButtonTheme.style!.side!.resolve(unselected)!.width,
      1,
      reason: '旧分段控件的描边不许被动',
    );

    final style = AppUiComponentTheme.segmentedButtonTheme(base).style!;
    expect(style.side!.resolve(unselected), BorderSide.none);
    expect(
      style.side!.resolve(selected),
      BorderSide.none,
      reason: '少线：选中段也不留描边',
    );
    expect(
      style.minimumSize!.resolve(unselected),
      base.segmentedButtonTheme.style!.minimumSize!.resolve(unselected),
      reason: '尺寸与触控热区必须继承既有主题',
    );
    expect(
      style.padding!.resolve(unselected),
      base.segmentedButtonTheme.style!.padding!.resolve(unselected),
    );
  });

  test('the redesigned segmented control selects by luminance, not by hue', () {
    // 靛蓝配色下旧主题用 primary 描边 + primary 文字，选中段直接跳出彩色。
    final base = AppTheme.lightThemeFor(palette: AppColorPalette.indigo);
    final legacyInk = base.segmentedButtonTheme.style!.foregroundColor!.resolve(
      const {WidgetState.selected},
    )!;
    expect(
      legacyInk.r - legacyInk.b,
      lessThan(-0.1),
      reason: '旧主题选中段确实是强调色（这是对照基线）',
    );

    final style = AppUiComponentTheme.segmentedButtonTheme(base).style!;
    final ink = style.foregroundColor!.resolve(const {WidgetState.selected})!;
    // 本应用的灰本就带一点冷调（onSurface 通道差 ~0.04），法条要禁的是**强调色**
    // 混进选中态，不是禁掉品牌灰：按「近中性 + 不等于 primary」判定。
    final channels = [ink.r, ink.g, ink.b];
    final spread =
        channels.reduce((a, b) => a > b ? a : b) -
        channels.reduce((a, b) => a < b ? a : b);
    expect(spread, lessThan(0.12), reason: '选中态必须是近中性墨色，不得是调色板的强调色');
    expect(ink, isNot(base.colorScheme.primary));

    for (final themed in [
      AppTheme.lightThemeFor(palette: AppColorPalette.indigo),
      AppTheme.darkThemeFor(palette: AppColorPalette.indigo),
      AppTheme.darkThemeFor(palette: AppColorPalette.indigo, oledDark: true),
    ]) {
      final resolved = AppUiComponentTheme.segmentedButtonTheme(themed).style!;
      final face = themed.colorScheme.surface;
      final rest = _luminance(
        Color.alphaBlend(
          resolved.backgroundColor!.resolve(const <WidgetState>{})!,
          face,
        ),
      );
      final picked = _luminance(
        Color.alphaBlend(
          resolved.backgroundColor!.resolve(const {WidgetState.selected})!,
          face,
        ),
      );
      expect(
        (rest - _luminance(face)).abs(),
        greaterThan(0.002),
        reason: '没有描边后，整条控件轨道仍要看得见',
      );
      expect(
        (picked - _luminance(face)).abs(),
        greaterThan((rest - _luminance(face)).abs()),
        reason: '选中必须比未选中更强',
      );
    }
  });
}
