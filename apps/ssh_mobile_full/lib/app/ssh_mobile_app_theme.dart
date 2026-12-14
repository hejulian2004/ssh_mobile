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

  /// 界面体系开关：`redesigned` 时在既有主题上叠加 [AppUiStyleExtension]。
  /// 与液态玻璃同理，必须在 `AppTheme.*ThemeFor(palette:)` 之后叠加
  /// （palette 解析会整体替换 `ThemeData.extensions`）。派生主题按
  /// (基础主题, 开关) 记忆化，开关本身仍是离散值，不做逐帧重建。
  static final Map<int, ThemeData> _uiStyleThemes = {};

  static ThemeData _withUiStyle(ThemeData base, AppUiStyle style) {
    if (style == AppUiStyle.legacy) return base;
    return _uiStyleThemes.putIfAbsent(Object.hash(base.hashCode, style), () {
      final glassSpec = base.extension<LiquidGlassSpecExtension>()?.spec;
      final redesignedCard = AppUiComponentTheme.cardTheme(base.colorScheme);
      final redesignedAppBar = AppUiComponentTheme.appBarTheme(base);
      return base.copyWith(
        extensions: [
          ...base.extensions.values.where(
            (extension) => extension is! AppUiStyleExtension,
          ),
          AppUiStyleExtension(style),
        ],
        // 新界面体系：让没走 `AppCard` 的存量 Material 组件（全仓裸 `Card(`）
        // 也落在同一规范上，不必逐处改写调用点；液态玻璃模式下保留玻璃着色与
        // 连续曲率，避免被实色组件主题覆写。
        cardTheme: glassSpec == null
            ? redesignedCard
            : base.cardTheme.copyWith(
                color: glassSpec.cardTint,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                shape: AppContinuousBorder(radius: glassSpec.cardRadius),
              ),
        dividerTheme: glassSpec == null
            ? AppUiComponentTheme.dividerTheme(base.colorScheme)
            : base.dividerTheme,
        // 顶栏：iOS 读法（标题居中 + pageTitle 字号），玻璃模式下保留半透明底色。
        appBarTheme: glassSpec == null
            ? redesignedAppBar
            : redesignedAppBar.copyWith(
                backgroundColor: glassSpec.chromeTint,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                shadowColor: Colors.transparent,
              ),
        // chip：去描边，可见性交给墨色半透明底（任意底色上都可见）。
        chipTheme: AppUiComponentTheme.chipTheme(base),
        // 分段控件：去外框与段间分隔线，选中只走明度。
        segmentedButtonTheme: AppUiComponentTheme.segmentedButtonTheme(base),
      );
    });
  }

  static ThemeData? _applyUiStyle(ThemeData? base, AppUiStyle style) =>
      base == null ? null : _withUiStyle(base, style);

  /// 当前视觉设置下的浅色 Material 主题。
  static ThemeData? lightThemeFor(AppVisualSettingsSnapshot settings) {
    final glass = settings.visualStyle == AppVisualStyle.liquidGlass;
    return _applyUiStyle(
      (glass ? glassLightThemes : lightThemes)[settings.colorPalette],
      settings.uiStyle,
    );
  }

  /// 当前视觉设置下的深色 Material 主题（含 OLED 纯黑变体）。
  static ThemeData? darkThemeFor(AppVisualSettingsSnapshot settings) {
    final glass = settings.visualStyle == AppVisualStyle.liquidGlass;
    final map = glass
        ? (settings.oledDark ? glassOledDarkThemes : glassDarkThemes)
        : (settings.oledDark ? oledDarkThemes : darkThemes);
    return _applyUiStyle(map[settings.colorPalette], settings.uiStyle);
  }

  static final Map<AppColorPalette, ShadThemeData> shadLightThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(palette, Brightness.light),
  };
  static final Map<AppColorPalette, ShadThemeData> shadDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(palette, Brightness.dark),
  };
  static final Map<AppColorPalette, ShadThemeData> shadGlassLightThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(
        palette,
        Brightness.light,
        visualStyle: AppVisualStyle.liquidGlass,
      ),
  };
  static final Map<AppColorPalette, ShadThemeData> shadGlassDarkThemes = {
    for (final palette in AppColorPalette.values)
      palette: buildShadTheme(
        palette,
        Brightness.dark,
        visualStyle: AppVisualStyle.liquidGlass,
      ),
  };

  /// 当前视觉设置下的 Shad 主题。
  static ShadThemeData shadThemeFor(
    BuildContext context,
    AppVisualSettingsSnapshot settings,
  ) {
    final dark =
        settings.themeMode == ThemeMode.dark ||
        (settings.themeMode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    final glass =
        settings.visualStyle == AppVisualStyle.liquidGlass &&
        !MediaQuery.highContrastOf(context);
    final map = glass
        ? (dark ? shadGlassDarkThemes : shadGlassLightThemes)
        : (dark ? shadDarkThemes : shadLightThemes);
    return map[settings.colorPalette]!;
  }

  static ShadThemeData buildShadTheme(
    AppColorPalette palette,
    Brightness brightness, {
    AppVisualStyle visualStyle = AppVisualStyle.standard,
  }) {
    final dark = brightness == Brightness.dark;
    final materialTheme = _materialThemeForShad(
      palette: palette,
      dark: dark,
      visualStyle: visualStyle,
    );
    return ShadThemeData(
      brightness: brightness,
      radius: _shadRadius(materialTheme),
      colorScheme: _shadColorScheme(materialTheme, dark),
    );
  }

  static ThemeData _materialThemeForShad({
    required AppColorPalette palette,
    required bool dark,
    required AppVisualStyle visualStyle,
  }) {
    final baseMaterialTheme = dark
        ? AppTheme.darkThemeFor(palette: palette)
        : AppTheme.lightThemeFor(palette: palette);
    if (visualStyle != AppVisualStyle.liquidGlass) {
      return baseMaterialTheme;
    }
    return dark
        ? LiquidGlassTheme.dark(base: baseMaterialTheme, palette: palette)
        : LiquidGlassTheme.light(base: baseMaterialTheme, palette: palette);
  }

  static BorderRadius _shadRadius(ThemeData materialTheme) {
    final glassSpec = materialTheme.extension<LiquidGlassSpecExtension>()?.spec;
    return BorderRadius.all(
      Radius.circular(glassSpec?.cardRadius ?? AppTheme.radiusSmall),
    );
  }

  static ShadColorScheme _shadColorScheme(ThemeData materialTheme, bool dark) {
    final glassSpec = materialTheme.extension<LiquidGlassSpecExtension>()?.spec;
    final colors = materialTheme.colorScheme;
    final base = dark
        ? const ShadVioletColorScheme.dark()
        : const ShadVioletColorScheme.light();
    return base.copyWith(
      background: materialTheme.scaffoldBackgroundColor,
      foreground: colors.onSurface,
      card: glassSpec?.cardTint ?? colors.surface,
      cardForeground: colors.onSurface,
      popover: glassSpec == null
          ? colors.surface
          : materialTheme.popupMenuTheme.color ?? colors.surface,
      popoverForeground: colors.onSurface,
      primary: colors.primary,
      primaryForeground: colors.onPrimary,
      secondary: glassSpec == null
          ? colors.surfaceContainer
          : colors.surfaceContainerHigh,
      secondaryForeground: colors.onSurface,
      muted: glassSpec == null
          ? colors.surfaceContainer
          : colors.surfaceContainerLow,
      mutedForeground: colors.onSurfaceVariant,
      accent: Color.alphaBlend(
        colors.primary.withValues(alpha: 0.14),
        colors.surfaceContainer,
      ),
      accentForeground: colors.onSurface,
      border: glassSpec?.hairline ?? colors.outline,
      input: glassSpec?.hairline ?? colors.outline,
      ring: colors.primary,
      selection: colors.primary.withValues(alpha: 0.2),
    );
  }
}
