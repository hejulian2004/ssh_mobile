// Theme tokens and tactile chip styling for the desktop collaboration studio.
import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic colors and elevation values derived from the active [ThemeData] so
/// the collaboration workbench stays crisp in light, dark, and monochrome modes.
final class CollaborationStudioTokens {
  /// Creates resolved studio tokens backed by [theme].
  const CollaborationStudioTokens._(this._theme);

  /// Resolves studio tokens from the ambient [BuildContext] theme.
  factory CollaborationStudioTokens.of(BuildContext context) =>
      CollaborationStudioTokens._(Theme.of(context));

  final ThemeData _theme;

  /// Active color scheme from [_theme].
  ColorScheme get _colors => _theme.colorScheme;

  /// Whether the active theme uses dark brightness.
  bool get isDark => _theme.brightness == Brightness.dark;

  /// Soft outer page background that lets elevated white/dark cards pop.
  Color get canvasBg => isDark ? _colors.surface : const Color(0xFFF4F6F8);

  /// Primary elevated card surface color.
  Color get cardBg =>
      isDark ? _colors.surfaceContainerLow : const Color(0xFFFFFFFF);

  /// Hairline card border color.
  Color get cardBorder =>
      _colors.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.65);

  /// Subtle ambient shadow color for desktop cards.
  Color get cardShadow =>
      isDark ? const Color(0x33000000) : const Color(0x0D0F172A);

  /// Recessed architectural drafting mat fill for the display arrangement stage.
  Color get stageMatBg =>
      isDark ? const Color(0xFF0E131A) : const Color(0xFFF7F9FC);

  /// Micro-dot coordinate grid color on the drafting mat.
  Color get stageDotColor => isDark
      ? const Color(0xFF334155).withValues(alpha: 0.55)
      : const Color(0xFF94A3B8).withValues(alpha: 0.42);

  /// Quiet secondary pill/row fill.
  Color get subtleFill => isDark
      ? _colors.surfaceContainerHigh.withValues(alpha: 0.55)
      : const Color(0xFFF1F4F8);

  /// Studio emerald used for active live-bridge indicators.
  Color get liveAccent =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF059669);

  /// Warm amber used for connecting/reconnecting states.
  Color get warningAccent =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

  /// Error/blocked-edge crimson.
  Color get dangerAccent => _colors.error;

  /// Luminous crossing-edge accent that stands out over wallpapers.
  Color get seamAccent => _isNearAchromatic(_colors.primary)
      ? (isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB))
      : _colors.primary;

  /// Background fill for tactile keyboard shortcut keycaps.
  Color get keycapBg =>
      isDark ? _colors.surfaceContainerHighest : const Color(0xFFFFFFFF);

  /// Border stroke for tactile keyboard shortcut keycaps.
  Color get keycapBorder =>
      _colors.outlineVariant.withValues(alpha: isDark ? 0.7 : 0.9);

  /// Standard elevated card decoration shared across collaboration panels.
  BoxDecoration cardDecoration({Color? borderColor, double radius = 16}) {
    return BoxDecoration(
      color: cardBg,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? cardBorder),
      boxShadow: [
        BoxShadow(
          color: cardShadow,
          blurRadius: isDark ? 12 : 16,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  /// Monospace tabular text style for physical dimensions, Hz, and keycaps.
  TextStyle monoStyle(
    BuildContext context, {
    double fontSize = 11.5,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? _colors.onSurfaceVariant,
      fontFamilyFallback: AppTheme.monospaceFallback,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Builds a sleek, high-contrast [ChoiceChip] matching the studio aesthetic
  /// while keeping standard [ChoiceChip] semantics for accessibility and tests.
  ChoiceChip buildStudioChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required ValueChanged<bool>? onSelected,
  }) {
    final enabled = onSelected != null;
    final selectedBg = isDark ? _colors.primary : const Color(0xFF181C22);
    final selectedFg = isDark ? _colors.onPrimary : const Color(0xFFFFFFFF);
    final fg = selected
        ? selectedFg.withValues(alpha: enabled ? 1.0 : 0.6)
        : _colors.onSurface.withValues(alpha: enabled ? 0.88 : 0.42);
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: fg,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      backgroundColor: subtleFill,
      disabledColor: subtleFill.withValues(alpha: 0.6),
      selectedColor: enabled
          ? selectedBg
          : selectedBg.withValues(alpha: isDark ? 0.35 : 0.42),
      side: BorderSide(
        color: selected
            ? (enabled ? selectedBg : selectedBg.withValues(alpha: 0.35))
            : cardBorder,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      onSelected: onSelected,
    );
  }

  /// Detects monochrome/neutral primaries so the crossing seam gets a crisp hue.
  static bool _isNearAchromatic(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
    return (maxC - minC) < 18;
  }
}
