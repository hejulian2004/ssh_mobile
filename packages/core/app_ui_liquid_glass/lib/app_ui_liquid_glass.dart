/// 液态玻璃（Liquid Glass）opt-in 皮肤。
///
/// 本包只提供**视觉皮肤**：主题变换、玻璃表面、玻璃外壳控件与渲染画像。
/// 它不持有业务数据、不创建后台资源，也不改变任何交互结构；标准模式下
/// 所有接缝返回 `null`，app_ui 完全按默认方式绘制。
///
/// 典型接入（App 侧）：
///
/// ```dart
/// theme: LiquidGlassTheme.light(
///   base: AppTheme.lightThemeFor(palette: palette),
///   palette: palette,
/// ),
/// // MaterialApp.builder 最内层：
/// LiquidGlassBackdrop(
///   enabled: visualSettings.visualStyle == AppVisualStyle.liquidGlass,
///   child: child,
/// )
/// ```
library;

export 'src/liquid_glass_intensity.dart';
export 'src/liquid_glass_scope.dart';
export 'src/liquid_glass_spec.dart';
export 'src/liquid_glass_surface_style.dart';
export 'src/liquid_glass_theme.dart';
export 'src/painters/liquid_glass_filters.dart';
export 'src/painters/liquid_glass_shaders.dart';
export 'src/painters/liquid_glass_specular.dart';
export 'src/perf/liquid_glass_profile.dart';
export 'src/widgets/liquid_glass_backdrop.dart';
export 'src/widgets/liquid_glass_nav_bar.dart';
export 'src/widgets/liquid_glass_panel.dart';
export 'src/widgets/liquid_glass_rail.dart';
