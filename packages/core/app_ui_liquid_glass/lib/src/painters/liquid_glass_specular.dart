import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid_glass_spec.dart';

/// Flat cards use a stroke while floating panels catch light.
enum GlassHighlight { outline, balanced, directional }

/// 玻璃板的镜面层：上缘高光、内侧底部投影与发丝描边。
///
/// 绘制顺序由外到内：先裁剪绘制内部光泽与内投影，再描边，避免高光被内投影吃掉。
class LiquidGlassSpecularPainter extends CustomPainter {
  const LiquidGlassSpecularPainter({
    required this.spec,
    required this.borderRadius,
    this.topAnchored = false,
    this.highlight = GlassHighlight.directional,
  });

  final LiquidGlassSpec spec;
  final BorderRadius borderRadius;

  /// BottomSheet 等贴底浮层只绘制顶部圆角与顶部高光。
  final bool topAnchored;

  /// 上下 + 左右对称受光：弱化顶部光泽、补一份更弱的底部光泽、内投影减半，描边
  /// 也从斜向改成纯纵向。
  ///
  /// 承载文字的胶囊（底栏选中胶囊）用它：上亮下暗会把视觉重心压到下沿，斜向描边
  /// 会把重心拉到左上，几何居中的胶囊照样看着偏位。
  final GlassHighlight highlight;

  /// Center the lighting on selection pills.
  bool get symmetric => highlight == GlassHighlight.balanced;

  /// Match the panel clip, including the square lower corners of a sheet.
  Path _outline(Rect rect) {
    if (topAnchored) return Path()..addRRect(borderRadius.toRRect(rect));
    return AppContinuousBorder(
      radius: borderRadius.topLeft.x,
    ).getOuterPath(rect);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outline = _outline(rect);

    if (highlight == GlassHighlight.outline) {
      canvas.drawPath(
        _outline(rect.deflate(0.5)),
        Paint()
          ..color = spec.hairline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      return;
    }
    canvas.save();
    canvas.clipPath(outline);

    // 顶部光泽：自上而下衰减，营造受光面。
    final gloss = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.center,
        colors: <Color>[
          Color(0x22FFFFFF).withValues(alpha: symmetric ? 0.045 : 0.075),
          const Color(0x00FFFFFF),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, gloss);

    if (symmetric) {
      // 对称的受光面：底部补一份更弱的光泽，避免整块往下坠。
      final bottomGloss = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.center,
          colors: <Color>[Color(0x10FFFFFF), Color(0x00FFFFFF)],
        ).createShader(rect);
      canvas.drawRect(rect, bottomGloss);
    }

    // 内侧底部投影：给出玻璃厚度。
    final innerColor = symmetric
        ? spec.innerShadow.withValues(alpha: spec.innerShadow.a * 0.5)
        : spec.innerShadow;
    final inner = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.center,
        colors: <Color>[innerColor, innerColor.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawRect(rect, inner);

    canvas.restore();

    // 发丝描边 + 镜面高光。默认是斜向（左上亮、右下弱）的大玻璃观感；对称模式
    // 改成纯纵向，左右两边的描边权重相等 —— 小胶囊用斜向描边会让左右边缘一亮一暗，
    // 视觉重心横着倒向一边。
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: symmetric ? Alignment.topCenter : Alignment.topLeft,
        end: symmetric ? Alignment.bottomCenter : Alignment.bottomRight,
        colors: <Color>[
          spec.rimHighlight,
          spec.hairline,
          spec.rimHighlight.withValues(alpha: spec.rimHighlight.a * 0.45),
        ],
        stops: const <double>[0, 0.55, 1],
      ).createShader(rect);
    canvas.drawPath(_outline(rect.deflate(0.5)), rim);
  }

  @override
  bool shouldRepaint(LiquidGlassSpecularPainter oldDelegate) =>
      oldDelegate.highlight != highlight ||
      oldDelegate.spec != spec ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.topAnchored != topAnchored;
}
