part of 'ssh_mobile_app.dart';

/// Shared Material and Shad theme catalog for the Full App shell.
final class _SshMobileAppThemes {
  // VisualDensity.standard 固化在缓存主题上：App 根 builder 不再读取
  // MediaQuery 并按帧包一层 MediaQuery/Theme，键盘动画因此不重建根子树。
  static final Map<AppColorPalette, ThemeData> lightThemes = {
    for (final palette in AppColorPalette.values)
      palette: AppTheme.lightThemeFor(
        palette: palette,
      ).copyWith(visualDensity: VisualDensity.standard),
  };
  static final Map<AppColorPalette, ThemeData> darkThemes = {
    for (final palette in AppColorPalette.values)
      palette: AppTheme.darkThemeFor(
        palette: palette,
      ).copyWith(visualDensity: VisualDensity.standard),
  };
  static final Map<AppColorPalette, ThemeData> oledDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: AppTheme.darkThemeFor(
        oledDark: true,
        palette: palette,
      ).copyWith(visualDensity: VisualDensity.standard),
  };
  // 液态玻璃皮肤：在既有 palette 主题之上叠加 app_ui_liquid_glass 皮肤，
  // 因此必须在 AppTheme.*ThemeFor(palette:) 之后应用（palette 解析会整体替换
  // ThemeData.extensions）。
  static final Map<AppColorPalette, ThemeData> glassLightThemes = {
    for (final palette in AppColorPalette.values)
      palette: LiquidGlassTheme.light(
        base: AppTheme.lightThemeFor(palette: palette),
        palette: palette,
      ).copyWith(visualDensity: VisualDensity.standard),
  };
  static final Map<AppColorPalette, ThemeData> glassDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: LiquidGlassTheme.dark(
        base: AppTheme.darkThemeFor(palette: palette),
        palette: palette,
      ).copyWith(visualDensity: VisualDensity.standard),
  };
  static final Map<AppColorPalette, ThemeData> glassOledDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: LiquidGlassTheme.dark(
        base: AppTheme.darkThemeFor(oledDark: true, palette: palette),
        palette: palette,
        oledDark: true,
      ).copyWith(visualDensity: VisualDensity.standard),
  };

  /// 当前视觉设置下的浅色 Material 主题。
  static ThemeData? lightThemeFor(AppVisualSettingsSnapshot settings) {
    final glass = settings.visualStyle == AppVisualStyle.liquidGlass;
    return (glass ? glassLightThemes : lightThemes)[settings.colorPalette];
  }

  /// 当前视觉设置下的深色 Material 主题（含 OLED 纯黑变体）。
  static ThemeData? darkThemeFor(AppVisualSettingsSnapshot settings) {
    final glass = settings.visualStyle == AppVisualStyle.liquidGlass;
    final map = glass
        ? (settings.oledDark ? glassOledDarkThemes : glassDarkThemes)
        : (settings.oledDark ? oledDarkThemes : darkThemes);
    return map[settings.colorPalette];
  }

  static final Map<AppColorPalette, ShadThemeData> shadLightThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(palette, Brightness.light),
  };
  static final Map<AppColorPalette, ShadThemeData> shadDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(palette, Brightness.dark),
  };

  static ShadThemeData buildShadTheme(
    AppColorPalette palette,
    Brightness brightness,
  ) {
    final dark = brightness == Brightness.dark;
    final materialTheme = dark
        ? AppTheme.darkThemeFor(palette: palette)
        : AppTheme.lightThemeFor(palette: palette);
    final colors = materialTheme.colorScheme;
    final base = dark
        ? const ShadVioletColorScheme.dark()
        : const ShadVioletColorScheme.light();
    return ShadThemeData(
      brightness: brightness,
      radius: const BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
      colorScheme: base.copyWith(
        background: materialTheme.scaffoldBackgroundColor,
        foreground: colors.onSurface,
        card: colors.surface,
        cardForeground: colors.onSurface,
        popover: colors.surface,
        popoverForeground: colors.onSurface,
        primary: colors.primary,
        primaryForeground: colors.onPrimary,
        secondary: colors.surfaceContainer,
        secondaryForeground: colors.onSurface,
        muted: colors.surfaceContainer,
        mutedForeground: colors.onSurfaceVariant,
        accent: Color.alphaBlend(
          colors.primary.withValues(alpha: 0.14),
          colors.surfaceContainer,
        ),
        accentForeground: colors.onSurface,
        border: colors.outline,
        input: colors.outline,
        ring: colors.primary,
        selection: colors.primary.withValues(alpha: 0.2),
      ),
    );
  }
}
