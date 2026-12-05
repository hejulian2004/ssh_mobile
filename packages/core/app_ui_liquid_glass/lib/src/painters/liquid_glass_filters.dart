import 'dart:ui' as ui;

/// 模糊滤镜缓存。
///
/// 玻璃元素数量多且每帧重建，`ImageFilter.blur` 因此按 sigma 缓存复用，
/// 避免逐帧分配原生滤镜对象。
abstract final class LiquidGlassFilters {
  static final Map<double, ui.ImageFilter> _blur = <double, ui.ImageFilter>{};

  /// 返回 sigma 对应的对称高斯模糊滤镜（sigma<=0 返回 null）。
  static ui.ImageFilter? blur(double sigma) {
    if (sigma <= 0) return null;
    // 0.25px 量化，避免连续插值产生无界的缓存条目。
    final quantized = (sigma * 4).roundToDouble() / 4;
    return _blur.putIfAbsent(
      quantized,
      () => ui.ImageFilter.blur(sigmaX: quantized, sigmaY: quantized),
    );
  }

  /// 测试用：清空缓存。
  static void clearCacheForTest() => _blur.clear();

  static int get cachedBlurCount => _blur.length;
}
