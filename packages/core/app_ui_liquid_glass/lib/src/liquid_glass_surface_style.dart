import 'package:material_ui/material_ui.dart';
import 'package:app_ui/app_ui.dart';

import 'liquid_glass_theme.dart';
import 'widgets/liquid_glass_panel.dart';

/// app_ui `AppSurfaceStyle` 接缝的液态玻璃实现。
///
/// 皮肤未激活（标准模式或局部 `LiquidGlassScope(enabled: false)`）时所有方法
/// 返回 `null`，即 app_ui 完全按默认方式绘制。
class LiquidGlassSurfaceStyle extends AppSurfaceStyle {
  const LiquidGlassSurfaceStyle({this.baseTheme});
  final ThemeData? baseTheme;

  /// 允许滚动内容在顶栏下形成实时背景。
  @override
  bool get scrollUnderBars => true;

  /// 按路由身份判断是否已有底板，嵌套导航独立计算。
  @override
  bool hasPageSurface(BuildContext context) {
    final parent = context.dependOnInheritedWidgetOfExactType<_PageLayer>();
    return parent != null && identical(parent.route, ModalRoute.of(context));
  }

  /// Propagate scaffold ownership through the route without another fill.
  @override
  Widget scaffoldBody(BuildContext context, Widget body) =>
      _PageLayer(route: ModalRoute.of(context), child: body);

  /// 按内容角色选择静态底色或动态采样，列表项不创建滤镜。
  @override
  Widget? surface(
    BuildContext context,
    AppSurfaceRole role, {
    required Widget child,
    AppSurfaceGeometry geometry = const AppSurfaceGeometry(),
  }) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return null;
    if (role == AppSurfaceRole.page) {
      if (hasPageSurface(context)) return child;
      return _PageLayer(
        route: ModalRoute.of(context),
        child: Material(color: spec.pageVeil, child: child),
      );
    }
    if (role == AppSurfaceRole.content) {
      return Material(
        color: Theme.of(context).colorScheme.surface,
        child: child,
      );
    }
    final bar =
        role == AppSurfaceRole.navigation || role == AppSurfaceRole.toolbar;
    final section = role == AppSurfaceRole.section;
    final projected = !bar && !section;
    final floor = switch (role) {
      AppSurfaceRole.section || AppSurfaceRole.menu => spec.cardRadius,
      AppSurfaceRole.composer => spec.barRadius,
      _ => spec.panelRadius,
    };
    final radius = geometry.radius ?? 0;
    final panel = LiquidGlassPanel(
      geometry: AppSurfaceGeometry(
        padding: geometry.padding,
        bottomAnchored: geometry.bottomAnchored,
        radius: bar ? 0 : (radius < floor ? floor : radius),
      ),
      finish: GlassFinish(
        sampling: section
            ? GlassSampling.none
            : projected
            ? GlassSampling.independent
            : GlassSampling.shared,
        elevated: projected,
        symmetricSpecular: role == AppSurfaceRole.floating,
        tintOverride: section
            ? spec.cardTint
            : bar
            ? spec.chromeTint
            : spec.sheetTint,
      ),
      child: child,
    );
    if (!bar) return panel;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: spec.hairline)),
      ),
      child: panel,
    );
  }
}

/// Separate route boundaries also work for nested Navigators.
class _PageLayer extends InheritedWidget {
  const _PageLayer({required this.route, required super.child});
  final ModalRoute<dynamic>? route;

  /// 跨路由复用组件时重新判断底板归属。
  @override
  bool updateShouldNotify(_PageLayer oldWidget) =>
      !identical(route, oldWidget.route);
}
