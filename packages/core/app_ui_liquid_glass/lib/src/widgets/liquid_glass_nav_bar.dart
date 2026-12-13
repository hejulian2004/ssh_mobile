import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid_glass_spec.dart';
import '../liquid_glass_theme.dart';
import 'liquid_glass_panel.dart';

/// 液态玻璃浮岛底栏：共享 backdrop 模糊 + 形变选中药丸。
///
/// 只替换底栏的**容器**：`children` 仍由调用方提供（图标、语义、触控热区、
/// 反馈完全不变），因此切换皮肤不会改变交互结构。
class LiquidGlassNavBar extends StatelessWidget {
  const LiquidGlassNavBar({
    super.key,
    required this.children,
    this.selectedIndex,
    this.height,
    this.margin = const EdgeInsets.fromLTRB(10, 0, 10, 10),
    this.innerPadding = const EdgeInsets.symmetric(horizontal: 4),
    this.iconSize = 24,
    this.labelSize = 12,
    this.iconLabelGap = 3,
    this.scope = LiquidGlassPillScope.content,
    this.contentPadding = 5,
  });

  final List<Widget> children;

  /// 传入时在对应槽位后面绘制液态选中药丸；为 null 表示不绘制。
  final int? selectedIndex;

  final double? height;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry innerPadding;

  /// 导航项的图标尺寸与文字字号：药丸要抱住房图标，就得知道图标块在槽位里的
  /// 垂直位置（调用方用哪套 metrics，这里就传哪一套）。
  final double iconSize;
  final double labelSize;

  /// 图标与文字之间的间距，需与导航项内部一致。
  final double iconLabelGap;

  /// 选中胶囊包住什么：默认连文字一起包。
  final LiquidGlassPillScope scope;

  /// [LiquidGlassPillScope.content] 时内容块上下各留的余量。
  final double contentPadding;

  @override
  Widget build(BuildContext context) {
    final spec = LiquidGlassTheme.maybeOf(context);
    final rowPadding = innerPadding.resolve(
      Directionality.maybeOf(context) ?? TextDirection.ltr,
    );
    final row = SizedBox(
      height: height,
      child: Padding(
        padding: innerPadding,
        child: Row(children: children),
      ),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: margin,
        child: LiquidGlassPanel(
          geometry: AppSurfaceGeometry(radius: spec?.barRadius),
          child: selectedIndex == null
              ? row
              : LiquidGlassTabPill(
                  itemCount: children.length,
                  selectedIndex: selectedIndex!,
                  boxHeight: height,
                  slotPadding: rowPadding,
                  scope: scope,
                  iconSize: iconSize,
                  labelSize: labelSize,
                  iconLabelGap: iconLabelGap,
                  contentPadding: contentPadding,
                  child: row,
                ),
        ),
      ),
    );
  }
}

/// 只包住**图标**的液态选中胶囊（iOS 26 的选中观感）。
///
/// 胶囊是画在导航项**背后**的装饰层：槽位划分、触控热区、图标与文字的位置和
/// 语义都来自 `child`，这里只决定胶囊画在哪、多大。
///
/// 导航项是「图标 + 间距 + 文字」垂直居中排布的，因此：
/// - [LiquidGlassPillScope.content]（默认）把整块包进去，胶囊中心即槽位中心；
///   这种尺寸下必须用对称受光（[LiquidGlassPanel.symmetricSpecular]），否则上亮
///   下暗的渐变会把视觉重心压到下沿，几何居中的胶囊照样看着偏低。
/// - [LiquidGlassPillScope.icon] 只抱图标，纵向中心由 [iconBandCenter] 对齐图标块。
class LiquidGlassTabPill extends StatelessWidget {
  const LiquidGlassTabPill({
    super.key,
    required this.itemCount,
    required this.selectedIndex,
    required this.child,
    this.inset = 7,
    this.boxHeight,
    this.slotPadding = EdgeInsets.zero,
    this.scope = LiquidGlassPillScope.content,
    this.iconSize = 24,
    this.labelSize = 12,
    this.iconLabelGap = 3,
    this.iconPadding = 7,
    this.contentPadding = 4,
  });

  final int itemCount;
  final int selectedIndex;
  final Widget child;

  /// 胶囊左右内缩；纵向由 scope 决定。
  final double inset;

  /// 导航条的**实际**高度。
  ///
  /// Stack 里的 `LayoutBuilder` 拿到的是「可用高度」而不是渲染高度，靠它算纵向
  /// 位置会在松散约束下偏到整屏；因此由知道尺寸的调用方传进来。为 null 时退回
  /// 可用高度（此时只在约束本身是紧的情况下准确）。
  final double? boxHeight;

  /// 导航项所在 Row 的内边距。
  ///
  /// 胶囊和导航项必须在同一套槽位算术里：`Row` 被这层 padding 收窄过，等分槽位
  /// 是从 `padding.left` 开始的。漏掉它，胶囊在首/末槽会整体偏 `padding.horizontal
  /// / 2`（底栏实测 3.2 逻辑px ≈ 8 物理px），中间槽恰好抵消 —— 于是只有两端的
  /// 选中态看着「重心歪一边」，怎么调配色都调不回来。
  final EdgeInsets slotPadding;

  /// 胶囊包住什么：图标+文字，还是只有图标。
  final LiquidGlassPillScope scope;

  final double iconSize;
  final double labelSize;
  final double iconLabelGap;

  /// [LiquidGlassPillScope.icon] 时图标上下各留的余量。
  final double iconPadding;

  /// [LiquidGlassPillScope.content] 时内容块上下各留的余量。
  final double contentPadding;

  /// 字体行高系数：字号到 `Text` 实际占位高度的近似倍率。误差 0.1 只会让胶囊
  /// 中心偏移不到 1px，肉眼不可见。
  static const double _labelLineHeightFactor = 1.3;

  /// 图标块中心相对槽位顶部的距离。
  ///
  /// 内容块放不进槽位时退回几何居中，保证不越界。
  static double iconBandCenter({
    required double height,
    required double iconSize,
    required double labelHeight,
    required double gap,
  }) {
    if (!height.isFinite || height <= 0) return height;
    final block = iconSize + gap + labelHeight;
    if (block >= height) return height / 2;
    return (height - block) / 2 + iconSize / 2;
  }

  /// [LiquidGlassPillScope.icon] 的胶囊高度，以槽位高度为上限。
  static double iconBandHeight({
    required double height,
    required double iconSize,
    required double iconPadding,
  }) {
    final band = iconSize + iconPadding * 2;
    if (!height.isFinite || height <= 0) return band;
    return band < height ? band : height;
  }

  /// [LiquidGlassPillScope.content] 的胶囊高度：整块内容 + 上下余量。
  static double contentBandHeight({
    required double height,
    required double iconSize,
    required double labelHeight,
    required double gap,
    required double contentPadding,
  }) {
    final band = iconSize + gap + labelHeight + contentPadding * 2;
    if (!height.isFinite || height <= 0) return band;
    return band < height ? band : height;
  }

  /// 胶囊底色：**相对底栏受光**的一块浅玻璃，带不透明度下限。
  ///
  /// 三个坑：
  ///  * 先算出底栏此刻**呈现**的颜色再往上推。`chromeTint` 只有很低的 α，直接拿它跟
  ///    强调色混，RGB 会被强调色主导，再抬 α 下限就成了一块深灰芯片（实测 L≈129）。
  ///  * 凸起一律**往白里提**，两个主题同向。浅色档曾经改成「往黑压 13%/7% 以示选中」，
  ///    在白页上读到的就是「一颗灰色药丸」——白色页面上任何压暗都是灰。选中感由这层
  ///    受光 + 那圈发丝描边 + 图标/文字变色共同给，不靠把底色压黑。
  ///  * 底栏自身的玻璃并不均匀：极光偏在一侧，实测同一行左右差约 20 灰阶。胶囊太透
  ///    就会把这份梯度复印过来（实测胶囊内部左 161 → 右 150），墨迹明明居中，重心却
  ///    往暗的一侧倒。因此不透明度固定在下限上。
  static Color pillTintFor(LiquidGlassSpec spec) {
    final dark = spec.brightness == Brightness.dark;
    final bar = Color.alphaBlend(spec.chromeTint, spec.wallpaperBase);
    final raised = Color.lerp(bar, Colors.white, dark ? 0.34 : 0.30)!;
    final tint = Color.lerp(
      raised,
      spec.accent,
      // 强调色只往深色的那层里染一点；浅色的底栏本身已经接近白，混任何比例的深色
      // 强调色都会把「受光白片」拉回灰药丸 —— 强调色在那里只属于图标与文字。
      dark ? 0.16 : 0.0,
    )!.withValues(alpha: _minPillAlpha);
    return tint;
  }

  static const double _minPillAlpha = 0.75;

  /// 胶囊圆角：与底栏圆角**同心**。
  ///
  /// 首/末槽的胶囊就贴在底栏圆角的内侧，两条弧半径不一样看着就是「歪」—— 嵌套圆角
  /// 的规矩是 `内圆角 = 外圆角 − 间距`，这样两条弧处处等距。这里的间距就是胶囊上下
  /// 留白，所以圆角是推出来的，不是拍脑袋定的；同时不超过高度的一半。
  static double pillRadiusFor({
    required double band,
    required double barRadius,
    required double gap,
  }) {
    final concentric = barRadius - gap;
    final half = band / 2;
    final radius = concentric < half ? concentric : half;
    return radius < 0 ? 0 : radius;
  }

  @override
  Widget build(BuildContext context) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null || itemCount <= 0) return child;

    final motion = LiquidGlassTheme.profile(context).motionEnabled;
    final target = selectedIndex.clamp(0, itemCount - 1);
    final scaledLabel = MediaQuery.textScalerOf(context).scale(labelSize);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = boxHeight ?? constraints.maxHeight;
        final slot = width.isFinite && itemCount > 0
            ? (width - slotPadding.horizontal) / itemCount
            : width;
        final slotStart = slotPadding.left;
        final labelHeight = scaledLabel * _labelLineHeightFactor;
        final wrapsContent = scope == LiquidGlassPillScope.content;
        // 整块内容（图标 + 间距 + 文字）本来就垂直居中，所以包住整块时胶囊中心
        // 就是槽位中心；只抱图标时才要单独把中心抬到图标块上。
        final center = wrapsContent
            ? (height.isFinite ? height / 2 : 0.0)
            : iconBandCenter(
                height: height,
                iconSize: iconSize,
                labelHeight: labelHeight,
                gap: iconLabelGap,
              );
        final band = wrapsContent
            ? contentBandHeight(
                height: height,
                iconSize: iconSize,
                labelHeight: labelHeight,
                gap: iconLabelGap,
                contentPadding: contentPadding,
              )
            : iconBandHeight(
                height: height,
                iconSize: iconSize,
                iconPadding: iconPadding,
              );
        // 上下留白就是胶囊与底栏之间的间距，同心圆角由它推出来。
        final gap = height.isFinite ? (height - band) / 2 : 0.0;
        final top = (center - band / 2).clamp(0.0, height > 0 ? height : 0.0);
        final bottom =
            ((height.isFinite ? height : top + band) - center - band / 2).clamp(
              0.0,
              height > 0 ? height : 0.0,
            );

        return Stack(
          children: <Widget>[
            AnimatedPositioned(
              duration: motion
                  ? const Duration(milliseconds: 240)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: slotStart + slot * target + inset,
              right: width - slotStart - slot * (target + 1) + inset,
              top: top,
              bottom: bottom,
              // 胶囊圆角与底栏圆角同心，两条弧才看着是同一套。
              child: LiquidGlassPanel(
                geometry: AppSurfaceGeometry(
                  radius: pillRadiusFor(
                    band: band,
                    barRadius: spec.barRadius,
                    gap: gap,
                  ),
                ),
                finish: GlassFinish(
                  sampling: GlassSampling.none,
                  elevated: false,
                  // 包住文字的胶囊用对称受光，免得看着往下坠或往一边倒。
                  symmetricSpecular: wrapsContent,
                  tintOverride: pillTintFor(spec),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            child,
          ],
        );
      },
    );
  }
}

/// 底栏选中胶囊包住的内容范围。
enum LiquidGlassPillScope {
  /// 图标 + 间距 + 文字整块（默认）。
  content,

  /// 只包图标，文字留在胶囊外。
  icon,
}
