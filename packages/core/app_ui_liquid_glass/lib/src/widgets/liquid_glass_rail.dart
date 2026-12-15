import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid_glass_theme.dart';
import 'liquid_glass_panel.dart';

/// 桌面端/宽屏平板专用的液态玻璃浮岛侧边栏。
///
/// 与 [LiquidGlassNavBar] 同源：只替换承载 `NavigationRail` 的容器为浮岛玻璃面板，
/// 保持目的地、语义、键盘焦点与触控热区完全不变。
class LiquidGlassRail extends StatelessWidget {
  const LiquidGlassRail({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.fromLTRB(10, 10, 0, 10),
    this.radius,
  });

  final Widget child;
  final EdgeInsetsGeometry margin;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final spec = LiquidGlassTheme.maybeOf(context);
    if (spec == null) return child;

    return Padding(
      padding: margin,
      child: LiquidGlassPanel(
        geometry: AppSurfaceGeometry(radius: radius ?? spec.barRadius),
        finish: GlassFinish(tintOverride: spec.chromeTint),
        child: child,
      ),
    );
  }
}
