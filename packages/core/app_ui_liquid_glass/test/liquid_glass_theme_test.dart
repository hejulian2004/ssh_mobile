import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';

ThemeData _glassLight({
  AppColorPalette palette = AppColorPalette.indigo,
  LiquidGlassIntensity intensity = LiquidGlassIntensity.rich,
}) => LiquidGlassTheme.light(
  base: AppTheme.lightThemeFor(palette: palette),
  palette: palette,
  intensity: intensity,
);

void main() {
  group('theme transform', () {
    test('keeps app_ui tokens and registers the skin', () {
      final theme = _glassLight();

      expect(theme.extension<ExtendedColors>(), isNotNull);
      expect(theme.extension<AppSurfaceStyleExtension>(), isNotNull);
      expect(theme.extension<LiquidGlassSpecExtension>(), isNotNull);
      expect(
        theme.extension<ExtendedColors>()!.terminalBg,
        AppTheme.lightThemeFor().extension<ExtendedColors>()!.terminalBg,
      );
    });

    test('surfaces become translucent and elevation is flattened', () {
      final base = AppTheme.lightThemeFor();
      final theme = _glassLight();

      expect(theme.scaffoldBackgroundColor.a, lessThan(1));
      expect(theme.cardTheme.color!.a, lessThan(1));
      expect(theme.cardTheme.elevation, 0);
      expect(theme.appBarTheme.elevation, 0);
      expect(theme.appBarTheme.scrolledUnderElevation, 0);
      expect(
        theme.scaffoldBackgroundColor,
        isNot(base.scaffoldBackgroundColor),
      );
    });

    test('every palette and brightness resolves a distinct skin', () {
      final seen = <LiquidGlassSpec>{};
      for (final palette in AppColorPalette.values) {
        final light = LiquidGlassTheme.light(
          base: AppTheme.lightThemeFor(palette: palette),
          palette: palette,
        ).extension<LiquidGlassSpecExtension>()!.spec;
        final dark = LiquidGlassTheme.dark(
          base: AppTheme.darkThemeFor(palette: palette),
          palette: palette,
        ).extension<LiquidGlassSpecExtension>()!.spec;
        final oled = LiquidGlassTheme.dark(
          base: AppTheme.darkThemeFor(oledDark: true, palette: palette),
          palette: palette,
          oledDark: true,
        ).extension<LiquidGlassSpecExtension>()!.spec;

        expect(light.isDark, isFalse);
        expect(dark.isDark, isTrue);
        expect(oled.oledDark, isTrue);
        // OLED 纯黑保留纯黑壁纸，不牺牲黑位。
        expect(oled.wallpaperBase, const Color(0xFF000000));
        expect(dark.shadowColor.a, greaterThan(oled.shadowColor.a));
        seen.addAll(<LiquidGlassSpec>[light, dark, oled]);
      }
      expect(seen.length, AppColorPalette.values.length * 3);
    });

    test('monochrome palette keeps a neutral aurora', () {
      final spec = LiquidGlassTheme.light(
        base: AppTheme.lightThemeFor(),
        palette: AppColorPalette.monochrome,
      ).extension<LiquidGlassSpecExtension>()!.spec;

      expect(spec.aurora, hasLength(3));
      expect(
        spec.accent,
        AppTheme.paletteColors(
          AppColorPalette.monochrome,
          Brightness.light,
        ).primary,
      );
    });

    test('light aurora stays a whisper of hue for every palette', () {
      // 浅色斑只许留一点色温：黑白灰的 tertiary 本身就是橄榄/米灰，不压饱和就会在浮岛
      // 底栏背后变成一块卡其（实测底栏左端暖粉、右端卡其绿 = 「花花绿绿」）。
      for (final palette in AppColorPalette.values) {
        final light = LiquidGlassTheme.light(
          base: AppTheme.lightThemeFor(palette: palette),
          palette: palette,
        ).extension<LiquidGlassSpecExtension>()!.spec;
        for (final blob in light.aurora) {
          expect(
            HSLColor.fromColor(blob.color).saturation,
            lessThanOrEqualTo(0.32),
            reason: '$palette 的浅色斑饱和度过高，会把白底染成色块',
          );
        }
      }
    });

    test('light chrome is a whisper, dark pivot lifts the blacks', () {
      // 「玻璃不是灰色板」：填充不提供身份，描边/高光/阴影才提供。
      double luma(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

      final light = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.light,
      );
      final composited = Color.alphaBlend(
        light.chromeTint,
        light.wallpaperBase,
      );
      // 填充最多吃掉一点点亮度。
      expect(
        luma(light.wallpaperBase) - luma(composited),
        lessThan(0.05),
        reason: '浅色 chrome 填太多，底栏就成灰板（实测踩过：L 219 / 页面 252）',
      );
      // 自适应在白页上几乎不动：只有内容滑到玻璃底下时才起作用。
      expect(
        (1 - light.adaptivePivot) * light.adaptiveVibrancy,
        lessThan(0.05),
      );

      // 深色相反：必须把暗部提起来，否则透射材质透过黑只能得到黑。
      final dark = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.dark,
      );
      final lift =
          (dark.adaptivePivot - luma(dark.wallpaperBase)) *
          dark.adaptiveVibrancy;
      expect(lift, greaterThan(0.08), reason: '深色不提升暗部，底栏就是黑板');
    });

    test('intensity drives blur and tint opacity', () {
      LiquidGlassSpec specOf(LiquidGlassIntensity intensity) =>
          LiquidGlassSpec.resolve(
            palette: AppColorPalette.indigo,
            brightness: Brightness.light,
            intensity: intensity,
          );

      final soft = specOf(LiquidGlassIntensity.soft);
      final standard = specOf(LiquidGlassIntensity.standard);
      final rich = specOf(LiquidGlassIntensity.rich);

      expect(soft.blurSigma, lessThan(standard.blurSigma));
      expect(standard.blurSigma, lessThan(rich.blurSigma));
      expect(rich.chromeTint.a, lessThan(soft.chromeTint.a));
      expect(rich.pageVeil.a, lessThan(soft.pageVeil.a));
    });
  });

  group('render profile', () {
    test('OLED spec darkens aurora and drops the outer shadow', () {
      final dark = LiquidGlassSpec.resolve(
        palette: AppColorPalette.ocean,
        brightness: Brightness.dark,
      );
      final oled = LiquidGlassSpec.resolve(
        palette: AppColorPalette.ocean,
        brightness: Brightness.dark,
        oledDark: true,
      );

      expect(oled.aurora.first.color.a, lessThan(dark.aurora.first.color.a));
      expect(oled.shadowColor.a, 0);
    });

    test('profile disables blur when the system asks for it', () {
      final spec = LiquidGlassSpec.resolve(
        palette: AppColorPalette.indigo,
        brightness: Brightness.light,
      );
      const off = LiquidGlassProfile(blurEnabled: false);
      const half = LiquidGlassProfile(blurSigmaScale: 0.5);

      expect(spec.appliedTo(off).blurSigma, 0);
      expect(spec.appliedTo(half).blurSigma, spec.blurSigma * 0.5);
      expect(spec.appliedTo(const LiquidGlassProfile()), spec);
    });

    test(
      'overlay material stays denser than the bar and opaque without blur',
      () {
        final spec = LiquidGlassSpec.resolve(
          palette: AppColorPalette.monochrome,
          brightness: Brightness.light,
        );

        // Sheet / Dialog 承载成段文字，透过率必须低于只放图标的底栏。
        expect(spec.sheetTint.a, greaterThan(spec.chromeTint.a));
        // 关掉 backdrop 采样就没有模糊兜底，此时半透明玻璃等于不可读。
        expect(
          spec
              .appliedTo(const LiquidGlassProfile(blurEnabled: false))
              .sheetTint
              .a,
          greaterThanOrEqualTo(0.9),
        );
      },
    );

    test('pushed routes use a denser material than the wallpaper veil', () {
      final spec = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.light,
      );

      // 路由页背后是另一个页面的活内容，壁纸那一档透明度会让上层文字透过来。
      expect(spec.routeVeil.a, greaterThan(spec.pageVeil.a));
      expect(spec.routeVeil.a, greaterThan(0.85));
    });

    test('radii stay on the project scale, not a private glass scale', () {
      final spec = LiquidGlassSpec.resolve(
        palette: AppColorPalette.monochrome,
        brightness: Brightness.light,
      );

      // 项目的圆角刻度是 AppTheme.radiusSmall 6 / radiusMedium 8 / radiusLarge 12。
      expect(spec.cardRadius, lessThanOrEqualTo(AppTheme.radiusLarge));
      expect(spec.panelRadius, lessThanOrEqualTo(AppTheme.radiusLarge + 2));
      // 底栏 56 高：圆角绝不能再是半个高度，那等于两端各一个整半圆。
      expect(spec.barRadius * 2, lessThan(56));
      // 胶囊圆角与底栏同心：内圆角 = 外圆角 − 上下留白。
      expect(
        LiquidGlassTabPill.pillRadiusFor(
          band: 45.3,
          barRadius: spec.barRadius,
          gap: 5.35,
        ),
        closeTo(spec.barRadius - 5.35, 0.001),
      );
      // 但绝不超过高度的一半（那会变成整半圆弧的端头）。
      expect(
        LiquidGlassTabPill.pillRadiusFor(band: 16, barRadius: 20, gap: 0),
        8,
      );
      // 留白比底栏圆角还大时不能给出负圆角。
      expect(
        LiquidGlassTabPill.pillRadiusFor(band: 40, barRadius: 10, gap: 20),
        0,
      );
    });
  });

  group('blur filter cache', () {
    test('reuses one native filter per quantised sigma', () {
      LiquidGlassFilters.clearCacheForTest();
      final first = LiquidGlassFilters.blur(20);
      final again = LiquidGlassFilters.blur(20);
      final quantised = LiquidGlassFilters.blur(20.05);

      expect(identical(first, again), isTrue);
      expect(identical(first, quantised), isTrue);
      expect(LiquidGlassFilters.blur(0), isNull);
      expect(LiquidGlassFilters.blur(-1), isNull);
    });
  });
}
