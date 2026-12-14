import 'dart:ui' as ui;

import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid_glass_spec.dart';
import '../liquid_glass_theme.dart';
import '../painters/liquid_glass_filters.dart';
import '../painters/liquid_glass_shaders.dart';
import '../painters/liquid_glass_specular.dart';

/// Independent sampling prevents overlapping filters from sharing a backdrop.
enum GlassSampling { none, shared, independent, blurOnly }

/// Optical properties independent of the panel's layout.
class GlassFinish {
  const GlassFinish({
    this.sampling = GlassSampling.shared,
    this.tintOverride,
    this.elevated = true,
    this.symmetricSpecular = false,
  });
  final GlassSampling sampling;
  final Color? tintOverride;
  final bool elevated;
  final bool symmetricSpecular;
}

/// 玻璃底板容器：着色 + 可选共享 backdrop 折射/模糊 + 镜面层 + 外阴影。
///
/// 使用约束（见本包 AGENTS）：只有 backdrop 上「真的有内容」的元素才传
/// [blur] = true（底栏、Drawer、Sheet、Dialog）；页面底板与列表卡片传 false，
/// 它们的背后只有壁纸，采样只会白白消耗 GPU。
///
/// 折射（[refraction]）用 `ImageFilter.shader` 在面板边缘弯折背后内容，只有
/// Impeller 支持；不支持、shader 未就绪或加载失败时自动回落为纯高斯模糊，
/// 因此本组件可以安全存在于标准模式与任意后端。
///
/// 皮肤未激活时本组件退化为普通着色表面。
class LiquidGlassPanel extends StatelessWidget {
  const LiquidGlassPanel({
    super.key,
    required this.child,
    this.geometry = const AppSurfaceGeometry(),
    this.finish = const GlassFinish(),
  });

  final Widget child;
  final AppSurfaceGeometry geometry;
  final GlassFinish finish;

  /// Insets belong to the panel geometry.
  EdgeInsetsGeometry? get padding => geometry.padding;

  /// Whether this panel samples its surroundings.
  bool get blur => finish.sampling != GlassSampling.none;

  /// Only lens-enabled surfaces need a shader.
  bool get refraction => blur && finish.sampling != GlassSampling.blurOnly;

  /// Overlapping filters must not reuse the navigation sample.
  bool get independent => finish.sampling == GlassSampling.independent;

  /// Keep the lower corners square when attached to the window edge.
  bool get bottomAnchored => geometry.bottomAnchored;

  /// Apply balanced highlights to a centered selection.
  bool get symmetricSpecular => finish.symmetricSpecular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spec = LiquidGlassTheme.maybeOf(context);
    final radiusValue = geometry.radius ?? spec?.panelRadius ?? 12;
    final borderRadius = bottomAnchored
        ? BorderRadius.vertical(top: Radius.circular(radiusValue))
        : BorderRadius.circular(radiusValue);
    final tint =
        finish.tintOverride ?? spec?.chromeTint ?? theme.colorScheme.surface;

    if (spec == null) {
      return Container(
        decoration: BoxDecoration(
          color: tint,
          borderRadius: borderRadius,
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        padding: padding,
        child: child,
      );
    }

    final reactive = blur && _canRefract(spec);
    Widget surface = reactive
        // shader 是异步编译的：就绪后把已经画出来的纯模糊升到折射。
        ? ValueListenableBuilder<bool>(
            valueListenable: LiquidGlassShaders.ready,
            builder: (context, _, _) =>
                _surface(context, spec, tint, borderRadius),
          )
        : _surface(context, spec, tint, borderRadius);

    if (finish.elevated && spec.shadowColor.a > 0) {
      surface = Container(
        decoration: ShapeDecoration(
          shape: bottomAnchored
              ? RoundedRectangleBorder(borderRadius: borderRadius)
              : AppContinuousBorder(radius: radiusValue),
          shadows: <BoxShadow>[
            BoxShadow(
              color: spec.shadowColor,
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: surface,
      );
    }

    return surface;
  }

  /// Derive lens width from the same corner used for the clipping path.
  Widget _surface(
    BuildContext context,
    LiquidGlassSpec spec,
    Color tint,
    BorderRadius borderRadius,
  ) {
    final radiusValue = borderRadius.topLeft.x;
    // Build the same layers on shader and blur-only backends.
    Widget buildClipped(ui.ImageFilter? filter) {
      final stack = Stack(
        children: <Widget>[
          if (filter != null)
            Positioned.fill(
              child: independent || _canRefract(spec)
                  ? BackdropFilter(
                      filter: filter,
                      child: const SizedBox.expand(),
                    )
                  : BackdropFilter.grouped(
                      filter: filter,
                      child: const SizedBox.expand(),
                    ),
            ),
          Positioned.fill(
            child: DecoratedBox(decoration: BoxDecoration(color: tint)),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: LiquidGlassSpecularPainter(
                highlight: symmetricSpecular
                    ? GlassHighlight.balanced
                    : blur
                    ? GlassHighlight.directional
                    : GlassHighlight.outline,
                spec: spec,
                borderRadius: borderRadius,
                topAnchored: bottomAnchored,
              ),
            ),
          ),
          if (padding == null)
            child
          else
            Padding(padding: padding!, child: child),
        ],
      );
      if (!bottomAnchored && radiusValue > 0) {
        return ClipPath(
          clipper: ShapeBorderClipper(
            shape: AppContinuousBorder(radius: radiusValue),
          ),
          clipBehavior: Clip.antiAlias,
          child: stack,
        );
      }
      return ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: stack,
      );
    }

    // 只有开启折射时才需要在布局期读取短边尺寸；卡片（blur: false）与纯模糊
    // 不包 LayoutBuilder，避免在 IntrinsicHeight/IntrinsicWidth 子树中触发断言。
    if (!blur || !_canRefract(spec)) {
      return buildClipped(
        blur ? LiquidGlassFilters.blur(spec.blurSigma) : null,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final ui.ImageFilter? filter = _backdropFilter(
          context,
          spec,
          radiusValue,
          constraints.biggest,
        );
        return buildClipped(filter);
      },
    );
  }

  bool _canRefract(LiquidGlassSpec spec) =>
      refraction && spec.refraction > 0 && LiquidGlassShaders.isSupported;

  ui.ImageFilter? _backdropFilter(
    BuildContext context,
    LiquidGlassSpec spec,
    double radiusValue,
    Size size,
  ) {
    if (!blur) return null;

    if (_canRefract(spec)) {
      // 首帧异步加载，就绪后由 ready 通知触发重建。
      LiquidGlassShaders.warmUp();
      final devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
      // iOS 式厚玻璃：弯折带宽按元素短边自适应，位移量与带宽成比例；再把采到
      // 的颜色提纯，浅色反向压一点亮度，避免玻璃变成「白色药丸」。
      final band = _clamp(shortSide(size) * 0.5, 30, 84);
      final lens = LiquidGlassShaders.edgeLens(
        // shader 位移按设备像素计算。贴底浮层只有上方两角是圆的，四角同径的
        // 距离场是近似：误差只在贴屏幕底边的直边上，观感上可接受。
        strengthPx: band * 0.45 * spec.refraction * devicePixelRatio,
        radiusPx: radiusValue * devicePixelRatio,
        bandPx: band * devicePixelRatio,
        sigmaPx: spec.blurSigma,
        // 色散按**设备像素**给：真实玻璃的色差只有几个像素。按位移倍数算会在两端拉出
        // 几十像素的彩色带（一端暖粉、一端发绿），那就是「花花绿绿」。
        chromatic: (0.6 + spec.refraction * 0.9) * devicePixelRatio,
        // 整块面板都是透镜（不只是边缘一圈），放大率随折射强度线性走，降级画像
        // 里 refraction 归零时自然一起关掉。
        magnify: spec.lensMagnify * spec.refraction,
        // 双向明度自适应：暗处提到 pivot、亮处压到 pivot。深色玻璃必须靠这一步才
        // 不会在近乎纯黑的壁纸上变成一块黑板。
        adapt: spec.adaptiveVibrancy,
        pivot: spec.adaptivePivot,
        // 固定光源 + 穹顶法线的镜面高光与边缘菲涅尔。
        spec: spec.specularStrength * (0.6 + 0.4 * spec.refraction),
        // 浅色玻璃必须明显提纯才不会退回「白色药丸」；暗色靠明度对比就够，
        // 提纯过头会把中性调色板里的微暖灰放大成脏斑。
        saturation: spec.brightness == Brightness.dark
            ? 1.12 + spec.refraction * 0.25
            : 1.18 + spec.refraction * 0.4,
        // 浅色不做亮度位移：白页上任何压低都会被读成灰。
        lift: spec.brightness == Brightness.dark ? 0.02 : 0.0,
        frost: 5,
      );
      if (lens != null) return lens;
    }

    return LiquidGlassFilters.blur(spec.blurSigma);
  }

  /// 面板短边（逻辑像素）：约束不可知时退回底栏量级。
  static double shortSide(Size size) {
    final width = size.width.isFinite ? size.width : _fallbackSide;
    final height = size.height.isFinite ? size.height : width;
    final side = width < height ? width : height;
    return side > 0 ? side : _fallbackSide;
  }

  static const double _fallbackSide = 64;

  static double _clamp(double value, double min, double max) =>
      value < min ? min : (value > max ? max : value);
}
