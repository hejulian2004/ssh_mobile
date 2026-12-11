import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// iOS 的**连续曲率**（continuous corners，俗称 squircle）边框。
///
/// 为什么不是 `BorderRadius.circular`：普通圆角是「直线 + 恒定曲率圆弧」，
/// 在直边与圆弧相接处曲率突变，iOS 的容器则让曲率从 0 平滑长到最大，
/// 所以同样半径下 iOS 看着更「饱满」，两层嵌套时的间隔也更均匀。
/// 这里用超椭圆（n=5）按角采样近似，肉眼与系统控件一致，且零依赖。
///
/// 半径仍只允许取 `AppTheme` 刻度值：本类不发明新数字。
@immutable
class AppContinuousBorder extends ShapeBorder {
  const AppContinuousBorder({
    required this.radius,
    this.side = BorderSide.none,
  });

  /// 角部半径。
  final double radius;

  /// 描边：新体系默认不描边，只有选中态会给一条强调线。
  final BorderSide side;

  /// 超椭圆指数：5 ≈ iOS 容器曲率过渡；越大越接近直角矩形。
  static const double _exponent = 5.0;

  /// 每个角的采样段数：r=12 时折线误差 < 0.05 逻辑像素。
  static const int _segments = 8;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(side.width), textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final r = math.min(radius, math.min(rect.width, rect.height) / 2);
    final path = Path();
    if (r <= 0.01) {
      path.addRect(rect);
      return path;
    }

    final left = rect.left,
        top = rect.top,
        right = rect.right,
        bottom = rect.bottom;
    path.moveTo(left + r, top);
    path.lineTo(right - r, top);
    _corner(path, right - r, top + r, r, -math.pi / 2); // 右上
    path.lineTo(right, bottom - r);
    _corner(path, right - r, bottom - r, r, 0); // 右下
    path.lineTo(left + r, bottom);
    _corner(path, left + r, bottom - r, r, math.pi / 2); // 左下
    path.lineTo(left, top + r);
    _corner(path, left + r, top + r, r, math.pi); // 左上
    path.close();
    return path;
  }

  /// 以 (cx, cy) 为角圆心，从 [startAngle] 扫过 90° 的超椭圆弧线。
  void _corner(Path path, double cx, double cy, double r, double startAngle) {
    final power = 2.0 / _exponent;
    for (var i = 1; i <= _segments; i++) {
      final t = startAngle + (math.pi / 2) * (i / _segments);
      final cos = math.cos(t), sin = math.sin(t);
      path.lineTo(
        cx + r * _signedPow(cos, power),
        cy + r * _signedPow(sin, power),
      );
    }
  }

  static double _signedPow(double value, double power) =>
      value.sign * math.pow(value.abs(), power).toDouble();

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side == BorderSide.none) return;
    canvas.drawPath(
      getOuterPath(rect, textDirection: textDirection),
      side.toPaint(),
    );
  }

  @override
  AppContinuousBorder scale(double t) =>
      AppContinuousBorder(radius: radius * t, side: side.scale(t));

  /// 半径来自离散刻度，不参与过渡动画：过渡期间保持当前形状，避免中间态
  /// 出现「既不是旧半径也不是新半径」的糊形。
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      t >= 1.0 ? this : (a is AppContinuousBorder ? a : this);

  @override
  ShapeBorder lerpTo(ShapeBorder? b, double t) =>
      t <= 0.0 ? this : (b is AppContinuousBorder ? b : this);

  @override
  bool operator ==(Object other) =>
      other is AppContinuousBorder &&
      other.radius == radius &&
      other.side == side;

  @override
  int get hashCode => Object.hash(radius, side);

  /// 便于调试与断言：等效的普通圆角。
  BorderRadius get borderRadius => BorderRadius.circular(radius);
}
