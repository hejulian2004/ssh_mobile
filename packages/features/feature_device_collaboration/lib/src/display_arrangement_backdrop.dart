// Drafting-mat dot grid, monitor tiles, and luminous crossing seam widgets.
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'display_arrangement_metrics.dart';

/// Paints a subtle architectural micro-dot coordinate grid across the stage mat.
class StageDotGridPainter extends CustomPainter {
  /// Creates a dot grid painter with [dotColor] and [spacing] in logical pixels.
  const StageDotGridPainter({required this.dotColor, this.spacing = 18});

  /// Color of each grid dot.
  final Color dotColor;

  /// Distance between adjacent dots on both axes.
  final double spacing;

  /// Draws evenly spaced 1px dots inset from the canvas edges.
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;
    for (var y = spacing * 0.75; y < size.height; y += spacing) {
      for (var x = spacing * 0.75; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
  }

  /// Repaints only when the theme dot color or spacing changes.
  @override
  bool shouldRepaint(covariant StageDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor || oldDelegate.spacing != spacing;
}

/// Visual styling bundle for one rendered physical-scale display tile.
final class ArrangementScreenFace {
  /// Creates a face description with label, colors, icon, and wallpaper data.
  const ArrangementScreenFace(
    this.label,
    this.colors,
    this.icon, {
    this.backdrop = (wallpaper: null, opacity: 1.0),
  });

  /// Visible monitor or peer computer name.
  final String label;

  /// Fallback fill and foreground colors when no wallpaper thumbnail is shown.
  final ({Color fill, Color foreground}) colors;

  /// Small icon indicating local, locked primary, or paired peer screen.
  final IconData icon;

  /// Optional wallpaper JPEG thumbnail bytes and overall opacity.
  final ({Uint8List? wallpaper, double opacity}) backdrop;

  /// Base fill color used when no wallpaper is present or decoding fails.
  Color get fill => colors.fill;

  /// Foreground color used when no wallpaper is present.
  Color get foreground => colors.foreground;

  /// Optional wallpaper JPEG thumbnail bytes.
  Uint8List? get wallpaper => backdrop.wallpaper;

  /// Opacity applied to wallpaper and foreground when dimmed in local mode.
  double get opacity => backdrop.opacity;
}

/// Border and elevation configuration for [DisplayArrangementScreenTile].
typedef ArrangementTileStyle = ({Color? border, bool elevated});

/// Renders one proportionally scaled monitor tile with realistic bezel framing,
/// soft shadow, optional desktop wallpaper, and a legible frosted caption pill.
class DisplayArrangementScreenTile extends StatelessWidget {
  /// Creates a monitor tile matching [box], [face], and optional [style].
  const DisplayArrangementScreenTile({
    super.key,
    required this.box,
    required this.face,
    this.style = (border: null, elevated: false),
  });

  /// Measured canvas rectangle for this monitor.
  final ScreenBox box;

  /// Label, icon, colors, and optional wallpaper thumbnail.
  final ArrangementScreenFace face;

  /// Bezel border color and elevation emphasis.
  final ArrangementTileStyle style;

  /// Paints the framed monitor rectangle sized to [box].
  @override
  Widget build(BuildContext context) {
    final compact = box.height < 52 || box.width < 68;
    final wallpaper = face.wallpaper;
    final hasWallpaper = wallpaper != null && wallpaper.isNotEmpty;
    final border = style.border;
    final elevated = style.elevated;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: elevated ? 0.16 : 0.08),
            blurRadius: elevated ? 12 : 6,
            offset: Offset(0, elevated ? 4 : 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            color: face.fill,
            borderRadius: BorderRadius.circular(8),
          ),
          foregroundDecoration: border == null
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: border,
                    width: elevated ? 1.5 : 1.0,
                  ),
                ),
          child: hasWallpaper
              ? _wallpaperBody(wallpaper, compact)
              : _solidBody(compact),
        ),
      ),
    );
  }

  /// Renders the edge-to-edge wallpaper with a bottom gradient and frosted pill.
  Widget _wallpaperBody(Uint8List wallpaper, bool compact) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: face.opacity,
          child: Image.memory(
            wallpaper,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            // Fall back cleanly if a thumbnail fails to decode.
            errorBuilder: (_, _, _) => ColoredBox(color: face.fill),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.45, 1.0],
              colors: [
                Colors.black.withValues(alpha: 0.08 * face.opacity),
                Colors.black.withValues(alpha: 0.14 * face.opacity),
                Colors.black.withValues(alpha: 0.62 * face.opacity),
              ],
            ),
          ),
        ),
        Align(
          alignment: compact ? Alignment.center : Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.all(compact ? 3 : 6),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 8,
                vertical: compact ? 2 : 3,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.46 * face.opacity),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18 * face.opacity),
                  width: 0.75,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact) ...[
                    Icon(
                      face.icon,
                      size: 12,
                      color: Colors.white.withValues(alpha: face.opacity),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      face.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: face.opacity),
                        fontSize: compact ? 9.5 : 11,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Renders the clean solid-fill monitor face when no wallpaper is available.
  Widget _solidBody(bool compact) {
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 3 : 6,
        vertical: compact ? 1 : 4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!compact) ...[
            Icon(face.icon, size: 17, color: face.foreground),
            const SizedBox(height: 3),
          ],
          Text(
            face.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: face.foreground,
              fontSize: compact ? 10 : 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return Center(
      child: compact
          ? FittedBox(fit: BoxFit.scaleDown, child: content)
          : content,
    );
  }
}

/// Renders the luminous active crossing portal along the selected local edge.
class DisplayArrangementCrossingSeam extends StatelessWidget {
  /// Creates a glowing seam spanning `[layout.low, layout.high]` on [selected].
  const DisplayArrangementCrossingSeam({
    super.key,
    required this.selected,
    required this.layout,
    required this.color,
  });

  /// Measured rectangle of the selected local monitor.
  final ScreenBox selected;

  /// Active edge and `[low, high]` normalized crossing interval.
  final CollaborationLayout layout;

  /// Seam accent color (luminous studio accent or error crimson when blocked).
  final Color color;

  /// Computes the canvas rectangle for the active crossing seam on [selected].
  static Rect computeSeamRect(ScreenBox selected, CollaborationLayout layout) {
    final low = layout.low / 65535;
    final span = (layout.high - layout.low) / 65535;
    final vertical =
        layout.edge == CollaborationEdge.left ||
        layout.edge == CollaborationEdge.right;
    final rect = selected.rect;
    const thickness = 4.0;
    final left = vertical
        ? rect.left +
              (layout.edge == CollaborationEdge.right
                  ? rect.width - thickness / 2
                  : -thickness / 2)
        : rect.left + low * rect.width;
    final top = vertical
        ? rect.top + low * rect.height
        : rect.top +
              (layout.edge == CollaborationEdge.bottom
                  ? rect.height - thickness / 2
                  : -thickness / 2);
    return Rect.fromLTWH(
      left,
      top,
      vertical ? thickness : rect.width * span,
      vertical ? rect.height * span : thickness,
    );
  }

  /// Paints the glowing edge portal bar inside its parent [Positioned] bounds.
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.55),
            blurRadius: 8,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}
