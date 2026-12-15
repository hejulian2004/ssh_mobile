import 'package:material_ui/material_ui.dart';
import 'package:app_ui/app_ui.dart';

import 'liquid_glass_intensity.dart';
import 'liquid_glass_scope.dart';
import 'liquid_glass_spec.dart';
import 'liquid_glass_surface_style.dart';
import 'perf/liquid_glass_profile.dart';

/// 液态玻璃主题入口。
///
/// 皮肤**不新建主题**，而是把已按调色板构建好的 app_ui 主题「玻璃化」：
/// 保留 app_ui 的排版、密度、控件构建器与 `ExtendedColors`，只替换表面层，
/// 并注册 [AppSurfaceStyleExtension] 让 app_ui 容器交出底板绘制权。
///
/// 调用顺序固定为 `AppTheme.*ThemeFor(palette:)` → [light]/[dark]：
/// `AppTheme._applyColorPalette` 会整体替换 `extensions`，皮肤必须在其之后应用。
abstract final class LiquidGlassTheme {
  /// 主题里是否携带玻璃 Token（不判断启用范围）。
  static LiquidGlassSpec? rawOf(BuildContext context) =>
      Theme.of(context).extension<LiquidGlassSpecExtension>()?.spec;

  /// 当前子树是否处于玻璃模式（局部 `LiquidGlassScope(enabled: false)` 可停用）。
  static bool isActive(BuildContext context) {
    if (rawOf(context) == null) return false;
    return LiquidGlassScope.resolve(context, fallback: true);
  }

  /// 已按无障碍画像降级的 Token；未激活返回 `null`（调用方据此回落默认绘制）。
  static LiquidGlassSpec? maybeOf(BuildContext context) {
    if (!isActive(context)) return null;
    final spec = rawOf(context)!;
    return spec.appliedTo(LiquidGlassProfile.resolve(context));
  }

  /// 当前渲染画像（模糊/动效开关）。
  static LiquidGlassProfile profile(BuildContext context) =>
      LiquidGlassProfile.resolve(context);

  /// 浅色玻璃主题。[base] 必须是 `AppTheme.lightThemeFor(palette: palette)`。
  static ThemeData light({
    required ThemeData base,
    required AppColorPalette palette,
    LiquidGlassIntensity intensity = LiquidGlassIntensity.rich,
  }) => _apply(
    base: base,
    palette: palette,
    intensity: intensity,
    oledDark: false,
  );

  /// 深色玻璃主题；[oledDark] 进一步压暗壁纸与外阴影。
  static ThemeData dark({
    required ThemeData base,
    required AppColorPalette palette,
    bool oledDark = false,
    LiquidGlassIntensity intensity = LiquidGlassIntensity.rich,
  }) => _apply(
    base: base,
    palette: palette,
    intensity: intensity,
    oledDark: oledDark,
  );

  static ThemeData _apply({
    required ThemeData base,
    required AppColorPalette palette,
    required LiquidGlassIntensity intensity,
    required bool oledDark,
  }) {
    final spec = LiquidGlassSpec.resolve(
      palette: palette,
      brightness: base.brightness,
      oledDark: oledDark,
      intensity: intensity,
    );

    /// 从同一前景色生成不透明的层级底色。
    Color tone(double amount) => Color.alphaBlend(
      base.colorScheme.onSurface.withValues(alpha: amount),
      base.colorScheme.surface,
    );
    final scheme = base.colorScheme.copyWith(
      // Content stays opaque. Only explicit surfaces mix with the backdrop.
      surfaceContainerLow: tone(0.024),
      surfaceContainer: tone(0.046),
      surfaceContainerHigh: tone(0.072),
      surfaceContainerHighest: tone(0.10),
      outlineVariant: spec.hairline,
      shadow: spec.shadowColor,
    );

    // Material popups without a backdrop filter need their own dense tint.
    final popup = spec.sheetTint.withValues(alpha: 0.96);
    final glassed = base.copyWith(
      colorScheme: scheme,
      // 让位给统一壁纸：Scaffold 自身不再铺满实色；被推入的页面则用更实的
      // routeVeil（见 LiquidGlassSpec.routeVeil）。
      scaffoldBackgroundColor: spec.routeVeil,
      canvasColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: spec.chromeTint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shadowColor: Colors.transparent,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: spec.hairline, width: 1)),
      ),
      cardTheme: CardThemeData(
        color: spec.cardTint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spec.cardRadius),
          side: BorderSide(color: spec.hairline, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spec.panelRadius),
          side: BorderSide(color: spec.hairline, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
        modalElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(spec.panelRadius),
          ),
          side: BorderSide(color: spec.hairline, width: 1),
        ),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: spec.chromeTint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: spec.shadowColor,
      ),
      navigationRailTheme: base.navigationRailTheme.copyWith(
        backgroundColor: spec.chromeTint,
        indicatorColor: Color.alphaBlend(
          spec.accent.withValues(alpha: 0.18),
          spec.chromeTint,
        ),
      ),
      dividerTheme: DividerThemeData(color: spec.hairline, thickness: 1),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      menuTheme: MenuThemeData(
        style: (base.menuTheme.style ?? const MenuStyle()).copyWith(
          backgroundColor: WidgetStatePropertyAll(popup),
          elevation: const WidgetStatePropertyAll(0.0),
          side: WidgetStatePropertyAll(BorderSide(color: spec.hairline)),
        ),
      ),
      tooltipTheme: base.tooltipTheme.copyWith(
        textStyle: base.textTheme.bodySmall?.copyWith(color: scheme.onSurface),
        decoration: BoxDecoration(
          color: popup,
          borderRadius: BorderRadius.circular(spec.cardRadius),
          border: Border.all(color: spec.hairline),
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        actionTextColor: scheme.primary,
        closeIconColor: scheme.onSurface,
        backgroundColor: popup,
        contentTextStyle: base.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurface,
        ),
        elevation: 0,
        shape: AppContinuousBorder(
          radius: spec.cardRadius,
          side: BorderSide(color: spec.hairline, width: 1),
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.cardRadius),
          borderSide: BorderSide(color: spec.hairline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.cardRadius),
          borderSide: BorderSide(
            color: spec.accent.withValues(alpha: 0.65),
            width: 1.5,
          ),
        ),
      ),
    );

    return _withSkin(glassed, spec, base);
  }

  /// 追加皮肤扩展，同时保留 app_ui 既有的 `ExtendedColors` 等 Token。
  ///
  /// 直接以具体扩展类型书写集合字面量：`ThemeExtension` 的自绑定泛型
  /// （`T extends ThemeExtension<T>`）使 `List<ThemeExtension<dynamic>>`
  /// 在 CFE 下不可构造。
  static ThemeData _withSkin(
    ThemeData base,
    LiquidGlassSpec spec,
    ThemeData original,
  ) {
    return base.copyWith(
      extensions: [
        ...base.extensions.values.where(
          (existing) =>
              existing is! AppSurfaceStyleExtension &&
              existing is! LiquidGlassSpecExtension,
        ),
        AppSurfaceStyleExtension(
          style: LiquidGlassSurfaceStyle(baseTheme: original),
        ),
        LiquidGlassSpecExtension(spec: spec),
      ],
    );
  }
}
