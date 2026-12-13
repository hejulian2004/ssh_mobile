import 'package:material_ui/material_ui.dart';

import 'package:app_ui/app_ui.dart';
import 'liquid_glass_surface_style.dart';

/// 液态玻璃皮肤的启用范围开关。
///
/// App 根节点安装一次 `LiquidGlassScope(enabled: true)`；需要保持不透明底板的
/// 路由（平台视图、相机预览、原生视频纹理）用 `enabled: false` 局部停用，
/// 因为 Hybrid Composition 下 backdrop 捕获不到这些内容，模糊只会白白消耗
/// GPU 并产生撕裂观感。
class LiquidGlassScope extends StatelessWidget {
  const LiquidGlassScope({
    super.key,
    required this.child,
    required this.enabled,
  });

  final bool enabled;
  final Widget child;

  /// 最近的开关；没有安装者时返回 [fallback]。
  static bool resolve(BuildContext context, {bool fallback = false}) {
    final scope = context.dependOnInheritedWidgetOfExactType<_Activation>();
    return scope?.enabled ?? fallback;
  }

  /// 局部停用或高对比度时恢复不透明的基础主题。
  @override
  Widget build(BuildContext context) {
    final active = enabled && !MediaQuery.highContrastOf(context);
    final style = appSurfaceStyleOf(context);
    final base = style is LiquidGlassSurfaceStyle ? style.baseTheme : null;
    final scoped = _Activation(enabled: active, child: child);
    if (base == null) return scoped;
    final current = Theme.of(context);
    return Theme(
      data: active
          ? current
          : base.copyWith(
              extensions: [
                ...base.extensions.values,
                ?current.extension<AppUiStyleExtension>(),
              ],
            ),
      child: scoped,
    );
  }
}

class _Activation extends InheritedWidget {
  const _Activation({required this.enabled, required super.child});
  final bool enabled;

  /// 仅在实际启用状态切换时刷新依赖组件。
  @override
  bool updateShouldNotify(_Activation oldWidget) =>
      oldWidget.enabled != enabled;
}
