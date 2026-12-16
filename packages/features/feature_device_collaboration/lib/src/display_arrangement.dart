// Drag the peer display to choose which edge and span open the input route.
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';

/// Names drawn on the local screen, the peer screen, and the caption.
final class DisplayArrangementLabels {
  /// Creates the three visible strings for one arrangement diagram.
  const DisplayArrangementLabels({
    required this.localName,
    required this.peerName,
    required this.hint,
  });

  /// Name of this computer.
  final String localName;

  /// Name of the paired computer.
  final String peerName;

  /// Caption under the diagram.
  final String hint;
}

/// Layout and current local displays shown in one proportional diagram.
typedef DisplayArrangementData = ({
  CollaborationLayout layout,
  List<CollaborationDisplay> displays,
});

class DisplayArrangement extends StatelessWidget {
  const DisplayArrangement({
    super.key,
    required this.data,
    required this.labels,
    required this.onChanged,
  });

  final DisplayArrangementData data;
  final DisplayArrangementLabels labels;
  final ValueChanged<CollaborationLayout>? onChanged;

  /// Current edge and span layout from [data].
  CollaborationLayout get _layout => data.layout;

  /// Draws local displays and the peer in real proportions so users can align
  /// the shared edge accurately.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: SizedBox(
            height: 232,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final canvas = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                final metrics = _ArrangementMetrics.compute(
                  canvas: canvas,
                  displays: data.displays,
                  layout: _layout,
                );

                /// Converts a pointer position into an edge and a span.
                void move(Offset position) {
                  final delta = position - metrics.selected.center;
                  onChanged?.call(
                    _layout.place(
                      delta.dx / metrics.selected.width,
                      delta.dy / metrics.selected.height,
                    ),
                  );
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: onChanged == null
                      ? null
                      : (event) => move(event.localPosition),
                  onPanUpdate: onChanged == null
                      ? null
                      : (event) => move(event.localPosition),
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      for (final other in metrics.others)
                        _screen(
                          other.box,
                          _ScreenFace(
                            other.label,
                            colors.surfaceContainerHigh.withValues(alpha: 0.7),
                            colors.onSurfaceVariant,
                            Icons.monitor_outlined,
                          ),
                          border: colors.outlineVariant,
                        ),
                      _screen(
                        metrics.selected,
                        _ScreenFace(
                          labels.localName,
                          colors.surfaceContainerHighest,
                          colors.onSurface,
                          Icons.computer_outlined,
                        ),
                        border: colors.primary.withValues(alpha: 0.45),
                        key: const ValueKey('arrangement_local_selected'),
                      ),
                      _screen(
                        metrics.peer,
                        _ScreenFace(
                          labels.peerName,
                          colors.primaryContainer,
                          colors.onPrimaryContainer,
                          Icons.mouse_outlined,
                        ),
                        key: const ValueKey('arrangement_peer'),
                      ),
                      _edge(
                        metrics.selected.center,
                        metrics.selected.width,
                        metrics.selected.height,
                        colors.primary,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(labels.hint, style: theme.textTheme.bodySmall),
      ],
    );
  }

  /// Marks the portion of the local edge that opens the other computer.
  Widget _edge(Offset center, double width, double height, Color color) {
    final low = _layout.low / 65535;
    final span = (_layout.high - _layout.low) / 65535;
    final vertical =
        _layout.edge == CollaborationEdge.left ||
        _layout.edge == CollaborationEdge.right;
    final x = center.dx - width / 2;
    final y = center.dy - height / 2;
    return Positioned(
      left: vertical
          ? x + (_layout.edge == CollaborationEdge.right ? width - 3 : 0)
          : x + low * width,
      top: vertical
          ? y + low * height
          : y + (_layout.edge == CollaborationEdge.bottom ? height - 3 : 0),
      width: vertical ? 3 : width * span,
      height: vertical ? height * span : 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  /// Paints one labeled screen rectangle scaled to its display aspect ratio.
  Widget _screen(_ScreenBox box, _ScreenFace face, {Color? border, Key? key}) {
    final compact = box.height < 42 || box.width < 46;
    return Positioned(
      key: key,
      left: box.center.dx - box.width / 2,
      top: box.center.dy - box.height / 2,
      width: box.width,
      height: box.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: face.fill,
          borderRadius: BorderRadius.circular(6),
          border: border == null ? null : Border.all(color: border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!compact) Icon(face.icon, size: 17, color: face.foreground),
              Text(
                face.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: face.foreground,
                  fontSize: compact ? 10 : 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Proportional geometry for all local displays plus the draggable peer screen.
class _ArrangementMetrics {
  const _ArrangementMetrics({
    required this.selected,
    required this.peer,
    required this.others,
  });

  final _ScreenBox selected;
  final _ScreenBox peer;
  final List<({String label, _ScreenBox box})> others;

  /// Projects real desktop pixel coordinates into the canvas using a uniform
  /// scale so every screen preserves its true aspect ratio and relative size.
  static _ArrangementMetrics compute({
    required Size canvas,
    required List<CollaborationDisplay> displays,
    required CollaborationLayout layout,
  }) {
    const fallback = (id: '', label: '', x: 0, y: 0, width: 1920, height: 1080);
    final selected = displays.firstWhere(
      (entry) => entry.id == layout.displayId,
      orElse: () => displays.isNotEmpty ? displays.first : fallback,
    );
    final sw = selected.width.clamp(24, 32768).toDouble();
    final sh = selected.height.clamp(24, 32768).toDouble();
    final sx = selected.x.toDouble();
    final sy = selected.y.toDouble();

    // Reserve stable space around the selected screen in all 4 directions so
    // dragging the peer between edges never rescales the diagram mid-drag.
    var minX = sx - sw;
    var maxX = sx + sw * 2;
    var minY = sy - sh;
    var maxY = sy + sh * 2;
    for (final d in displays) {
      final left = d.x.toDouble();
      final top = d.y.toDouble();
      final right = left + d.width.clamp(24, 32768).toDouble();
      final bottom = top + d.height.clamp(24, 32768).toDouble();
      if (left < minX) minX = left;
      if (right > maxX) maxX = right;
      if (top < minY) minY = top;
      if (bottom > maxY) maxY = bottom;
    }

    const pad = 16.0;
    const gap = 8.0;
    final availW = (canvas.width - pad * 2 - gap * 2).clamp(40.0, 4000.0);
    final availH = (canvas.height - pad * 2 - gap * 2).clamp(40.0, 4000.0);
    final worldW = (maxX - minX).clamp(1.0, 1e9);
    final worldH = (maxY - minY).clamp(1.0, 1e9);
    final scale = (availW / worldW) < (availH / worldH)
        ? (availW / worldW)
        : (availH / worldH);

    final worldCenter = Offset((minX + maxX) / 2, (minY + maxY) / 2);
    final canvasCenter = canvas.center(Offset.zero);

    /// Projects one desktop rectangle into canvas coordinates at [scale].
    _ScreenBox project(double x, double y, double w, double h) {
      final center = Offset(
        canvasCenter.dx + (x + w / 2 - worldCenter.dx) * scale,
        canvasCenter.dy + (y + h / 2 - worldCenter.dy) * scale,
      );
      return _ScreenBox(center, w * scale, h * scale);
    }

    final selectedBox = project(sx, sy, sw, sh);
    final others = <({String label, _ScreenBox box})>[];
    for (final d in displays) {
      if (d.id == selected.id) continue;
      others.add((
        label: d.label,
        box: project(
          d.x.toDouble(),
          d.y.toDouble(),
          d.width.clamp(24, 32768).toDouble(),
          d.height.clamp(24, 32768).toDouble(),
        ),
      ));
    }

    final offset = (layout.low + layout.high - 65535) / 65535;
    final peerCenter =
        selectedBox.center +
        switch (layout.edge) {
          CollaborationEdge.left => Offset(
            -selectedBox.width - gap,
            offset * selectedBox.height,
          ),
          CollaborationEdge.right => Offset(
            selectedBox.width + gap,
            offset * selectedBox.height,
          ),
          CollaborationEdge.top => Offset(
            offset * selectedBox.width,
            -selectedBox.height - gap,
          ),
          CollaborationEdge.bottom => Offset(
            offset * selectedBox.width,
            selectedBox.height + gap,
          ),
        };
    final peerBox = _ScreenBox(
      peerCenter,
      selectedBox.width,
      selectedBox.height,
    );
    return _ArrangementMetrics(
      selected: selectedBox,
      peer: peerBox,
      others: others,
    );
  }
}

class _ScreenBox {
  const _ScreenBox(this.center, this.width, this.height);

  final Offset center;
  final double width;
  final double height;
}

class _ScreenFace {
  const _ScreenFace(this.label, this.fill, this.foreground, this.icon);

  final String label;
  final Color fill;
  final Color foreground;
  final IconData icon;
}
