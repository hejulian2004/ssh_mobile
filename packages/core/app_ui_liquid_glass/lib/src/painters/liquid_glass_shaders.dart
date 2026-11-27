import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'liquid_glass_filters.dart';

/// 折射（backdrop displacement）shader 的加载、缓存与降级。
///
/// 引擎能力：`ImageFilter.shader` 把「滤镜输入」作为 `sampler2D` 交给自定义
/// fragment shader —— 在 `BackdropFilter` 下这个输入就是背后内容，因此圆角面板
/// 边缘可以做真正的透镜弯折与色散，而不是在玻璃上再叠一层贴图。
///
/// 约束（见本包 AGENTS）：
///  * 只有 Impeller 后端支持；[isSupported] 为 false 或加载失败时本类一律返回
///    `null`，调用方回落到 [LiquidGlassFilters.blur]。Skia 后端与标准模式零影响。
///  * 只在真的有 backdrop 的元素上使用（浮岛底栏 / Dialog / Sheet / 菜单）。
///  * 滤镜按参数量化缓存；键空间由 spec 的离散取值决定，数量天然有界，因此不做
///    LRU 淘汰 —— `FragmentShader` 是原生资源，可能仍被在渲染中的 ImageFilter
///    引用，中途 dispose 会造成释放后使用。
abstract final class LiquidGlassShaders {
  /// 皮肤 shader 源码（同时用于 Dart ↔ GLSL 契约测试）。
  static const String shaderAsset = 'shaders/liquid_glass.frag';

  /// 依次尝试的 asset key：包内 shader 在产物里带 `packages/<pkg>/` 前缀，
  /// 少数打包路径会把它展平，因此两种 key 都试一次。
  static const List<String> assetKeys = <String>[
    'packages/app_ui_liquid_glass/shaders/liquid_glass.frag',
    shaderAsset,
  ];

  /// GLSL 侧必须由 Dart 写入的 uniform 名（顺序无关，按名字绑定）。
  static const List<String> uniformNames = <String>[
    'u_radius',
    'u_band',
    'u_strength',
    'u_chromatic',
    'u_magnify',
    'u_saturation',
    'u_lift',
    'u_frost',
    'u_adapt',
    'u_spec',
    'u_light_x',
    'u_light_y',
    'u_pivot',
  ];

  /// 默认光源方向（切空间 xy，左上打光）。
  ///
  /// 皮肤不碰传感器：想让高光跟着设备倾斜动，由 App 侧把新方向传进
  /// [edgeLens] 的 `lightDir`（本包禁止依赖平台通道与传感器插件）。
  static const ui.Offset defaultLightDir = ui.Offset(-0.55, -0.75);

  /// shader 就绪通知：加载完成后让已构建的玻璃面板从纯模糊升到折射。
  static final ValueNotifier<bool> ready = ValueNotifier<bool>(false);

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static Object? _failure;
  static final Map<String, ui.FragmentShader> _shaders =
      <String, ui.FragmentShader>{};
  static final Map<String, ui.ImageFilter> _filters =
      <String, ui.ImageFilter>{};

  /// 应急开关：置 false 后一律回落纯模糊。用于低端机排障，以及
  /// `--no-enable-impeller` 启动时 `isShaderFilterSupported` 仍报 true、
  /// 但 lens 实际不渲染的后端。
  static bool enabled = true;

  /// 折射滤镜是否再复合一层高斯模糊（先弯折、后化开）。
  ///
  /// 共享 backdrop 上的复合滤镜有已知的重复栅格化性能回归
  /// （flutter/flutter#181743），帧率异常时置 false 只保留折射。
  static bool composeBlur = true;

  /// 当前后端是否支持把自定义 shader 当作 image filter。
  static bool get isSupported =>
      enabled && !kIsWeb && ui.ImageFilter.isShaderFilterSupported;

  /// shader 是否已编译可用。
  static bool get isReady => _program != null;

  /// 最近一次加载/构建失败的原因（诊断与测试用；不影响回落路径）。
  static Object? get failure => _failure;

  static int get cachedLensCount => _filters.length;

  /// 预热：幂等，重复调用只发起一次加载。
  static Future<void> warmUp() {
    if (!isSupported) return Future<void>.value();
    return _loading ??= _load();
  }

  static Future<void> _load() async {
    Object? lastError;
    for (final key in assetKeys) {
      try {
        _program = await ui.FragmentProgram.fromAsset(key);
        _failure = null;
        ready.value = true;
        return;
      } catch (error) {
        lastError = error;
      }
    }
    // 加载失败是终态：整个进程生命周期内都走纯模糊，不再重试。
    _failure = lastError;
  }

  /// 边缘透镜滤镜：折射 +（[sigmaPx] > 0 时）高斯模糊的复合滤镜。
  ///
  /// 返回 `null` 表示不可用（shader 未就绪、强度为 0 或后端不支持），调用方
  /// 必须自行回落到纯模糊。参数按 1/4 逻辑像素量化，保证缓存键空间有界。
  static ui.ImageFilter? edgeLens({
    required double strengthPx,
    required double radiusPx,
    required double sigmaPx,
    double bandPx = 26,
    double chromatic = 3,
    double magnify = 0.012,
    double saturation = 1.3,
    double lift = 0.0,
    double frost = 4,
    double adapt = 0.0,
    double pivot = 0.5,
    double spec = 0.0,
    ui.Offset lightDir = defaultLightDir,
  }) {
    final program = _program;
    if (program == null || strengthPx <= 0) return null;

    final strength = _quantize(strengthPx);
    final radius = _quantize(radiusPx);
    final band = _quantize(bandPx);
    final sigma = _quantize(sigmaPx);
    final spread = _roundTo(chromatic, 100);
    final lens = _roundTo(magnify, 1000);
    final sat = _roundTo(saturation, 100);
    final liftQ = _roundTo(lift, 100);
    final frostQ = _roundTo(frost, 10);
    final adaptQ = _roundTo(adapt, 100);
    final pivotQ = _roundTo(pivot, 100);
    final specQ = _roundTo(spec, 100);
    final lightX = _roundTo(lightDir.dx, 100);
    final lightY = _roundTo(lightDir.dy, 100);
    final key =
        '$radius|$band|$strength|$spread|$lens|$sat|$liftQ|$frostQ'
        '|$adaptQ|$pivotQ|$specQ|$lightX|$lightY|$sigma';

    final cached = _filters[key];
    if (cached != null) return cached;

    try {
      final shader = program.fragmentShader()
        ..getUniformFloat(uniformNames[0]).set(radius)
        ..getUniformFloat(uniformNames[1]).set(band)
        ..getUniformFloat(uniformNames[2]).set(strength)
        ..getUniformFloat(uniformNames[3]).set(spread)
        ..getUniformFloat(uniformNames[4]).set(lens)
        ..getUniformFloat(uniformNames[5]).set(sat)
        ..getUniformFloat(uniformNames[6]).set(liftQ)
        ..getUniformFloat(uniformNames[7]).set(frostQ)
        ..getUniformFloat(uniformNames[8]).set(adaptQ)
        ..getUniformFloat(uniformNames[9]).set(specQ)
        ..getUniformFloat(uniformNames[10]).set(lightX)
        ..getUniformFloat(uniformNames[11]).set(lightY)
        ..getUniformFloat(uniformNames[12]).set(pivotQ);
      ui.ImageFilter filter = ui.ImageFilter.shader(shader);

      // 先弯折再磨砂：折射发生在清晰内容上，模糊负责把弯折结果化开。
      final blur = composeBlur ? LiquidGlassFilters.blur(sigma) : null;
      if (blur != null) {
        try {
          filter = ui.ImageFilter.compose(outer: blur, inner: filter);
        } catch (error) {
          // 少数后端不支持 shader 与 blur 复合：只保留折射。
          _failure = error;
        }
      }

      _shaders[key] = shader;
      _filters[key] = filter;
      return filter;
    } catch (error) {
      _failure = error;
      return null;
    }
  }

  static double _quantize(double value) => (value * 4).roundToDouble() / 4;

  static double _roundTo(double value, double factor) =>
      (value * factor).roundToDouble() / factor;

  /// 测试用：清空滤镜与程序（测试环境不产生光栅，可安全 dispose）。
  static void clearCacheForTest() {
    for (final shader in _shaders.values) {
      shader.dispose();
    }
    _shaders.clear();
    _filters.clear();
    _program = null;
    _loading = null;
    _failure = null;
    ready.value = false;
  }
}
