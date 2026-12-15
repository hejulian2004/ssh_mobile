import 'dart:math' as math;

enum CollaborationEdge { left, right, top, bottom }

/// `semantic` rewrites copy, paste, and app-switching chords for the other
/// desktop. `physical` sends the HID usage unchanged.
enum CollaborationShortcuts { physical, semantic }

/// Describes one physical monitor and the portion of its edge that opens a
/// route to another device. Coordinates on that edge use normalized u16.
final class CollaborationLayout {
  const CollaborationLayout({
    required this.displayId,
    required this.edge,
    this.low = 0,
    this.high = 65535,
    this.shortcuts = CollaborationShortcuts.semantic,
  });

  final String displayId;
  final CollaborationEdge edge;
  final int low;
  final int high;
  final CollaborationShortcuts shortcuts;

  CollaborationLayout place(double x, double y) {
    if (!x.isFinite || !y.isFinite) return this;
    final lateral = x.abs() >= y.abs();
    final offset = (lateral ? y : x).clamp(-.85, .85);
    final start = (math.max(0, offset) * 65535).round();
    final end = ((1 + math.min(0, offset)) * 65535).round();
    return CollaborationLayout(
      displayId: displayId,
      edge: lateral
          ? (x < 0 ? CollaborationEdge.left : CollaborationEdge.right)
          : (y < 0 ? CollaborationEdge.top : CollaborationEdge.bottom),
      low: start,
      high: end,
      shortcuts: shortcuts,
    );
  }

  Map<String, Object> toJson() => {
    'display': displayId,
    'edge': edge.index,
    'low': low,
    'high': high,
    'shortcuts': shortcuts.index,
  };

  static CollaborationLayout? fromJson(Object? value) {
    if (value is! Map) return null;
    final display = value['display'];
    final edge = value['edge'];
    final low = value['low'];
    final high = value['high'];
    final shortcutValue = value['shortcuts'];
    final shortcuts = shortcutValue == null
        ? CollaborationShortcuts.semantic
        : shortcutValue is int &&
              shortcutValue >= 0 &&
              shortcutValue < CollaborationShortcuts.values.length
        ? CollaborationShortcuts.values[shortcutValue]
        : null;
    if (display is! String ||
        display.isEmpty ||
        display.length > 512 ||
        edge is! int ||
        edge < 0 ||
        edge >= CollaborationEdge.values.length ||
        low is! int ||
        high is! int ||
        low < 0 ||
        high > 65535 ||
        low >= high ||
        shortcuts == null) {
      return null;
    }
    return CollaborationLayout(
      displayId: display,
      edge: CollaborationEdge.values[edge],
      low: low,
      high: high,
      shortcuts: shortcuts,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CollaborationLayout &&
      displayId == other.displayId &&
      edge == other.edge &&
      low == other.low &&
      high == other.high &&
      shortcuts == other.shortcuts;

  @override
  int get hashCode => Object.hash(displayId, edge, low, high, shortcuts);
}

typedef CollaborationDisplay = ({
  String id,
  String label,
  int x,
  int y,
  int width,
  int height,
});
