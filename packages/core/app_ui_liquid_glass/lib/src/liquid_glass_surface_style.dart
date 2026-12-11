import 'package:material_ui/material_ui.dart';
import 'package:app_ui/app_ui.dart';

import 'liquid_glass_theme.dart';
import 'widgets/liquid_glass_panel.dart';

/// app_ui `AppSurfaceStyle` 接缝的液态玻璃实现。
///
/// 皮肤未激活（标准模式或局部 `LiquidGlassScope(enabled: false)`）时所有方法
/// 返回 `null`，即 app_ui 完全按默认方式绘制。
class LiquidGlassSurfaceStyle extends AppSurfaceStyle {
  const LiquidGlassSurfaceStyle();

  /// 页面底板：磨砂遮罩，**不做 backdrop 模糊** —— 它背后只有壁纸，
  /// 模糊没有可折射的内容，只会白耗 GPU。
  @override
  Widget? pageSurface(BuildContext context, Widget child) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return Material(
      color: spec.pageVeil,
      type: MaterialType.canvas,
      child: child,
    );
  }

  @override
  Widget? cardSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return LiquidGlassPanel(
      radius: _atLeast(radius, spec.cardRadius),
      blur: false,
      elevated: false,
      tintOverride: spec.cardTint,
      child: child,
    );
  }

  /// 顶栏：贴边满宽，接入共享 backdrop 模糊/折射与底部发丝线。
  @override
  Widget? barSurface(
    BuildContext context, {
    required double height,
    required EdgeInsetsGeometry padding,
    required Widget child,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: spec.hairline, width: 1)),
        ),
        child: LiquidGlassPanel(
          radius: 0,
          blur: true,
          refraction: true,
          elevated: false,
          padding: padding,
          tintOverride: spec.chromeTint,
          child: child,
        ),
      ),
    );
  }

  @override
  Widget? overlaySurface(
    BuildContext context, {
    required double radius,
    required Widget child,
    bool bottomAnchored = false,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return LiquidGlassPanel(
      radius: _atLeast(radius, spec.panelRadius),
      blur: true,
      bottomAnchored: bottomAnchored,
      tintOverride: spec.sheetTint,
      child: child,
    );
  }

  /// AppBar 背景：贴顶满宽共享 backdrop 折射模糊 + 底部发丝线，支撑滚动穿透效果。
  @override
  Widget? appBarBackground(BuildContext context) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: spec.hairline, width: 1)),
      ),
      child: LiquidGlassPanel(
        radius: 0,
        blur: true,
        refraction: true,
        elevated: false,
        tintOverride: spec.chromeTint,
        child: const SizedBox.expand(),
      ),
    );
  }

  /// 悬浮操作按钮：折射玻璃胶囊 + 对称受光 + 外阴影。
  @override
  Widget? floatingActionSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return LiquidGlassPanel(
      radius: _atLeast(radius, spec.panelRadius),
      blur: true,
      refraction: true,
      elevated: true,
      symmetricSpecular: true,
      tintOverride: spec.sheetTint,
      child: child,
    );
  }

  /// 浮岛输入栏：折射玻璃条承载输入框与工具操作。
  @override
  Widget? composerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return LiquidGlassPanel(
      radius: _atLeast(radius, spec.barRadius),
      blur: true,
      refraction: true,
      elevated: true,
      tintOverride: spec.sheetTint,
      child: child,
    );
  }

  /// 侧边抽屉：厚一档玻璃材质保证成段设置项可读性。
  @override
  Widget? drawerSurface(
    BuildContext context, {
    required double radius,
    required Widget child,
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    return LiquidGlassPanel(
      radius: _atLeast(radius, spec.panelRadius),
      blur: true,
      refraction: true,
      elevated: true,
      tintOverride: spec.sheetTint,
      child: child,
    );
  }

  /// 圆角以调用方（`AppTheme.radius*` 刻度）为准，只兜住玻璃自己那一档下限。
  ///
  /// 玻璃过去自创 20/26/28 的大圆角，比项目刻度（6/8/12）大一倍以上，整界面读起来
  /// 像另一套设计语言；现在圆角由调用方驱动，玻璃只保证不低于 `cardRadius` /
  /// `panelRadius`。
  static double _atLeast(double caller, double floor) =>
      caller > floor ? caller : floor;
}
