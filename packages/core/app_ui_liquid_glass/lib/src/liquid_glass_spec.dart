import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:app_ui/app_ui.dart';

import 'liquid_glass_intensity.dart';
import 'perf/liquid_glass_profile.dart';

/// 壁纸上的一团极光色斑。
@immutable
class LiquidGlassAurora {
  const LiquidGlassAurora({
    required this.color,
    required this.center,
    required this.radiusFactor,
  });

  final Color color;
  final Alignment center;

  /// 相对壁纸短边的半径系数。
  final double radiusFactor;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassAurora &&
      other.color == color &&
      other.center == center &&
      other.radiusFactor == radiusFactor;

  @override
  int get hashCode => Object.hash(color, center, radiusFactor);
}

/// 液态玻璃皮肤的完整视觉 Token 集。
///
/// 着色与高光遵循本皮肤自己的刻度（玻璃需要镜面、发丝线与浮层）；**圆角不是**：
/// 圆角属于设计语言，贴着 `AppTheme.radiusSmall / radiusMedium / radiusLarge` 的
/// 刻度只浮动一档，嵌套圆角一律同心，默认设计体系保持不变。
@immutable
class LiquidGlassSpec {
  const LiquidGlassSpec({
    required this.brightness,
    required this.oledDark,
    required this.intensity,
    required this.wallpaperBase,
    required this.aurora,
    required this.pageVeil,
    required this.chromeTint,
    required this.cardTint,
    required this.hairline,
    required this.rimHighlight,
    required this.innerShadow,
    required this.shadowColor,
    required this.blurSigma,
    required this.refraction,
    required this.cardRadius,
    required this.panelRadius,
    required this.barRadius,
    required this.accent,
  });

  /// 按调色板与亮度解析出 Token；App 侧主题表按 `palette × brightness` 预构建。
  factory LiquidGlassSpec.resolve({
    required AppColorPalette palette,
    required Brightness brightness,
    bool oledDark = false,
    LiquidGlassIntensity intensity = LiquidGlassIntensity.rich,
  }) {
    final colors = AppTheme.paletteColors(palette, brightness);
    final dark = brightness == Brightness.dark;

    double auroraAlpha(double base) =>
        (base * intensity.auroraAlphaScale).clamp(0.0, 1.0).toDouble();

    // 色斑取「明度阶梯」而不是调色板原色：黑白灰这类中性配色几乎没有色相差，
    // 而边缘透镜只有在真实的明暗边界上才弯得出东西。这里保留调色板的色相与饱和
    // 度，只把三团极光推到不同明度，中性主题同样能得到通透感，彩色主题不跑调。
    //
    // `saturation` 是给浅色档的门控：黑白灰的 tertiary 本身就是橄榄/米灰，推到高亮
    // 就是一块卡其，铺在浮岛底栏背后就是「花花绿绿」。浅色档只许留一点色温。
    Color blob(
      Color source,
      double lightness,
      double alpha, {
      double saturation = 1,
    }) {
      final hsl = HSLColor.fromColor(
        source.colorSpace == ui.ColorSpace.sRGB
            ? source
            : source.withValues(colorSpace: ui.ColorSpace.sRGB),
      );
      return hsl
          .withSaturation((hsl.saturation * saturation).clamp(0.0, 1.0))
          .withLightness(lightness.clamp(0.0, 1.0))
          .toColor()
          .withValues(alpha: auroraAlpha(alpha));
    }

    if (!dark) {
      // 应用背景是白色，这是设计语言，不属于皮肤可商量的范围。玻璃的形体不靠把壁纸
      // 压脏换来：u_pivot 会把纯白（明度 1.0）往下压出一点灰，玻璃自身的高光、描边与
      // 阴影负责其余部分，真正强的折射发生在**内容**（卡片、列表）滑到玻璃底下时。
      const base = Color(0xFFFFFFFF);
      return LiquidGlassSpec(
        brightness: brightness,
        oledDark: false,
        intensity: intensity,
        wallpaperBase: base,
        aurora: <LiquidGlassAurora>[
          LiquidGlassAurora(
            color: blob(colors.primary, 0.90, 0.55, saturation: 0.30),
            center: const Alignment(-0.95, -0.9),
            radiusFactor: 1.15,
          ),
          LiquidGlassAurora(
            color: blob(colors.secondary, 0.84, 0.50, saturation: 0.30),
            center: const Alignment(1.05, -0.1),
            radiusFactor: 0.95,
          ),
          LiquidGlassAurora(
            // 浅色档的三团都必须停在白色附近且低饱和：它们是「白底上的一点色温」，
            // 不是灰底更不是彩底。这块尤其要**推到屏幕外**：它一度摆在浮岛底栏正后方
            // （0.86 明度 / 0.48 α），实测在页面底部留下一片 L≈245 的灰（页面别处 252），
            // 用户读到的还是「灰」。对比一律由内容层提供，不由壁纸提供。
            color: blob(colors.tertiary, 0.90, 0.26, saturation: 0.30),
            center: const Alignment(0.35, 1.25),
            radiusFactor: 1.05,
          ),
        ],
        pageVeil: Colors.white.withValues(alpha: intensity.contentVeilAlpha),
        // 着色越薄越像玻璃，此时结构完全由「壁纸色渗透 + 清晰外缘 + 阴影」撑起，
        // 所以发丝线与投影要相应加强，否则玻璃会糊成一片看不见边界。
        //
        // 浅色的 chrome 必须**接近无色**：玻璃不是灰色板。iOS 的玻璃浮在白页上就是
        // 白的，身份靠边缘折射、发丝描边与投影，不靠把整块填灰（实测填到 0.22 α 时
        // 底栏落在 L≈220，用户读到的是「灰色玻璃」而不是「透明玻璃」）。
        chromeTint: Color.lerp(
          Colors.white,
          colors.primary,
          0.08,
        )!.withValues(alpha: (0.05 * intensity.tintAlpha).clamp(0.0, 1.0)),
        cardTint: Color.lerp(
          Colors.white,
          colors.primary,
          0.10,
        )!.withValues(alpha: (0.76 * intensity.tintAlpha).clamp(0.0, 1.0)),
        hairline: Colors.black.withValues(alpha: 0.16),
        rimHighlight: Colors.white.withValues(
          alpha: (0.95 * intensity.specularAlpha).clamp(0.0, 1.0),
        ),
        innerShadow: Colors.black.withValues(alpha: 0.06),
        // 浅色的投影要克制：blur 28 / offset 12 的软影在纯白页上会糊出一圈可见的灰带
        // （实测页面底部被压到 247）。浮起的观感主要由描边 + 上缘高光给。
        shadowColor: Colors.black.withValues(alpha: 0.08),
        blurSigma: intensity.backdropSigma,
        refraction: intensity.refraction,
        cardRadius: _cardRadius,
        panelRadius: _panelRadius,
        barRadius: _barRadius,
        accent: colors.primary,
      );
    }

    final base = oledDark ? const Color(0xFF000000) : const Color(0xFF0B0E14);
    final veilAlpha = oledDark
        ? (intensity.contentVeilAlpha + 0.08).clamp(0.0, 1.0).toDouble()
        : intensity.contentVeilAlpha;
    return LiquidGlassSpec(
      brightness: brightness,
      oledDark: oledDark,
      intensity: intensity,
      wallpaperBase: base,
      aurora: <LiquidGlassAurora>[
        LiquidGlassAurora(
          color: blob(
            colors.primary,
            oledDark ? 0.26 : 0.34,
            oledDark ? 0.50 : 0.80,
          ),
          center: const Alignment(-0.9, -0.85),
          radiusFactor: 1.2,
        ),
        LiquidGlassAurora(
          color: blob(
            colors.secondary,
            oledDark ? 0.15 : 0.21,
            oledDark ? 0.40 : 0.62,
          ),
          center: const Alignment(1.05, -0.15),
          radiusFactor: 1.0,
        ),
        LiquidGlassAurora(
          color: blob(
            colors.tertiary,
            // 底部这块是浮岛底栏背后唯一的东西：太暗的话，再透的玻璃也只会显成黑板
            // （透射材质透过黑只能得到黑）。给深色一档留出可折射的中间调。
            oledDark ? 0.16 : 0.30,
            oledDark ? 0.34 : 0.62,
          ),
          center: const Alignment(0.3, 0.95),
          radiusFactor: 1.1,
        ),
      ],
      pageVeil: base.withValues(alpha: veilAlpha),
      chromeTint: Color.lerp(
        const Color(0xFF1B1F2A),
        colors.primary,
        0.12,
      )!.withValues(alpha: (0.42 * intensity.tintAlpha).clamp(0.0, 1.0)),
      cardTint: Color.lerp(
        const Color(0xFF161A23),
        colors.primary,
        0.07,
      )!.withValues(alpha: (0.60 * intensity.tintAlpha).clamp(0.0, 1.0)),
      hairline: Colors.white.withValues(alpha: oledDark ? 0.14 : 0.20),
      rimHighlight: Colors.white.withValues(
        alpha: ((oledDark ? 0.22 : 0.34) * intensity.specularAlpha).clamp(
          0.0,
          1.0,
        ),
      ),
      innerShadow: Colors.black.withValues(alpha: oledDark ? 0.46 : 0.30),
      shadowColor: Colors.black.withValues(alpha: oledDark ? 0.0 : 0.60),
      blurSigma: intensity.backdropSigma,
      refraction: intensity.refraction,
      cardRadius: _cardRadius,
      panelRadius: _panelRadius,
      barRadius: _barRadius,
      accent: colors.primary,
    );
  }

  /// 圆角刻度：贴着 `AppTheme.radiusSmall 6 / radiusMedium 8 / radiusLarge 12` 走，
  /// 只比标准皮肤软一档。玻璃**不自创大圆角** —— 底栏 56 高配 r=28 会让两端各变成一个
  /// 整半圆，整套界面也会读成另一套设计语言。
  static const double _cardRadius = 10;
  static const double _panelRadius = 14;
  static const double _barRadius = 20;

  final Brightness brightness;
  final bool oledDark;
  final LiquidGlassIntensity intensity;

  /// 壁纸底色（Navigator 之后，全 App 连续一张）。
  final Color wallpaperBase;
  final List<LiquidGlassAurora> aurora;

  /// 页面磨砂遮罩：盖在壁纸之上、内容之下，保证正文可读。
  final Color pageVeil;

  /// 浮层/栏玻璃底色（底栏、顶栏）。
  final Color chromeTint;

  /// Sheet / Dialog / Drawer / Menu 的「厚一档」材质。
  ///
  /// 这些表面承载成段文字，透过率不能和只放几个图标的底栏相同：否则背后的内容
  /// 会直接和前景叠成两层，模糊也拉不回来。底色沿用 [chromeTint]，只把不透明度
  /// 抬到下限；一旦渲染画像关掉了 backdrop 采样（降级画像、应急开关），就基本
  /// 回到实色材质——没有模糊时，透明玻璃等于不可读。
  Color get sheetTint {
    final minAlpha = blurSigma > 0
        ? _sheetTintAlpha
        : _sheetTintAlphaWithoutBlur;
    return chromeTint.a >= minAlpha
        ? chromeTint
        : chromeTint.withValues(alpha: minAlpha);
  }

  static const double _sheetTintAlpha = 0.80;
  static const double _sheetTintAlphaWithoutBlur = 0.94;

  /// 明度自适应强度（**非负**），对应 shader 的 `u_adapt`。
  double get adaptiveVibrancy => brightness == Brightness.light ? 0.24 : 0.45;

  /// 自适应的目标明度，对应 shader 的 `u_pivot`。
  ///
  /// 必须是**双向**的：把暗处提、亮处压。深色档的目标明度要明显高于壁纸本身，否则
  /// 一块真正透射的玻璃压在 `#0B0E14` 上只会得到黑 —— 透射材质透过黑只能是黑。iOS
  /// 的深色玻璃之所以是「亮」的一块，靠的就是提暗部 + 压高亮 + 自身高光与着色。
  ///
  /// 浅色档反过来要**几乎等于白**（0.985）：白页上玻璃不该改变任何明度，那才是「透」；
  /// 它只在内容（卡片、图片、列表）滑到玻璃底下时把暗部提起来，那才是 iOS 的磨砂行为。
  /// 早先定在 0.80、后来定在 0.94，都仍被读成「灰色玻璃」——白页上的每一级压低都是灰。
  double get adaptivePivot => brightness == Brightness.light ? 0.985 : 0.30;

  /// 穹顶法线的镜面高光强度（含边缘菲涅尔），对应 shader 的 `u_spec`。
  ///
  /// 深色对比更强，高光给得比浅色多一点；0 表示关闭（降级画像会把折射归零，这里
  /// 由调用方按比例衰减）。
  double get specularStrength => brightness == Brightness.light ? 0.30 : 0.45;

  /// 整块面板的薄透镜放大比例。
  ///
  /// iOS 的 Lensing 是「整块玻璃都是透镜」：只在一窄条边缘折射，看着就是贴了一圈
  /// 玻璃边，而不是一块有厚度的镜。
  double get lensMagnify => 0.07;

  /// 被推入的页面材质。
  ///
  /// [pageVeil] 是为「盖在唯一那张极光壁纸上」调的，透明度很高；路由页面背后是
  /// 另一个页面的**活内容**，同样的透明度会让上一层的文字直接透过来。这里把遮罩
  /// 朝壁纸底色插值到接近实色：仍留一点通透，但正文只属于自己的页面。
  Color get routeVeil => Color.lerp(pageVeil, wallpaperBase, 0.8)!;

  /// 卡片/分区玻璃底色。
  final Color cardTint;

  /// 1px 发丝描边。
  final Color hairline;

  /// 上缘镜面高光。
  final Color rimHighlight;

  /// 内侧底部投影（营造厚度）。
  final Color innerShadow;

  /// 外阴影。
  final Color shadowColor;

  final double blurSigma;

  /// 边缘折射强度（归一化 0..1）；0 表示只模糊不折射。
  final double refraction;
  final double cardRadius;
  final double panelRadius;
  final double barRadius;

  /// 强调色，用于选中态玻璃的染色。
  final Color accent;

  bool get isDark => brightness == Brightness.dark;

  /// 按设备/无障碍画像降级：关闭模糊或降低 sigma。
  ///
  /// 折射与模糊一样要采样 backdrop，因此跟随同一个开关：关闭模糊时一并关掉。
  LiquidGlassSpec appliedTo(LiquidGlassProfile profile) {
    if (profile.blurEnabled) {
      final scale = profile.blurSigmaScale;
      if (scale == 1) return this;
      return copyWith(blurSigma: blurSigma * scale);
    }
    if (blurSigma == 0 && refraction == 0) return this;
    return copyWith(blurSigma: 0, refraction: 0);
  }

  LiquidGlassSpec copyWith({
    Brightness? brightness,
    bool? oledDark,
    LiquidGlassIntensity? intensity,
    Color? wallpaperBase,
    List<LiquidGlassAurora>? aurora,
    Color? pageVeil,
    Color? chromeTint,
    Color? cardTint,
    Color? hairline,
    Color? rimHighlight,
    Color? innerShadow,
    Color? shadowColor,
    double? blurSigma,
    double? refraction,
    double? cardRadius,
    double? panelRadius,
    double? barRadius,
    Color? accent,
  }) {
    return LiquidGlassSpec(
      brightness: brightness ?? this.brightness,
      oledDark: oledDark ?? this.oledDark,
      intensity: intensity ?? this.intensity,
      wallpaperBase: wallpaperBase ?? this.wallpaperBase,
      aurora: aurora ?? this.aurora,
      pageVeil: pageVeil ?? this.pageVeil,
      chromeTint: chromeTint ?? this.chromeTint,
      cardTint: cardTint ?? this.cardTint,
      hairline: hairline ?? this.hairline,
      rimHighlight: rimHighlight ?? this.rimHighlight,
      innerShadow: innerShadow ?? this.innerShadow,
      shadowColor: shadowColor ?? this.shadowColor,
      blurSigma: blurSigma ?? this.blurSigma,
      refraction: refraction ?? this.refraction,
      cardRadius: cardRadius ?? this.cardRadius,
      panelRadius: panelRadius ?? this.panelRadius,
      barRadius: barRadius ?? this.barRadius,
      accent: accent ?? this.accent,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassSpec &&
      other.brightness == brightness &&
      other.oledDark == oledDark &&
      other.intensity == intensity &&
      other.wallpaperBase == wallpaperBase &&
      ListEquality().equals(other.aurora, aurora) &&
      other.pageVeil == pageVeil &&
      other.chromeTint == chromeTint &&
      other.cardTint == cardTint &&
      other.hairline == hairline &&
      other.rimHighlight == rimHighlight &&
      other.innerShadow == innerShadow &&
      other.shadowColor == shadowColor &&
      other.blurSigma == blurSigma &&
      other.refraction == refraction &&
      other.cardRadius == cardRadius &&
      other.panelRadius == panelRadius &&
      other.barRadius == barRadius &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(
    brightness,
    oledDark,
    intensity,
    wallpaperBase,
    Object.hashAll(aurora),
    pageVeil,
    chromeTint,
    cardTint,
    hairline,
    rimHighlight,
    innerShadow,
    shadowColor,
    blurSigma,
    refraction,
    cardRadius,
    panelRadius,
    barRadius,
    accent,
  );
}

/// 让 [LiquidGlassSpec] 随 [ThemeData] 传播到路由与 Overlay 子树。
@immutable
class LiquidGlassSpecExtension
    extends ThemeExtension<LiquidGlassSpecExtension> {
  const LiquidGlassSpecExtension({required this.spec});

  final LiquidGlassSpec spec;

  @override
  LiquidGlassSpecExtension copyWith({LiquidGlassSpec? spec}) {
    return LiquidGlassSpecExtension(spec: spec ?? this.spec);
  }

  @override
  LiquidGlassSpecExtension lerp(
    ThemeExtension<LiquidGlassSpecExtension>? other,
    double t,
  ) {
    if (other is LiquidGlassSpecExtension) return other;
    return this;
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassSpecExtension && other.spec == spec;

  @override
  int get hashCode => spec.hashCode;
}

/// 极简列表相等比较，避免为一个比较引入 collection 依赖。
class ListEquality {
  const ListEquality();

  static bool _of<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool equals<T>(List<T> a, List<T> b) => _of(a, b);
}
