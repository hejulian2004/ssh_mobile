import 'package:material_ui/material_ui.dart';

import '../liquid_glass_scope.dart';
import '../liquid_glass_spec.dart';
import '../liquid_glass_theme.dart';

/// 全 App 共享的极光壁纸层 + 共享 backdrop 组。
///
/// 安装位置是 `MaterialApp.builder` 最内层（Navigator 之下），因此：
/// - 壁纸在所有路由背后连续存在，导航切换时极光不跳变；
/// - 一个 [BackdropGroup] 覆盖整棵内容树，同层且互不重叠的普通模糊共享
///   backdrop 采样（Flutter 3.35+ 的 `BackdropFilter.grouped`）。
///
/// 标准模式（[enabled] 为 false，或主题不含玻璃 Token）时**原样返回 child**，
/// 不插入任何层，保证既有 UI 的结构与渲染完全不变。
class LiquidGlassBackdrop extends StatelessWidget {
  const LiquidGlassBackdrop({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    if (MediaQuery.highContrastOf(context)) {
      return LiquidGlassScope(enabled: false, child: child);
    }
    // 只读 Theme，不读 MediaQuery：根 builder 在键盘 inset 动画期间不得重建。
    final spec = LiquidGlassTheme.rawOf(context);
    if (spec == null) return child;

    return LiquidGlassScope(
      enabled: true,
      child: BackdropGroup(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            RepaintBoundary(
              child: CustomPaint(
                painter: LiquidGlassAuroraPainter(spec: spec),
                size: Size.infinite,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// 极光壁纸：底色 + 按调色板染色的色斑。
class LiquidGlassAuroraPainter extends CustomPainter {
  const LiquidGlassAuroraPainter({required this.spec});

  final LiquidGlassSpec spec;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = spec.wallpaperBase);

    final anchor = size.shortestSide;
    if (anchor <= 0) return;

    for (final blob in spec.aurora) {
      if (blob.color.a == 0) continue;
      final center = Offset(
        (blob.center.x + 1) / 2 * size.width,
        (blob.center.y + 1) / 2 * size.height,
      );
      final radius = anchor * blob.radiusFactor;
      final shader = RadialGradient(
        center: Alignment.center,
        radius: 1,
        colors: <Color>[blob.color, blob.color.withValues(alpha: 0)],
        stops: const <double>[0, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(LiquidGlassAuroraPainter oldDelegate) =>
      oldDelegate.spec != spec;
}
