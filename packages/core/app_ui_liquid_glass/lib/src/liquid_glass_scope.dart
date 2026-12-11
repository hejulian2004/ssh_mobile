import 'package:material_ui/material_ui.dart';

/// 液态玻璃皮肤的启用范围开关。
///
/// App 根节点安装一次 `LiquidGlassScope(enabled: true)`；需要保持不透明底板的
/// 路由（平台视图、相机预览、原生视频纹理）用 `enabled: false` 局部停用，
/// 因为 Hybrid Composition 下 backdrop 捕获不到这些内容，模糊只会白白消耗
/// GPU 并产生撕裂观感。
class LiquidGlassScope extends InheritedWidget {
  const LiquidGlassScope({
    super.key,
    required super.child,
    required this.enabled,
  });

  final bool enabled;

  /// 最近的开关；没有安装者时返回 [fallback]。
  static bool resolve(BuildContext context, {bool fallback = false}) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<LiquidGlassScope>();
    return scope?.enabled ?? fallback;
  }

  @override
  bool updateShouldNotify(LiquidGlassScope oldWidget) =>
      oldWidget.enabled != enabled;
}
