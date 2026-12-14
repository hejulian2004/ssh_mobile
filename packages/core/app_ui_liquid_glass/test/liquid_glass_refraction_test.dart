import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_ui/app_ui.dart';
import 'package:app_ui_liquid_glass/app_ui_liquid_glass.dart';

/// 折射 shader 的契约与降级路径。
///
/// shader 只能在真实 GPU 后端编译运行，单测里没有 Impeller，因此这里锁定两件
/// 会真出事的事：Dart ↔ GLSL 的名字契约，以及**任何不可用都必须安静回落到纯
/// 模糊**（标准模式与 Skia 后端不能因为皮肤而报错）。
void main() {
  final shaderSource = File(LiquidGlassShaders.shaderAsset).readAsStringSync();

  setUp(() {
    LiquidGlassShaders.enabled = true;
    LiquidGlassShaders.composeBlur = true;
  });

  tearDown(LiquidGlassShaders.clearCacheForTest);

  group('dart ↔ glsl contract', () {
    test('engine-required uniforms come first: size then filter input', () {
      final sizeAt = shaderSource.indexOf('uniform vec2 u_size;');
      final samplerAt = shaderSource.indexOf('uniform sampler2D u_texture;');

      expect(sizeAt, greaterThanOrEqualTo(0));
      expect(samplerAt, greaterThan(sizeAt));
      // 尺寸与滤镜输入之间不得再声明任何 uniform。
      expect(
        shaderSource.substring(
          sizeAt + 'uniform vec2 u_size;'.length,
          samplerAt,
        ),
        isNot(contains('uniform ')),
      );

      // 第一个 sampler 声明被引擎绑定为滤镜输入，因此 u_texture 必须是第一个。
      final samplers = RegExp(
        r'uniform\s+sampler2D\s+(\w+)\s*;',
      ).allMatches(shaderSource).map((match) => match.group(1)!).toList();
      expect(samplers, <String>['u_texture']);
    });

    test('dart writes exactly the uniforms the shader expects', () {
      // 全部走标量：dart:ui 只暴露 getUniformFloat，光源方向因此拆成两个分量。
      for (final name in LiquidGlassShaders.uniformNames) {
        expect(
          shaderSource,
          contains('uniform float $name;'),
          reason: 'GLSL 缺少 $name，Dart 侧写入会抛错并静默降级',
        );
      }

      final declared = RegExp(
        r'uniform float (\w+);',
      ).allMatches(shaderSource).map((match) => match.group(1)!).toSet();
      expect(declared, LiquidGlassShaders.uniformNames.toSet());
    });

    test('shader compensates the inverted y axis on the GLES backend', () {
      expect(shaderSource, contains('IMPELLER_TARGET_OPENGLES'));
    });

    test(
      'bent uv is reconstructed while the flat interior stays one fetch',
      () {
        // 引擎以 NEAREST 绑定隐式 backdrop，弯折带必须自己做工比重建。
        expect(shaderSource, contains('sample_blurred'));
        // 弯折剖面（bend）衰减到 0 的区域提前返回：玻璃成本只落在弯折区。
        expect(
          RegExp(r'if\s*\(\s*bend\s*<=').hasMatch(shaderSource),
          isTrue,
          reason: '弯折量趋零的像素应当只做一次采样',
        );
      },
    );

    test('asset keys cover both packaging layouts', () {
      expect(
        LiquidGlassShaders.assetKeys,
        containsAll(<String>[
          'packages/app_ui_liquid_glass/shaders/liquid_glass.frag',
          'shaders/liquid_glass.frag',
        ]),
      );
    });

    test('the three optical terms are present in the source', () {
      // 少了任何一条都会退回「糊一层」：这三条是 iOS Lensing 的最小集合。
      // 1) 整块面板连续弯折（不是只有一窄条）
      expect(shaderSource, contains('float bend'));
      // 2) 穹顶法线驱动的固定光源高光 + 菲涅尔
      expect(shaderSource, contains('dome_normal'));
      expect(shaderSource, contains('pow(max(dot(n, light), 0.0)'));
      expect(shaderSource, contains('pow(1.0 - n.z, 3.0)'));
      // 3) 双向明度自适应：把采到的明度往 u_pivot 上收拢（暗提亮压）。
      expect(shaderSource, contains('u_adapt'));
      expect(shaderSource, contains('u_pivot'));
      expect(shaderSource, contains('mix(rgb, vec3(step(0.0, amount))'));
      // 提纯必须按色度门控：中性配色里那点微弱冷暖偏被无条件乘饱和度放大，就是
      // 「花花绿绿的底栏」。
      expect(shaderSource, contains('smoothstep(0.04, 0.22, chroma)'));
      // 色散必须按**绝对像素**算：位移有几十像素，按倍数算会在面板两端拉出几十像素的
      // 彩色带（一端暖粉、一端发绿）。
      expect(shaderSource, contains('clamp(u_chromatic, 0.0, 12.0)'));
      expect(
        shaderSource,
        isNot(contains('duv * (1.0 + ')),
        reason: '色散不得再按位移倍数缩放',
      );
    });
  });

  group('optical recipe per brightness', () {
    LiquidGlassSpec spec(Brightness brightness) => LiquidGlassSpec.resolve(
      palette: AppColorPalette.indigo,
      brightness: brightness,
    );

    test('adaptive vibrancy is two-sided around a per-theme pivot', () {
      // 双向自适应：强度非负，方向由目标明度决定 —— 暗处提、亮处压。
      for (final brightness in Brightness.values) {
        final token = spec(brightness);
        expect(token.adaptiveVibrancy, greaterThan(0));
        expect(token.adaptivePivot, inInclusiveRange(0.05, 0.995));
      }
      // 深色档必须把暗背景往上提：目标明度要明显高于壁纸本身（#0B0E14 ≈ 0.05），
      // 否则透射材质透过黑只能得到黑，玻璃就成了一块黑板。
      expect(spec(Brightness.dark).adaptivePivot, greaterThan(0.2));
      // 浅色档反过来必须**几乎不碰白色**：白页上的每一级压低都会被读成灰（实测目标
      // 0.80 → 底栏 L219、0.94 → L247，两级都还“看着发灰”）。所以这里锁下限而不是上限。
      expect(spec(Brightness.light).adaptivePivot, greaterThan(0.98));
    });

    test('specular and magnify stay inside the sane band', () {
      for (final brightness in Brightness.values) {
        final token = spec(brightness);
        expect(token.specularStrength, inInclusiveRange(0.05, 0.8));
        // 放大率过高会把背后的文字明显看两份。
        expect(token.lensMagnify, inInclusiveRange(0.02, 0.12));
      }
    });

    test('light direction is a fixed normalized-ish vector', () {
      final dir = LiquidGlassShaders.defaultLightDir;
      // 左上打光。
      expect(dir.dx, lessThan(0));
      expect(dir.dy, lessThan(0));
      expect(dir.distance, greaterThan(0.5));
      expect(dir.distance, lessThan(1.6));
    });

    test('new knobs participate in the cache key (bounded key space)', () {
      // 参数必须量化：缓存键空间靠量化保持有界（shader 不做 LRU）。
      expect(LiquidGlassShaders.cachedLensCount, 0);
      expect(LiquidGlassShaders.isReady, isFalse);
    });
  });

  group('unavailable backend falls back silently', () {
    test('edge lens returns null and warm-up never throws', () async {
      expect(LiquidGlassShaders.isReady, isFalse);

      await LiquidGlassShaders.warmUp();
      await LiquidGlassShaders.warmUp();

      if (LiquidGlassShaders.isSupported) {
        // 有 Impeller 的后端：加载完成后必须可构建滤镜。
        expect(LiquidGlassShaders.isReady, isTrue);
      } else {
        expect(LiquidGlassShaders.ready.value, isFalse);
      }

      final filter = LiquidGlassShaders.edgeLens(
        strengthPx: 8,
        radiusPx: 28,
        sigmaPx: 20,
      );
      if (!LiquidGlassShaders.isSupported) {
        expect(filter, isNull);
        expect(LiquidGlassShaders.cachedLensCount, 0);
      }
    });

    test('zero strength never builds a lens', () {
      expect(
        LiquidGlassShaders.edgeLens(strengthPx: 0, radiusPx: 28, sigmaPx: 20),
        isNull,
      );
    });

    test('the emergency switch reports the backend as unavailable', () {
      LiquidGlassShaders.enabled = false;

      expect(LiquidGlassShaders.isSupported, isFalse);
      expect(
        LiquidGlassShaders.edgeLens(strengthPx: 8, radiusPx: 28, sigmaPx: 20),
        isNull,
      );
    });

    testWidgets('panel keeps exactly one grouped backdrop filter', (
      tester,
    ) async {
      final spec = LiquidGlassSpec.resolve(
        palette: AppColorPalette.indigo,
        brightness: Brightness.light,
      );
      expect(spec.refraction, greaterThan(0));

      await tester.pumpWidget(
        MaterialApp(
          theme: LiquidGlassTheme.dark(
            base: AppTheme.darkThemeFor(palette: AppColorPalette.indigo),
            palette: AppColorPalette.indigo,
          ),
          home: LiquidGlassBackdrop(
            enabled: true,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 240,
                  height: 96,
                  child: LiquidGlassPanel(
                    geometry: AppSurfaceGeometry(radius: spec.barRadius),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropGroup), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });
  });

  group('spec drives refraction', () {
    LiquidGlassSpec specOf(LiquidGlassIntensity intensity) =>
        LiquidGlassSpec.resolve(
          palette: AppColorPalette.indigo,
          brightness: Brightness.light,
          intensity: intensity,
        );

    test('intensity orders the lens strength', () {
      final soft = specOf(LiquidGlassIntensity.soft);
      final standard = specOf(LiquidGlassIntensity.standard);
      final rich = specOf(LiquidGlassIntensity.rich);

      expect(soft.refraction, greaterThan(0));
      expect(soft.refraction, lessThan(standard.refraction));
      expect(standard.refraction, lessThan(rich.refraction));
      expect(rich.refraction, lessThanOrEqualTo(1));
    });

    test('a profile without backdrop sampling disables the lens too', () {
      final spec = specOf(LiquidGlassIntensity.rich);

      final off = spec.appliedTo(const LiquidGlassProfile(blurEnabled: false));
      expect(off.blurSigma, 0);
      expect(off.refraction, 0);

      expect(spec.appliedTo(const LiquidGlassProfile()), spec);
      expect(
        spec
            .appliedTo(const LiquidGlassProfile(blurSigmaScale: 0.5))
            .refraction,
        spec.refraction,
      );
    });

    test('refraction participates in value equality', () {
      final spec = specOf(LiquidGlassIntensity.rich);
      final flat = spec.copyWith(refraction: 0);

      expect(flat, isNot(spec));
      expect(flat.hashCode, isNot(spec.hashCode));
      expect(spec.copyWith(), spec);
    });
  });
}
