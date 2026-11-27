/// 液态玻璃皮肤浓度档位。
///
/// 档位只影响「通透感」的强度（模糊 sigma、着色不透明度、高光强度与页面磨砂
/// 遮罩），不改变布局、圆角刻度或交互语义。
enum LiquidGlassIntensity {
  /// 克制的技术玻璃：低模糊、强可读。
  soft(
    backdropSigma: 12,
    tintAlpha: 1.22,
    specularAlpha: 0.7,
    contentVeilAlpha: 0.80,
    auroraAlphaScale: 0.7,
    refraction: 0.35,
  ),

  /// 平衡档。
  standard(
    backdropSigma: 20,
    tintAlpha: 1.0,
    specularAlpha: 1.0,
    contentVeilAlpha: 0.60,
    auroraAlphaScale: 1.0,
    refraction: 0.55,
  ),

  /// iOS 26 式强液态玻璃：明显通透与高光（本仓库 Full App 默认档）。
  rich(
    backdropSigma: 30,
    tintAlpha: 0.8,
    specularAlpha: 1.3,
    contentVeilAlpha: 0.46,
    auroraAlphaScale: 1.15,
    refraction: 0.8,
  );

  const LiquidGlassIntensity({
    required this.backdropSigma,
    required this.tintAlpha,
    required this.specularAlpha,
    required this.contentVeilAlpha,
    required this.auroraAlphaScale,
    required this.refraction,
  });

  /// 浮层 backdrop 模糊 sigma（px）。为 0 时退化为纯着色。
  final double backdropSigma;

  /// 面板着色不透明度倍率：越大越「实」，越小越「透」。
  final double tintAlpha;

  /// 边缘镜面高光强度倍率。
  final double specularAlpha;

  /// 页面磨砂遮罩的不透明度：保证正文在极光壁纸上仍可读。
  ///
  /// 这层遮罩直接压在唯一的极光壁纸上，因此它同时也是玻璃能采样到的对比度上限：
  /// 调到接近不透明，底栏与浮层就退化成纯色板（真机验证过），通透感全靠这里。
  final double contentVeilAlpha;

  /// 壁纸极光色斑的不透明度倍率。
  final double auroraAlphaScale;

  /// 边缘折射（backdrop displacement）强度，归一化 0..1；0 表示关闭。
  ///
  /// 折射需要 Impeller 的 `ImageFilter.shader`，不可用时自动回落为纯模糊，
  /// 见 `LiquidGlassShaders`。
  final double refraction;
}
