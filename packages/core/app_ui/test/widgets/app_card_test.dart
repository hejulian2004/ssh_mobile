import 'dart:math' show pow;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_test/flutter_test.dart';

import 'package:app_ui/app_ui.dart';

/// 只替换底板绘制的假皮肤：用于验证新卡片接管后**几何完全不变**。
class _PlateSkin extends AppSurfaceStyle {
  @override
  Widget? cardSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    return DecoratedBox(
      key: const ValueKey('skin-card'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: const Color(0x01010101),
      ),
      child: child,
    );
  }
}

ThemeData _theme(AppSurfaceStyle? style) {
  final base = AppTheme.lightThemeFor();
  if (style == null) return base;
  return base.copyWith(
    extensions: [
      ...base.extensions.values.where(
        (existing) => existing is! AppSurfaceStyleExtension,
      ),
      AppSurfaceStyleExtension(style: style),
    ],
  );
}

Widget _host(Widget child, {AppSurfaceStyle? skin}) {
  return MaterialApp(
    theme: _theme(skin),
    home: Scaffold(
      body: SizedBox(width: 420, child: SingleChildScrollView(child: child)),
    ),
  );
}

int _widgetSpanCount(InlineSpan span) {
  var count = span is WidgetSpan ? 1 : 0;
  if (span is TextSpan) {
    for (final child in span.children ?? const <InlineSpan>[]) {
      count += _widgetSpanCount(child);
    }
  }
  return count;
}

// 只取 AppCard 自己那层 Semantics（Scaffold/Material 也会引入语义节点）。
Finder _cardSemantics(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

// 直接断言卡片自己声明的语义属性（避开 SDK 已弃用的 flags 位图 API）。
SemanticsProperties _propsOf(WidgetTester tester, String label) =>
    tester.widget<Semantics>(_cardSemantics(label)).properties;

const _dotKey = ValueKey('app-status-dot');

/// 本主题的墨色本身就带一点冷调（`#171923`），所以不能拿「三通道极差」当
/// 「有没有上色」的尺子。正确的判据是：状态通道只能等于主题墨色加透明度，
/// 不许另取一个色相。
bool _isInkOnly(Color color, Color ink) =>
    color.r == ink.r && color.g == ink.g && color.b == ink.b;

/// 色相强度 = 三通道极差 / 最大通道，用于确认 error 确实带色。
double _chroma(Color color) {
  final maxV = color.r > color.g
      ? (color.r > color.b ? color.r : color.b)
      : (color.g > color.b ? color.g : color.b);
  final minV = color.r < color.g
      ? (color.r < color.b ? color.r : color.b)
      : (color.g < color.b ? color.g : color.b);
  return maxV <= 0 ? 0 : (maxV - minV) / maxV;
}

/// WCAG 相对亮度：用于断言深色下面与页面底之间存在**可见**明度差。
double _cardLuminance(Color color) {
  double channel(double v) =>
      v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.5).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

void main() {
  final shell = find.byKey(const ValueKey('app-card-shell'));
  final rail = find.byKey(const ValueKey('app-card-rail'));

  ShapeDecoration shellDecoration(WidgetTester tester) {
    final container = tester.widget<AnimatedContainer>(shell);
    return container.decoration! as ShapeDecoration;
  }

  BorderSide shellSide(WidgetTester tester) =>
      (shellDecoration(tester).shape as AppContinuousBorder).side;

  testWidgets('density changes geometry but never the title size', (
    tester,
  ) async {
    Widget card(AppCardDensity density) => _host(
      AppCard(
        title: 'Connection',
        subtitle: 'root@demo.invalid:22',
        density: density,
        child: const SizedBox(height: 24),
      ),
    );

    final heights = <double>[];
    for (final density in AppCardDensity.values) {
      await tester.pumpWidget(card(density));
      await tester.pumpAndSettle();
      heights.add(tester.getSize(shell).height);

      final title = tester.widget<Text>(find.text('Connection'));
      expect(title.style?.fontSize, 15, reason: '卡片标题必须锁在 sectionTitle，不随密度漂移');
      final subtitle = tester.widget<Text>(find.text('root@demo.invalid:22'));
      expect(subtitle.style?.fontSize, 12);
    }

    expect(heights[0], lessThan(heights[1]));
    expect(heights[1], lessThan(heights[2]));
  });

  testWidgets(
    'variant decides the container: groups get a frame, panels do not',
    (tester) async {
      for (final entry in const {
        AppCardVariant.group: true,
        AppCardVariant.tile: true,
        AppCardVariant.panel: false,
        AppCardVariant.list: false,
      }.entries) {
        await tester.pumpWidget(
          _host(
            AppCard(
              variant: entry.key,
              title: 'Frame',
              child: const SizedBox(height: 12),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final decoration = shellDecoration(tester);
        expect(shellSide(tester), BorderSide.none, reason: '少线原则：任何角色都不画容器描边');
        final hasElevation = tester.any(
          find.byKey(const ValueKey('app-card-elevation')),
        );
        if (entry.value) {
          expect(decoration.color, isNotNull, reason: '${entry.key} 要有自己的内容面');
          expect(
            hasElevation,
            isTrue,
            reason: '${entry.key} 靠一层紧阴影与页面分层，而不是描边',
          );
        } else {
          expect(
            decoration.color,
            Colors.transparent,
            reason: '${entry.key} 不画容器盒子，层次靠留白',
          );
          expect(hasElevation, isFalse);
        }
      }
    },
  );

  testWidgets(
    'tile titles step down to body weight, containers keep sectionTitle',
    (tester) async {
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              AppCard(
                variant: AppCardVariant.tile,
                title: 'tile entry',
                child: const SizedBox.shrink(),
              ),
              AppCard(title: 'group block', child: const SizedBox.shrink()),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.text('tile entry')).style?.fontSize, 14);
      expect(tester.widget<Text>(find.text('group block')).style?.fontSize, 15);
    },
  );

  testWidgets('status rail carries state; selection thickens the rail', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppCard(
          variant: AppCardVariant.tile,
          title: 'demo',
          status: AppCardStatus.connected,
          child: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final railBox = tester.widget<ColoredBox>(
      find.descendant(of: rail, matching: find.byType(ColoredBox)),
    );
    final context = tester.element(rail);
    expect(
      railBox.color,
      AppCardStatusTone.of(context, AppCardStatus.connected).rail,
    );
    expect(
      _isInkOnly(railBox.color, Theme.of(context).colorScheme.onSurface),
      isTrue,
      reason: '黑白灰基调下「已连接」只是更深的墨，不得另取色相',
    );
    expect(tester.getSize(rail).width, 3);

    await tester.pumpWidget(
      _host(
        AppCard(
          variant: AppCardVariant.tile,
          title: 'demo',
          status: AppCardStatus.connected,
          selected: true,
          child: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, 4, reason: '选中靠轨道加粗，不是加边框宽度');
    expect(
      shellSide(tester).color,
      AppTheme.lightThemeFor().colorScheme.primary.withValues(alpha: 0.45),
    );
  });

  testWidgets('status scale is achromatic except error, in every palette', (
    tester,
  ) async {
    // 黑白灰是本应用的基调：状态强度只走明度，warning 靠空心环，
    // 只有 error 允许出现色相。配色强调色不得混进状态通道。
    for (final palette in AppColorPalette.values) {
      for (final brightness in Brightness.values) {
        final theme = brightness == Brightness.light
            ? AppTheme.lightThemeFor(palette: palette)
            : AppTheme.darkThemeFor(palette: palette);
        await tester.pumpWidget(
          MaterialApp(
            // 主题切换默认走 AnimatedTheme 过渡，只 pump 一帧时树里还是上一个
            // 主题，会把上一轮的墨色当成断言基准。
            themeAnimationDuration: Duration.zero,
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  for (final status in AppCardStatus.values)
                    AppCard(
                      variant: AppCardVariant.tile,
                      title: status.name,
                      status: status,
                      child: const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final ink = theme.colorScheme.onSurface;
        for (final status in AppCardStatus.values) {
          final tone = AppCardStatusTone.of(
            tester.element(find.text(status.name)),
            status,
          );
          if (status == AppCardStatus.error) {
            expect(
              _chroma(tone.rail),
              greaterThan(0.25),
              reason: '${palette.name}/${brightness.name} 下 error 必须带色相',
            );
            expect(_isInkOnly(tone.rail, ink), isFalse);
            expect(tone.rail, tone.dot);
            expect(tone.label, tone.rail);
          } else {
            expect(
              _isInkOnly(tone.rail, ink),
              isTrue,
              reason: '$status 在 ${palette.name}/${brightness.name} 下不得染色',
            );
            expect(_isInkOnly(tone.dot, ink), isTrue);
            expect(_isInkOnly(tone.label, ink), isTrue);
          }
          expect(tone.filled, status != AppCardStatus.warning);
          expect(tone.pulse, status == AppCardStatus.connecting);
        }

        // 明度阶梯：idle 最浅，connected 最深（error 除外，它走色相）。
        double railAlpha(AppCardStatus status) => AppCardStatusTone.of(
          tester.element(find.text(status.name)),
          status,
        ).rail.a;

        expect(
          railAlpha(AppCardStatus.idle),
          lessThan(railAlpha(AppCardStatus.connecting)),
        );
        expect(
          railAlpha(AppCardStatus.connecting),
          lessThan(railAlpha(AppCardStatus.connected)),
        );
      }
    }
  });

  testWidgets('warning reads as a hollow ring, connected as a solid dot', (
    tester,
  ) async {
    Widget dot(AppCardStatus status) =>
        _host(AppStatusDot(status: status, label: status.name));

    await tester.pumpWidget(dot(AppCardStatus.connected));
    await tester.pump();
    final solid = tester.widget<DecoratedBox>(find.byKey(_dotKey));
    expect(solid.decoration, isA<BoxDecoration>());
    expect((solid.decoration as BoxDecoration).border, isNull);

    await tester.pumpWidget(dot(AppCardStatus.warning));
    await tester.pump();
    final ring = tester.widget<DecoratedBox>(find.byKey(_dotKey));
    expect(
      (ring.decoration as BoxDecoration).border,
      isNotNull,
      reason: '不用彩色也要能看出 warning',
    );
  });

  testWidgets('tappable cards hit across the whole body, not only the header', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        AppCard(
          variant: AppCardVariant.tile,
          title: 'demo',
          onTap: () => taps++,
          child: const SizedBox(height: 64, width: double.infinity),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final box = tester.getSize(shell);
    expect(box.height, greaterThan(64));
    // 点卡片底部（远离 header 的内容区）也必须命中。
    await tester.tapAt(tester.getBottomLeft(shell) + const Offset(60, -6));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('static cards stay inert: no ink, no button semantics', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(AppCard(title: 'Static', child: const SizedBox(height: 24))),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InkWell), findsNothing);

    expect(_propsOf(tester, 'Static').button, isNot(true));
  });

  testWidgets('selection is announced and tinted, not recoloured wholesale', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppCard(
          variant: AppCardVariant.tile,
          title: 'demo',
          selected: true,
          onTap: () {},
          child: const SizedBox(height: 12),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final properties = _propsOf(tester, 'demo');
    expect(properties.selected, isTrue);
    expect(properties.button, isTrue);

    final tint = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('app-card-selected')),
    );
    expect(
      tint.color,
      AppTheme.lightThemeFor().colorScheme.primary.withValues(alpha: 0.10),
    );
  });

  testWidgets('skin seam takes over the plate without moving anything', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppCard(
          title: 'Skinned',
          subtitle: 'subtitle',
          child: const SizedBox(height: 40),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final plainSize = tester.getSize(shell);

    await tester.pumpWidget(
      _host(
        AppCard(
          title: 'Skinned',
          subtitle: 'subtitle',
          child: const SizedBox(height: 40),
        ),
        skin: _PlateSkin(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('skin-card')), findsOneWidget);
    // 底板换了，卡片外部尺寸一个像素都不许动。
    expect(tester.getSize(find.byKey(const ValueKey('skin-card'))), plainSize);
    expect(find.byKey(const ValueKey('app-card-rail')), findsNothing);
  });

  testWidgets('endpoint renders fields separately in tabular monospace', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AppEndpointText(host: 'demo.invalid', user: 'root', port: 22),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('root'), findsOneWidget);
    expect(find.text('demo.invalid'), findsOneWidget);
    expect(find.text(':22'), findsOneWidget);

    final host = tester.widget<Text>(find.text('demo.invalid'));
    expect(host.style?.fontFamily, 'monospace');
    expect(
      host.style?.fontFeatures,
      contains(FontFeature.tabularFigures()),
      reason: '主机/端口要能竖向对齐',
    );
  });

  testWidgets('meta strip separates cells with hairlines, not bullet text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AppMetaStrip(
          items: [
            AppMetaItem('windows', '3'),
            AppMetaItem('uptime', '4d02h'),
            AppMetaItem('last', '12:04'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rich = tester.widget<RichText>(find.byType(RichText).first);
    final text = (rich.text as TextSpan).toPlainText();
    expect(text, contains('windows'));
    expect(text, contains('4d02h'));
    expect(text, isNot(contains('·')), reason: '分隔是 1px 发丝线，不是中点字符串');
    expect(
      _widgetSpanCount(rich.text as TextSpan),
      2,
      reason: '3 个元数据格之间正好 2 条竖向发丝线',
    );
  });

  testWidgets('actions sit right-aligned behind a structural hairline', (
    tester,
  ) async {
    final theme = AppTheme.lightThemeFor();
    await tester.pumpWidget(
      _host(
        AppCard(
          title: 'Server',
          actions: AppCardActions(
            children: [
              TextButton(onPressed: () {}, child: const Text('New window')),
            ],
          ),
          child: const SizedBox(height: 24),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final divider = tester.widget<Divider>(find.byType(Divider).first);
    expect(
      divider.color,
      theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
    );

    final cardRight = tester.getRect(shell).right;
    final actionRight = tester.getRect(find.byType(TextButton)).right;
    expect(cardRight - actionRight, lessThan(20));
  });

  testWidgets('rows container divides rows and guarantees touch height', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppCard.rows(
          title: 'Sessions',
          rows: [
            AppCardRow(title: 'win-1', subtitle: 'bash'),
            AppCardRow(title: 'win-2', subtitle: 'zsh'),
            AppCardRow(title: 'win-3', subtitle: 'fish'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Divider), findsNWidgets(2));
    for (final label in ['win-1', 'win-2', 'win-3']) {
      final rowSize = tester.getSize(
        find.ancestor(of: find.text(label), matching: find.byType(AppCardRow)),
      );
      expect(
        rowSize.height,
        greaterThanOrEqualTo(44),
        reason: '行高必须保证 44dp 触控热区（AGENTS §12）',
      );
    }
  });

  testWidgets('rows keep their geometry when framed as a group', (
    tester,
  ) async {
    Widget card(AppCardVariant variant) => _host(
      AppCard.rows(
        variant: variant,
        title: 'Settings',
        rows: [
          AppCardRow(title: 'row-a'),
          AppCardRow(title: 'row-b'),
        ],
      ),
    );

    await tester.pumpWidget(card(AppCardVariant.group));
    await tester.pumpAndSettle();
    expect(
      shellDecoration(tester).color,
      isNotNull,
      reason: '设置类分组要有可辨内容面，不能和页面底糊成一片',
    );
    expect(
      find.byKey(const ValueKey('app-card-elevation')),
      findsOneWidget,
      reason: '分层靠一层紧阴影，不再靠描边',
    );
    final groupedRow = tester.getSize(
      find.ancestor(of: find.text('row-a'), matching: find.byType(AppCardRow)),
    );

    await tester.pumpWidget(card(AppCardVariant.list));
    await tester.pumpAndSettle();
    expect(shellSide(tester), BorderSide.none);
    final bareRow = tester.getSize(
      find.ancestor(of: find.text('row-a'), matching: find.byType(AppCardRow)),
    );
    expect(groupedRow, bareRow, reason: '换容器角色不许改行规格');
  });

  testWidgets('meta strip wraps instead of eating values', (tester) async {
    Widget strip(int maxLines) => _host(
      SizedBox(
        width: 240,
        child: AppMetaStrip(
          maxLines: maxLines,
          items: const [
            AppMetaItem('CPU', '12 %'),
            AppMetaItem('MEM', '1.4 / 8 GiB'),
            AppMetaItem('DISK', '62 %'),
            AppMetaItem('LOAD', '0.28 0.31 0.35'),
          ],
        ),
      ),
    );

    await tester.pumpWidget(strip(1));
    await tester.pumpAndSettle();
    final oneLine = tester.getSize(find.byType(RichText).first).height;

    await tester.pumpWidget(strip(2));
    await tester.pumpAndSettle();
    final twoLines = tester.getSize(find.byType(RichText).first).height;

    expect(
      twoLines,
      greaterThan(oneLine),
      reason: '窄卡片里元数据宁可折行，也不把 LOAD 值截成省略号',
    );
  });

  testWidgets('static dots keep the tone alpha; only the pulse modulates it', (
    tester,
  ) async {
    // 呼吸动画的 alpha 系数过去无条件生效，静态点被压到 35%，
    // 真机上「已连接」反而比「连接中」更浅。明度阶梯必须在绘制结果上成立。
    Widget dot(AppCardStatus status) => _host(AppStatusDot(status: status));

    BoxDecoration paint(WidgetTester tester) =>
        tester.widget<DecoratedBox>(find.byKey(_dotKey)).decoration
            as BoxDecoration;

    await tester.pumpWidget(dot(AppCardStatus.connected));
    await tester.pump();
    final connected = paint(tester).color!;
    expect(
      connected,
      AppCardStatusTone.of(
        tester.element(find.byKey(_dotKey)),
        AppCardStatus.connected,
      ).dot,
      reason: '静态点必须按标度原色绘制，不许被动画系数稀释',
    );

    await tester.pumpWidget(dot(AppCardStatus.idle));
    await tester.pump();
    expect(
      paint(tester).color!.a,
      lessThan(connected.a),
      reason: 'idle 必须比 connected 浅，明度阶梯才是读得出的',
    );

    await tester.pumpWidget(dot(AppCardStatus.connecting));
    await tester.pump();
    final connecting = paint(tester).color!.a;
    final toneAlpha = AppCardStatusTone.of(
      tester.element(find.byKey(_dotKey)),
      AppCardStatus.connecting,
    ).dot.a;
    expect(
      connecting,
      inInclusiveRange(toneAlpha * 0.55, toneAlpha),
      reason: '呼吸只在该档标度内调制，峰值不许超过 connected 之外档位',
    );
  });

  testWidgets(
    'the card-style switch flips AppSectionCard without touching call sites',
    (tester) async {
      // 新旧切换必须发生在旧组件内部：调用点一行不改，页面整体翻面。
      Widget host(AppUiStyle style) => MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: AppTheme.lightThemeFor().copyWith(
          extensions: [AppUiStyleExtension(style)],
        ),
        home: const Scaffold(
          body: AppSectionCard(
            title: 'Servers',
            subtitle: '3 saved',
            trailing: Text('badge'),
            child: Text('body'),
          ),
        ),
      );

      await tester.pumpWidget(host(AppUiStyle.legacy));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget, reason: '默认必须还是旧绘制');
      expect(find.byKey(const ValueKey('app-card-shell')), findsNothing);

      await tester.pumpWidget(host(AppUiStyle.redesigned));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-card-shell')), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      expect(find.text('Servers'), findsOneWidget);
      expect(find.text('3 saved'), findsOneWidget);
      expect(find.text('badge'), findsOneWidget);
      expect(find.text('body'), findsOneWidget);
    },
  );

  testWidgets('flipping the switch keeps title semantics and tap working', (
    tester,
  ) async {
    var taps = 0;
    Widget host(AppUiStyle style) => MaterialApp(
      themeAnimationDuration: Duration.zero,
      theme: AppTheme.lightThemeFor().copyWith(
        extensions: [AppUiStyleExtension(style)],
      ),
      home: Scaffold(
        body: AppSectionCard(
          title: 'Advanced',
          expanded: true,
          onHeaderTap: () => taps++,
          child: const Text('body'),
        ),
      ),
    );

    await tester.pumpWidget(host(AppUiStyle.redesigned));
    await tester.pumpAndSettle();

    final properties = _propsOf(tester, 'Advanced');
    expect(properties.button, isTrue);
    expect(properties.expanded, isTrue, reason: '折叠态语义不许在切换后丢失（读屏要靠它）');
    expect(find.byIcon(Icons.expand_less_rounded), findsOneWidget);

    await tester.tapAt(
      tester.getBottomLeft(find.byType(AppSectionCard)) + const Offset(60, -6),
    );
    await tester.pumpAndSettle();
    expect(taps, 1, reason: '整块可点是新体系的行为');
  });

  testWidgets(
    'fewer lines: no border by default, elevation does the separating',
    (tester) async {
      // 新界面体系：容器不描边，层次靠底色差 + 一层紧阴影（不是弥散大阴影）。
      await tester.pumpWidget(
        _host(const AppCard(title: 'web-01', child: Text('body'))),
      );
      await tester.pumpAndSettle();

      final shell =
          tester
                  .widget<AnimatedContainer>(
                    find.byKey(const ValueKey('app-card-shell')),
                  )
                  .decoration!
              as ShapeDecoration;
      expect(shell.shape, isA<AppContinuousBorder>());
      expect(
        (shell.shape as AppContinuousBorder).side,
        BorderSide.none,
        reason: '默认不许再画四边描边',
      );
      expect(shell.color, isNotNull, reason: '内容面要有自己的底色与页面分层');

      final elevation = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('app-card-elevation')),
      );
      final shadows = (elevation.decoration as ShapeDecoration).shadows!;
      expect(shadows, hasLength(1), reason: '只允许一层阴影');
      expect(shadows.single.blurRadius, lessThanOrEqualTo(14));
      expect(shadows.single.color.a, lessThan(0.12), reason: '阴影必须克制');
    },
  );

  testWidgets('dark faces stay distinguishable from the page background', (
    tester,
  ) async {
    // 真机反馈：OLED 纯黑下「无描边 + 底色差」会失效——面与页面都是黑的。
    // 深色必须显式抬一层容器底色，阴影在纯黑上是不起作用的。
    final theme = AppTheme.darkThemeFor(oledDark: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: const AppCard(title: 'web-01', child: Text('body')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shell =
        tester
                .widget<AnimatedContainer>(
                  find.byKey(const ValueKey('app-card-shell')),
                )
                .decoration!
            as ShapeDecoration;
    final face = shell.color!;
    final background = theme.scaffoldBackgroundColor;
    expect(
      _cardLuminance(face) - _cardLuminance(background),
      greaterThan(0.004),
      reason: '深色下面与页面底没有可见明度差就等于没有分层',
    );
    expect(find.text('web-01'), findsOneWidget);
  });

  testWidgets('one radius tier across roles so the gaps read evenly', (
    tester,
  ) async {
    // iOS 规则：容器只有一档半径。角色差异靠阴影与留白表达；
    // 两档半径会让卡片之间的空隙看着不均匀。
    for (final variant in AppCardVariant.values) {
      await tester.pumpWidget(
        _host(
          AppCard(variant: variant, title: 'web-01', child: const Text('body')),
        ),
      );
      await tester.pumpAndSettle();
      final shell =
          tester
                  .widget<AnimatedContainer>(
                    find.byKey(const ValueKey('app-card-shell')),
                  )
                  .decoration!
              as ShapeDecoration;
      expect(
        (shell.shape as AppContinuousBorder).radius,
        AppTheme.radiusLarge,
        reason: '$variant 必须与其余角色共用同一档容器半径',
      );
    }
  });

  testWidgets('corners are continuous, not circular', (tester) async {
    // iOS 的辨识点：曲率从直边平滑长到最大，同半径下比普通圆角更饱满。
    // 可验证的等价性质：同半径下超椭圆面积大于普通圆角矩形。
    const rect = Rect.fromLTWH(0, 0, 200, 90);
    const radius = 12.0;
    double areaOf(Path path) {
      var area = 0.0;
      for (final metric in path.computeMetrics()) {
        final points = <Offset>[];
        for (var d = 0.0; d < metric.length; d += metric.length / 400) {
          final tangent = metric.getTangentForOffset(d);
          if (tangent != null) points.add(tangent.position);
        }
        for (var i = 0; i < points.length; i++) {
          final a = points[i], b = points[(i + 1) % points.length];
          area += a.dx * b.dy - b.dx * a.dy;
        }
      }
      return area.abs() / 2;
    }

    final continuous = areaOf(
      const AppContinuousBorder(radius: radius).getOuterPath(rect),
    );
    final circular = areaOf(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ).getOuterPath(rect),
    );
    expect(continuous, greaterThan(circular), reason: '连续曲率应当比普通圆角更饱满，否则等于没换');
  });

  testWidgets('idle draws no rail: the most repeated vertical line goes away', (
    tester,
  ) async {
    Widget card(AppCardStatus status) => _host(
      AppCard(status: status, title: 'web-01', child: const Text('body')),
    );

    await tester.pumpWidget(card(AppCardStatus.idle));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-card-rail')), findsNothing);

    await tester.pumpWidget(card(AppCardStatus.connected));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-card-rail')),
      findsOneWidget,
      reason: '轨道只用来标记真正的事件态',
    );
  });

  testWidgets('legacy section card is untouched by the new system', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppSectionCard(
          title: 'Legacy',
          subtitle: 'still the old plate',
          child: const SizedBox(height: 12),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Card), findsOneWidget);
    expect(find.byKey(const ValueKey('app-card-shell')), findsNothing);
    final legacyTitle = tester.widget<Text>(find.text('Legacy'));
    expect(
      legacyTitle.style?.fontSize,
      14,
      reason: '旧卡片的 14 号标题必须保持原样，新体系是并行新增',
    );
  });

  testWidgets('the switch drops the hairline above card actions', (
    tester,
  ) async {
    // 卡片内动作区上方那条线是 §15 的「第三处线」：新体系用留白分隔，
    // 且留白补上线的 1px，几何不跳——只少一条线，不许顺手动版式。
    Widget host(AppUiStyle style) => MaterialApp(
      themeAnimationDuration: Duration.zero,
      theme: AppTheme.lightThemeFor().copyWith(
        extensions: [AppUiStyleExtension(style)],
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: AppCard(
              variant: AppCardVariant.group,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: const [
                  Text('web-01'),
                  AppCardActions(children: [Text('新建终端窗口')]),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(host(AppUiStyle.legacy));
    await tester.pumpAndSettle();
    expect(find.byType(Divider), findsOneWidget, reason: '旧卡片的分隔线不许被动');
    final legacyHeight = tester.getSize(find.byType(AppCard)).height;

    await tester.pumpWidget(host(AppUiStyle.redesigned));
    await tester.pumpAndSettle();
    expect(find.byType(Divider), findsNothing, reason: '少线：动作区靠留白分隔');
    expect(find.text('新建终端窗口'), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppCard)).height,
      closeTo(legacyHeight, 0.01),
      reason: '去线不许造成卡片高度跳变',
    );
  });
}
