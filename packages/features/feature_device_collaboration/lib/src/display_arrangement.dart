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

class DisplayArrangement extends StatelessWidget {
  const DisplayArrangement({
    super.key,
    required this.layout,
    required this.labels,
    required this.onChanged,
  });

  final CollaborationLayout layout;
  final DisplayArrangementLabels labels;
  final ValueChanged<CollaborationLayout>? onChanged;

  /// Draws the two screens and lets a drag move the peer along an edge.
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
            height: 208,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                final center = size.center(Offset.zero);
                final width = (size.width / 4).clamp(55.0, 126.0);
                const height = 62.0;
                final offset = (layout.low + layout.high - 65535) / 65535;
                final peerCenter =
                    center +
                    switch (layout.edge) {
                      CollaborationEdge.left => Offset(
                        -width - 8,
                        offset * height,
                      ),
                      CollaborationEdge.right => Offset(
                        width + 8,
                        offset * height,
                      ),
                      CollaborationEdge.top => Offset(
                        offset * width,
                        -height - 8,
                      ),
                      CollaborationEdge.bottom => Offset(
                        offset * width,
                        height + 8,
                      ),
                    };

                /// Converts a pointer position into an edge and a span.
                void move(Offset position) {
                  final delta = position - center;
                  onChanged?.call(
                    layout.place(delta.dx / width, delta.dy / height),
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
                      _screen(
                        _ScreenBox(center, width, height),
                        _ScreenFace(
                          labels.localName,
                          colors.surfaceContainerHighest,
                          colors.onSurface,
                          Icons.computer_outlined,
                        ),
                      ),
                      _screen(
                        _ScreenBox(peerCenter, width, height),
                        _ScreenFace(
                          labels.peerName,
                          colors.primaryContainer,
                          colors.onPrimaryContainer,
                          Icons.mouse_outlined,
                        ),
                      ),
                      _edge(center, width, height, colors.primary),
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
    final low = layout.low / 65535;
    final span = (layout.high - layout.low) / 65535;
    final vertical =
        layout.edge == CollaborationEdge.left ||
        layout.edge == CollaborationEdge.right;
    final x = center.dx - width / 2;
    final y = center.dy - height / 2;
    return Positioned(
      left: vertical
          ? x + (layout.edge == CollaborationEdge.right ? width - 3 : 0)
          : x + low * width,
      top: vertical
          ? y + low * height
          : y + (layout.edge == CollaborationEdge.bottom ? height - 3 : 0),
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

  /// Paints one labeled screen rectangle.
  Widget _screen(_ScreenBox box, _ScreenFace face) {
    return Positioned(
      left: box.center.dx - box.width / 2,
      top: box.center.dy - box.height / 2,
      width: box.width,
      height: box.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: face.fill,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(face.icon, size: 19, color: face.foreground),
              Text(
                face.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: face.foreground),
              ),
            ],
          ),
        ),
      ),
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
