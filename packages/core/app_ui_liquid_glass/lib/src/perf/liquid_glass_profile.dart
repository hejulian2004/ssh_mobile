import 'package:material_ui/material_ui.dart';

/// 玻璃渲染画像：按无障碍设置与应急开关决定是否模糊。
///
/// 模糊是全 App 唯一的实质性性能开销来源，因此这里提供唯一的降级闸门：
/// - 系统「减弱动态效果」/「高对比度」→ 关闭或削弱模糊；
/// - [LiquidGlassProfile.debugForceBlurOff] → 测试与低配应急的强制开关。
@immutable
class LiquidGlassProfile {
  const LiquidGlassProfile({
    this.blurEnabled = true,
    this.blurSigmaScale = 1,
    this.motionEnabled = true,
  });

  /// 强制关闭模糊（保持着色与描边），用于低配设备排障与稳定性测试。
  static bool debugForceBlurOff = false;

  /// 是否绘制 backdrop 模糊。
  final bool blurEnabled;

  /// 模糊 sigma 倍率（0~1）。
  final double blurSigmaScale;

  /// 是否允许形变/高光跟随等动效。
  final bool motionEnabled;

  /// 从当前 [BuildContext] 解析画像；不读取尺寸类字段，避免额外的重建依赖。
  static LiquidGlassProfile resolve(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final reducedMotion = media?.disableAnimations ?? false;
    final highContrast = media?.highContrast ?? false;

    return LiquidGlassProfile(
      blurEnabled: !debugForceBlurOff && !highContrast,
      blurSigmaScale: highContrast ? 0.5 : 1,
      motionEnabled: !reducedMotion,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassProfile &&
      other.blurEnabled == blurEnabled &&
      other.blurSigmaScale == blurSigmaScale &&
      other.motionEnabled == motionEnabled;

  @override
  int get hashCode => Object.hash(blurEnabled, blurSigmaScale, motionEnabled);
}
