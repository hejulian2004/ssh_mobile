// Computes exposed monitor edge segments matching native crossing rules.
import 'dart:math' as math;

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

/// Resolves [peer] physical dimensions in millimeters, falling back to [local]
/// before the peer has reported its display size.
({double w, double h}) peerPhysicalSizeMm(
  CollaborationDisplaySizeMm? peer,
  ({double w, double h}) local,
) {
  if (peer != null && peer.widthMm > 0 && peer.heightMm > 0) {
    return (
      w: peer.widthMm.clamp(50, 5000).toDouble(),
      h: peer.heightMm.clamp(50, 5000).toDouble(),
    );
  }
  return local;
}

/// Clamps [offsetMm] (peer center minus local center along [edge]) so at least
/// 15% of the shorter shared edge remains overlapping.
int clampCollaborationOffsetMm({
  required ({double w, double h}) local,
  required ({double w, double h}) peer,
  required CollaborationEdge edge,
  required double offsetMm,
}) {
  if (!offsetMm.isFinite) return 0;
  final vertical =
      edge == CollaborationEdge.left || edge == CollaborationEdge.right;
  final localLen = vertical ? local.h : local.w;
  final peerLen = vertical ? peer.h : peer.w;
  final minOverlap = math.min(localLen, peerLen) * 0.15;
  final maxOffset = math.max(0.0, (localLen + peerLen) / 2 - minOverlap);
  return offsetMm
      .clamp(-maxOffset, maxOffset)
      .round()
      .clamp(-maxCollaborationOffsetMm, maxCollaborationOffsetMm)
      .toInt();
}

/// Computes the normalized u16 crossing interval `[low, high]` on [local]'s
/// [edge] overlapping [peer] shifted by [offsetMm].
CollaborationEdgeSpan computeCollaborationEdgeSpan({
  required ({double w, double h}) local,
  required ({double w, double h}) peer,
  required CollaborationEdge edge,
  required int offsetMm,
}) {
  final clamped = clampCollaborationOffsetMm(
    local: local,
    peer: peer,
    edge: edge,
    offsetMm: offsetMm.toDouble(),
  );
  final vertical =
      edge == CollaborationEdge.left || edge == CollaborationEdge.right;
  final localLen = vertical ? local.h : local.w;
  final peerLen = vertical ? peer.h : peer.w;
  final startMm = math.max(0.0, localLen / 2 + clamped - peerLen / 2);
  final endMm = math.min(localLen, localLen / 2 + clamped + peerLen / 2);
  final low = (startMm / localLen * 65535).round().clamp(0, 65534).toInt();
  final high = (endMm / localLen * 65535).round().clamp(low + 1, 65535).toInt();
  return (low: low, high: high);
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

/// Computes the gap-aware physical distance between two OS-pixel rectangles.
double _pixelGapDistance(CollaborationDisplay a, CollaborationDisplay b) {
  final dx = math.max(
    0,
    math.max(a.x - (b.x + b.width), b.x - (a.x + a.width)),
  );
  final dy = math.max(
    0,
    math.max(a.y - (b.y + b.height), b.y - (a.y + a.height)),
  );
  return math.sqrt(dx * dx + dy * dy);
}

/// Positions [display] adjacent to [anchor]'s physical rectangle with [gapMm].
Rect _placeRelativePhysical(
  CollaborationDisplay display,
  CollaborationDisplay anchor,
  Rect anchorRect,
  double gapMm,
) {
  final size = displayPhysicalSizeMm(display);
  final mmPerPxX = anchorRect.width / anchor.width.clamp(1, 32768);
  final mmPerPxY = anchorRect.height / anchor.height.clamp(1, 32768);
  double left;
  double top;
  if (display.x >= anchor.x + anchor.width) {
    left = anchorRect.right + gapMm;
    top = anchorRect.top + (display.y - anchor.y) * mmPerPxY;
  } else if (display.x + display.width <= anchor.x) {
    left = anchorRect.left - size.w - gapMm;
    top = anchorRect.top + (display.y - anchor.y) * mmPerPxY;
  } else if (display.y >= anchor.y + anchor.height) {
    top = anchorRect.bottom + gapMm;
    left = anchorRect.left + (display.x - anchor.x) * mmPerPxX;
  } else if (display.y + display.height <= anchor.y) {
    top = anchorRect.top - size.h - gapMm;
    left = anchorRect.left + (display.x - anchor.x) * mmPerPxX;
  } else {
    left = anchorRect.left + (display.x - anchor.x) * mmPerPxX;
    top = anchorRect.top + (display.y - anchor.y) * mmPerPxY;
  }
  return Rect.fromLTWH(left, top, size.w, size.h);
}

/// Places every local display in millimeter space using nearest-neighbor BFS
/// so chained multi-monitor layouts never collapse onto the same edge.
Map<String, Rect> layoutLocalPhysicalRects(
  List<CollaborationDisplay> displays,
  CollaborationDisplay selected,
  double gapMm,
) {
  final selectedSize = displayPhysicalSizeMm(selected);
  final placed = <String, Rect>{
    selected.id: Rect.fromLTWH(0, 0, selectedSize.w, selectedSize.h),
  };
  final byId = {for (final entry in displays) entry.id: entry};
  final unplaced = [
    for (final entry in displays)
      if (entry.id != selected.id) entry,
  ];
  while (unplaced.isNotEmpty) {
    var bestIndex = 0;
    var bestAnchorId = selected.id;
    var bestDistance = double.infinity;
    for (var i = 0; i < unplaced.length; i++) {
      for (final anchorId in placed.keys) {
        final anchor = byId[anchorId] ?? selected;
        final distance = _pixelGapDistance(unplaced[i], anchor);
        if (distance < bestDistance) {
          bestDistance = distance;
          bestAnchorId = anchorId;
          bestIndex = i;
        }
      }
    }
    final next = unplaced.removeAt(bestIndex);
    final anchor = byId[bestAnchorId] ?? selected;
    placed[next.id] = _placeRelativePhysical(
      next,
      anchor,
      placed[bestAnchorId]!,
      gapMm,
    );
  }
  return placed;
}

/// Computes world bounds enclosing all local displays plus room for the peer.
Rect computeArrangementWorldBounds(
  Iterable<Rect> physRects,
  double peerW,
  double peerH,
  double gapMm,
) {
  var minX = double.infinity;
  var maxX = double.negativeInfinity;
  var minY = double.infinity;
  var maxY = double.negativeInfinity;
  for (final rect in physRects) {
    minX = math.min(minX, rect.left);
    maxX = math.max(maxX, rect.right);
    minY = math.min(minY, rect.top);
    maxY = math.max(maxY, rect.bottom);
  }
  return Rect.fromLTRB(
    minX - peerW - gapMm,
    minY - peerH - gapMm,
    maxX + peerW + gapMm,
    maxY + peerH + gapMm,
  );
}

/// Computes uniform scale mapping [world] into [canvas] with [paddingPx].
double computeArrangementWorldScale(
  Size canvas,
  Rect world,
  double paddingPx,
) {
  final availW = (canvas.width - paddingPx * 2).clamp(40.0, 4000.0);
  final availH = (canvas.height - paddingPx * 2).clamp(40.0, 4000.0);
  final scaleX = availW / world.width.clamp(1.0, 1e9);
  final scaleY = availH / world.height.clamp(1.0, 1e9);
  return scaleX < scaleY ? scaleX : scaleY;
}

/// Projects [rect] into logical canvas coordinates using [worldCenter] and [scale].
ScreenBox projectArrangementRect(
  Rect rect,
  Offset worldCenter,
  Offset canvasCenter,
  double scale,
) => ScreenBox(
  Offset(
    canvasCenter.dx + (rect.center.dx - worldCenter.dx) * scale,
    canvasCenter.dy + (rect.center.dy - worldCenter.dy) * scale,
  ),
  rect.width * scale,
  rect.height * scale,
);

/// Builds a [CollaborationLayout] for [target] with `offsetMm` clamped and
/// `span` computed against [peerDisplay] physical dimensions.
CollaborationLayout alignedCollaborationLayout({
  required List<CollaborationDisplay> displays,
  required ({String displayId, CollaborationEdge edge, int rawOffsetMm}) target,
  required CollaborationOptions options,
  CollaborationDisplaySizeMm? peerDisplay,
}) {
  final display = displays.where((d) => d.id == target.displayId).firstOrNull;
  if (display == null) {
    return CollaborationLayout(
      displayId: target.displayId,
      edge: target.edge,
      options: options,
    );
  }
  final localMm = displayPhysicalSizeMm(display);
  final peerMm = peerPhysicalSizeMm(peerDisplay, localMm);
  final offsetMm = clampCollaborationOffsetMm(
    local: localMm,
    peer: peerMm,
    edge: target.edge,
    offsetMm: target.rawOffsetMm.toDouble(),
  );
  return CollaborationLayout.aligned(
    displayId: target.displayId,
    edge: target.edge,
    alignment: (
      span: computeCollaborationEdgeSpan(
        local: localMm,
        peer: peerMm,
        edge: target.edge,
        offsetMm: offsetMm,
      ),
      offsetMm: offsetMm,
    ),
    options: options,
  );
}
