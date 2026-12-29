// Minimalist native macOS-inspired theme tokens and ThemeData builders for
// Flow Link, supporting crisp light and dark desktop appearances.

import 'package:material_ui/material_ui.dart';

/// Window, sidebar, card, and control surface fills for [FlowLinkPalette].
typedef FlowLinkSurfaceColors = ({
  Color windowBackground,
  Color sidebarBackground,
  Color cardBackground,
  Color controlBackground,
});

/// Hairline border, secondary ink, selection, and hover tones for [FlowLinkPalette].
typedef FlowLinkNeutralColors = ({
  Color hairline,
  Color subtleText,
  Color selectionFill,
  Color hoverFill,
});

/// Accent and semantic status tones for [FlowLinkPalette].
typedef FlowLinkStatusColors = ({
  Color accent,
  Color positive,
  Color warning,
  Color danger,
});

/// Semantic color tokens calibrated for a quiet native macOS utility window.
@immutable
final class FlowLinkPalette extends ThemeExtension<FlowLinkPalette> {
  /// Creates a palette for either light or dark desktop mode.
  const FlowLinkPalette({
    required this.surfaces,
    required this.neutrals,
    required this.status,
  });

  /// Surface background tokens.
  final FlowLinkSurfaceColors surfaces;

  /// Neutral structural border, secondary text, and interaction fill tokens.
  final FlowLinkNeutralColors neutrals;

  /// Accent and semantic state tokens.
  final FlowLinkStatusColors status;

  /// Main right-hand canvas background.
  Color get windowBackground => surfaces.windowBackground;

  /// Quiet left navigation sidebar surface.
  Color get sidebarBackground => surfaces.sidebarBackground;

  /// Elevated inset grouped card fill.
  Color get cardBackground => surfaces.cardBackground;

  /// Secondary button or field fill inside cards.
  Color get controlBackground => surfaces.controlBackground;

  /// 1px structural divider / border color.
  Color get hairline => neutrals.hairline;

  /// Secondary descriptive copy and metadata text.
  Color get subtleText => neutrals.subtleText;

  /// Active sidebar row background.
  Color get selectionFill => neutrals.selectionFill;

  /// Hover tint for interactive rows.
  Color get hoverFill => neutrals.hoverFill;

  /// Restrained macOS blue accent.
  Color get accent => status.accent;

  /// Online / granted / ready indicator green.
  Color get positive => status.positive;

  /// Missing permission / reconnecting amber.
  Color get warning => status.warning;

  /// Destructive / error red.
  Color get danger => status.danger;

  /// Light mode macOS utility palette.
  static const light = FlowLinkPalette(
    surfaces: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      windowBackground: Color(0xFFF5F5F7),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      sidebarBackground: Color(0xFFEBEBEE),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      cardBackground: Color(0xFFFFFFFF),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      controlBackground: Color(0xFFF2F2F5),
    ),
    neutrals: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      hairline: Color(0xFFDCDCE0),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      subtleText: Color(0xFF6E6E73),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      selectionFill: Color(0xFFD9D9DF),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      hoverFill: Color(0x14000000),
    ),
    status: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      accent: Color(0xFF007AFF),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      positive: Color(0xFF28A745),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      warning: Color(0xFFD97706),
      // ui-consistency: allow raw-ui-color: Defines Flow Link light theme palette tokens.
      danger: Color(0xFFD93025),
    ),
  );

  /// Dark mode macOS utility palette.
  static const dark = FlowLinkPalette(
    surfaces: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      windowBackground: Color(0xFF1E1E20),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      sidebarBackground: Color(0xFF262629),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      cardBackground: Color(0xFF2C2C2F),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      controlBackground: Color(0xFF363639),
    ),
    neutrals: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      hairline: Color(0xFF3E3E42),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      subtleText: Color(0xFF98989F),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      selectionFill: Color(0xFF3A3A3F),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      hoverFill: Color(0x1AFFFFFF),
    ),
    status: (
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      accent: Color(0xFF0A84FF),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      positive: Color(0xFF30D158),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      warning: Color(0xFFFF9F0A),
      // ui-consistency: allow raw-ui-color: Defines Flow Link dark theme palette tokens.
      danger: Color(0xFFFF453A),
    ),
  );

  /// Resolves the active [FlowLinkPalette] from [context], defaulting by brightness.
  static FlowLinkPalette of(BuildContext context) {
    final extension = Theme.of(context).extension<FlowLinkPalette>();
    if (extension != null) return extension;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Returns a copy replacing any provided semantic color group.
  @override
  FlowLinkPalette copyWith({
    FlowLinkSurfaceColors? surfaces,
    FlowLinkNeutralColors? neutrals,
    FlowLinkStatusColors? status,
  }) => FlowLinkPalette(
    surfaces: surfaces ?? this.surfaces,
    neutrals: neutrals ?? this.neutrals,
    status: status ?? this.status,
  );

  /// Linearly interpolates every palette token toward [other] by factor [t].
  @override
  FlowLinkPalette lerp(covariant FlowLinkPalette? other, double t) {
    if (other == null) return this;
    return FlowLinkPalette(
      surfaces: (
        windowBackground: Color.lerp(
          windowBackground,
          other.windowBackground,
          t,
        )!,
        sidebarBackground: Color.lerp(
          sidebarBackground,
          other.sidebarBackground,
          t,
        )!,
        cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
        controlBackground: Color.lerp(
          controlBackground,
          other.controlBackground,
          t,
        )!,
      ),
      neutrals: (
        hairline: Color.lerp(hairline, other.hairline, t)!,
        subtleText: Color.lerp(subtleText, other.subtleText, t)!,
        selectionFill: Color.lerp(selectionFill, other.selectionFill, t)!,
        hoverFill: Color.lerp(hoverFill, other.hoverFill, t)!,
      ),
      status: (
        accent: Color.lerp(accent, other.accent, t)!,
        positive: Color.lerp(positive, other.positive, t)!,
        warning: Color.lerp(warning, other.warning, t)!,
        danger: Color.lerp(danger, other.danger, t)!,
      ),
    );
  }
}

/// Builds light and dark [ThemeData] matching native macOS System Settings polish.
abstract final class FlowLinkTheme {
  /// Returns the light desktop theme.
  static ThemeData light() => _build(Brightness.light, FlowLinkPalette.light);

  /// Returns the dark desktop theme.
  static ThemeData dark() => _build(Brightness.dark, FlowLinkPalette.dark);

  /// Shared theme builder keeping borders thin, typography tight, and shadows flat.
  static ThemeData _build(Brightness brightness, FlowLinkPalette palette) {
    final isDark = brightness == Brightness.dark;
    final onSurface = isDark
        // ui-consistency: allow raw-ui-color: Defines Flow Link primary ink token.
        ? const Color(0xFFF5F5F7)
        // ui-consistency: allow raw-ui-color: Defines Flow Link primary ink token.
        : const Color(0xFF1D1D1F);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: palette.accent,
      // ui-consistency: allow raw-ui-color: Defines Flow Link onPrimary contrast token.
      onPrimary: Colors.white,
      primaryContainer: palette.accent.withValues(alpha: isDark ? 0.22 : 0.12),
      onPrimaryContainer: palette.accent,
      secondary: palette.subtleText,
      // ui-consistency: allow raw-ui-color: Defines Flow Link onSecondary contrast token.
      onSecondary: Colors.white,
      error: palette.danger,
      // ui-consistency: allow raw-ui-color: Defines Flow Link onError contrast token.
      onError: Colors.white,
      errorContainer: palette.danger.withValues(alpha: isDark ? 0.22 : 0.10),
      onErrorContainer: palette.danger,
      surface: palette.cardBackground,
      onSurface: onSurface,
      onSurfaceVariant: palette.subtleText,
      outline: palette.hairline,
      outlineVariant: palette.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.windowBackground,
      canvasColor: palette.windowBackground,
      dividerColor: palette.hairline,
      splashFactory: NoSplash.splashFactory,
      highlightColor: palette.hoverFill,
      hoverColor: palette.hoverFill,
      extensions: [palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.windowBackground,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: onSurface,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      textTheme: TextTheme(
        headlineSmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
          color: onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: onSurface,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: onSurface,
        ),
        // ui-consistency: allow disallowed-raw-font-size: Defines Flow Link bodyMedium theme scale.
        bodyMedium: TextStyle(fontSize: 13, height: 1.38, color: onSurface),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: palette.subtleText,
        ),
        labelLarge: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
        labelSmall: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.45,
          color: palette.subtleText,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: palette.hairline, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: palette.controlBackground,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: palette.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: palette.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: palette.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: palette.danger),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          minimumSize: const Size(0, 30),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: onSurface,
          backgroundColor: palette.cardBackground,
          side: BorderSide(color: palette.hairline),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 30),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.accent,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 28),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.cardBackground,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.hairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            // ui-consistency: allow raw-ui-color: Defines Flow Link snackbar surface token.
            ? const Color(0xFF3A3A3D)
            // ui-consistency: allow raw-ui-color: Defines Flow Link snackbar surface token.
            : const Color(0xFF1D1D1F),
        // ui-consistency: allow — defines Flow Link snackbar contrast ink and text scale.
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
