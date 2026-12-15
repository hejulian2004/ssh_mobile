import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Logical font sizes for const styles and data views that supply their own font.
abstract final class AppTextSize {
  static const double micro = 10;
  static const double caption = 11;
  static const double metadata = 12;
  static const double bodyMedium = 13;
  static const double body = 14;
  static const double headline = 18;
}

/// 统一的 Typography Token 契约，消除各 Feature 中的硬编码文字样式与风格漂移。
@immutable
class AppTypography {
  final TextStyle pageTitle;
  final TextStyle sectionTitle;
  final TextStyle body;
  final TextStyle bodyMedium;
  final TextStyle metadata;
  final TextStyle caption;
  final TextStyle code;
  final TextStyle codeSmall;
  final TextStyle button;

  const AppTypography({
    required this.pageTitle,
    required this.sectionTitle,
    required this.body,
    required this.bodyMedium,
    required this.metadata,
    required this.caption,
    required this.code,
    required this.codeSmall,
    required this.button,
  });

  /// 从当前 BuildContext 构建统一排版样式。
  factory AppTypography.of(BuildContext context) =>
      AppTypography.fromTheme(Theme.of(context));

  /// 从 [ThemeData] 构建统一排版样式：给没有 BuildContext 的主题装配使用
  /// （例如把 `pageTitle` 写进 `AppBarTheme.titleTextStyle`）。
  factory AppTypography.fromTheme(ThemeData theme) {
    final colors = theme.colorScheme;
    final onSurface = colors.onSurface;
    final onSurfaceVariant = colors.onSurfaceVariant;

    return AppTypography(
      pageTitle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.25,
        color: onSurface,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      sectionTitle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        height: 1.35,
        color: onSurface,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      body: TextStyle(
        fontSize: AppTextSize.body,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.45,
        color: onSurface,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      bodyMedium: TextStyle(
        fontSize: AppTextSize.bodyMedium,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.4,
        color: onSurface,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      metadata: TextStyle(
        fontSize: AppTextSize.metadata,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.35,
        color: onSurfaceVariant,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      caption: TextStyle(
        fontSize: AppTextSize.caption,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.1,
        height: 1.3,
        color: onSurfaceVariant,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
      code: TextStyle(
        fontSize: AppTextSize.bodyMedium,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.4,
        color: onSurface,
        fontFamilyFallback: AppTheme.monospaceFallback,
      ),
      codeSmall: TextStyle(
        fontSize: AppTextSize.caption,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.3,
        color: onSurfaceVariant,
        fontFamilyFallback: AppTheme.monospaceFallback,
      ),
      button: TextStyle(
        fontSize: AppTextSize.bodyMedium,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        height: 1.2,
        color: onSurface,
        fontFamilyFallback: AppTheme.fontFallbacks,
      ),
    );
  }
}

/// 方便快速访问 Typography Token 的扩展。
extension AppTypographyExtension on BuildContext {
  AppTypography get typography => AppTypography.of(this);
}
