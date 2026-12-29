// Computes exposed monitor edge segments matching native crossing rules.
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';

/// Canvas-space rectangle representing one rendered display.
final class ScreenBox {
  /// Creates a box centered at [center] with logical [width] and [height].
  const ScreenBox(this.center, this.width, this.height);

  /// Center point in canvas coordinates.
  final Offset center;

  /// Width in canvas logical pixels.
  final double width;

  /// Height in canvas logical pixels.
  final double height;

  /// Axis-aligned rectangle derived from [center], [width], and [height].
  Rect get rect =>
      Rect.fromCenter(center: center, width: width, height: height);
}

/// Minimum margin kept from each monitor corner when matching native crossing.
const int _edgeCornerMarginPx = 10;

/// Inclusive 1D interval `[start, end]` along a monitor edge in OS pixels.
typedef EdgeInterval = ({int start, int end});

/// Subtracts `[cutStart, cutEnd]` from every interval in [intervals].
List<EdgeInterval> _subtractInterval(
  List<EdgeInterval> intervals,
  int cutStart,
  int cutEnd,
) {
  final remaining = <EdgeInterval>[];
  for (final interval in intervals) {
    if (cutEnd < interval.start || cutStart > interval.end) {
      remaining.add(interval);
      continue;
    }
    if (cutStart > interval.start) {
      remaining.add((start: interval.start, end: cutStart - 1));
    }
    if (cutEnd < interval.end) {
      remaining.add((start: cutEnd + 1, end: interval.end));
    }
  }
  return remaining;
}

/// Returns exposed OS-pixel segments on [edge] for `displays[index]`.
///
/// Mirrors the native crossing rule: points 1 px outside [edge] covered by
/// another local display cannot cross to the paired computer.
List<EdgeInterval> exposedEdgeIntervals(
  List<CollaborationDisplay> displays,
  int index,
  CollaborationEdge edge,
) {
  final target = displays[index];
  final right = target.x + target.width - 1;
  final bottom = target.y + target.height - 1;
  final vertical =
      edge == CollaborationEdge.left || edge == CollaborationEdge.right;
  final start = (vertical ? target.y : target.x) + _edgeCornerMarginPx;
  final end = (vertical ? bottom : right) - _edgeCornerMarginPx;
  if (start > end) return const [];

  final outside = switch (edge) {
    CollaborationEdge.left => target.x - 1,
    CollaborationEdge.right => right + 1,
    CollaborationEdge.top => target.y - 1,
    CollaborationEdge.bottom => bottom + 1,
  };

  var intervals = <EdgeInterval>[(start: start, end: end)];
  for (var i = 0; i < displays.length; i++) {
    if (i == index || intervals.isEmpty) continue;
    final other = displays[i];
    final otherRight = other.x + other.width - 1;
    final otherBottom = other.y + other.height - 1;
    final hitsOutside = vertical
        ? outside >= other.x && outside <= otherRight
        : outside >= other.y && outside <= otherBottom;
    if (!hitsOutside) continue;
    intervals = _subtractInterval(
      intervals,
      vertical ? other.y : other.x,
      vertical ? otherBottom : otherRight,
    );
  }
  return intervals;
}

/// Returns `true` when [edge] of [displayId] is fully covered by other local
/// displays and therefore unusable for crossing to the paired computer.
bool isCollaborationEdgeBlocked(
  List<CollaborationDisplay> displays,
  String displayId,
  CollaborationEdge edge,
) {
  final index = displays.indexWhere((entry) => entry.id == displayId);
  if (index < 0) return false;
  return exposedEdgeIntervals(displays, index, edge).isEmpty;
}

/// Returns the physical size of [display] in millimeters, falling back to 96 DPI.
({double w, double h}) displayPhysicalSizeMm(CollaborationDisplay display) {
  if (display.widthMm > 0 && display.heightMm > 0) {
    return (
      w: display.widthMm.clamp(50, 5000).toDouble(),
      h: display.heightMm.clamp(50, 5000).toDouble(),
    );
  }
  return (
    w: display.width.clamp(24, 32768) / 3.78,
    h: display.height.clamp(24, 32768) / 3.78,
  );
}

/// Picks the first exposed edge for [displayId], preferring [preferred].
CollaborationEdge firstUsableCollaborationEdge(
  List<CollaborationDisplay> displays,
  String displayId, {
  CollaborationEdge? preferred,
}) {
  final order = [
    ?preferred,
    CollaborationEdge.right,
    CollaborationEdge.left,
    CollaborationEdge.top,
    CollaborationEdge.bottom,
  ];
  for (final edge in order) {
    if (!isCollaborationEdgeBlocked(displays, displayId, edge)) return edge;
  }
  return preferred ?? CollaborationEdge.right;
}
