// Computes proportional multi-display geometry, edge exposure, and peer docking.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'collaboration_edge_exposure.dart';
import 'collaboration_layout.dart';

export 'collaboration_edge_exposure.dart';

/// Target visual spacing in logical pixels between adjacent monitors.
const double _screenGapPx = 8.0;

/// Outer padding in logical pixels inside the arrangement canvas.
const double _canvasPaddingPx = 16.0;

/// Fallback display rectangle used when no connected display is reported.
const CollaborationDisplay _fallbackDisplay = (
  id: '',
  label: '',
  x: 0,
  y: 0,
  width: 1920,
  height: 1080,
  widthMm: 527,
  heightMm: 296,
  isPrimary: true,
);

/// Positioned local display entry projected into canvas coordinates.
typedef PositionedDisplay = ({String id, String label, ScreenBox box});

/// Candidate monitor edge evaluated during multi-display peer hit-testing.
typedef _EdgeCandidate = ({
  CollaborationLayout layout,
  double distance,
  bool overlapsLocal,
});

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
Rect _placeRelative(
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
Map<String, Rect> _layoutPhysicalRects(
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
    placed[next.id] = _placeRelative(
      next,
      anchor,
      placed[bestAnchorId]!,
      gapMm,
    );
  }
  return placed;
}

/// Computes world bounds enclosing all local displays plus room for the peer.
Rect _computeWorldBounds(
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

/// Computes uniform scale mapping [world] into [canvas] with outer padding.
double _worldScale(Size canvas, Rect world) {
  final availW = (canvas.width - _canvasPaddingPx * 2).clamp(40.0, 4000.0);
  final availH = (canvas.height - _canvasPaddingPx * 2).clamp(40.0, 4000.0);
  final scaleX = availW / world.width.clamp(1.0, 1e9);
  final scaleY = availH / world.height.clamp(1.0, 1e9);
  return scaleX < scaleY ? scaleX : scaleY;
}

/// Converts a normalized offset in `[-0.85, 0.85]` into a u16 edge span.
CollaborationEdgeSpan _spanFromOffset(double rawOffset) {
  final offset = rawOffset.clamp(-0.85, 0.85);
  return (
    low: (math.max(0.0, offset) * 65535).round(),
    high: ((1.0 + math.min(0.0, offset)) * 65535).round(),
  );
}

/// Computes the peer box anchored to [anchor] along [edge] using [span].
ScreenBox _peerBoxFor(
  ScreenBox anchor,
  CollaborationEdge edge,
  CollaborationEdgeSpan span,
  double gap,
) {
  final offset = (span.low + span.high - 65535) / 65535;
  final center =
      anchor.center +
      switch (edge) {
        CollaborationEdge.left => Offset(
          -anchor.width - gap,
          offset * anchor.height,
        ),
        CollaborationEdge.right => Offset(
          anchor.width + gap,
          offset * anchor.height,
        ),
        CollaborationEdge.top => Offset(
          offset * anchor.width,
          -anchor.height - gap,
        ),
        CollaborationEdge.bottom => Offset(
          offset * anchor.width,
          anchor.height + gap,
        ),
      };
  return ScreenBox(center, anchor.width, anchor.height);
}

/// Metadata describing the canvas coordinate space and active display.
typedef DisplayArrangementBounds = ({
  Size canvas,
  List<CollaborationDisplay> displays,
  String selectedDisplayId,
  double gap,
  double scale,
});

/// Projected canvas boxes and edge-blocking state for one layout frame.
typedef DisplayArrangementBoxes = ({
  ScreenBox selected,
  ScreenBox peer,
  List<PositionedDisplay> others,
  bool blockedEdge,
});

/// Projects [rect] into logical canvas coordinates using [worldCenter] and [scale].
ScreenBox _projectRect(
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

/// Proportional canvas projection and hit-testing for local and peer displays.
final class DisplayArrangementMetrics {
  /// Creates computed metrics for one arrangement frame from [bounds] and
  /// [boxes].
  const DisplayArrangementMetrics({required this.bounds, required this.boxes});

  /// Canvas dimensions, display list, selected display ID, and visual gap.
  final DisplayArrangementBounds bounds;

  /// Projected boxes and blocked-edge state for the current layout.
  final DisplayArrangementBoxes boxes;

  /// Logical canvas dimensions used to compute these boxes.
  Size get canvas => bounds.canvas;

  /// Local displays represented in this snapshot.
  List<CollaborationDisplay> get displays => bounds.displays;

  /// Identifier of the currently selected local display.
  String get selectedDisplayId => bounds.selectedDisplayId;

  /// Canvas box of the currently selected local display.
  ScreenBox get selected => boxes.selected;

  /// Canvas box of the draggable paired computer.
  ScreenBox get peer => boxes.peer;

  /// Canvas boxes of all non-selected local displays.
  List<PositionedDisplay> get others => boxes.others;

  /// Visual pixel spacing applied between adjacent screens in this snapshot.
  double get gap => bounds.gap;

  /// Uniform canvas-pixels-per-millimeter scale factor used by this snapshot.
  double get scale => bounds.scale;

  /// Whether the layout's active edge is fully covered by another local screen.
  bool get blockedEdge => boxes.blockedEdge;

  /// Projects physical monitor dimensions (in mm when EDID reports them) into
  /// [canvas] with uniform scaling and stable peer room around all displays.
  static DisplayArrangementMetrics compute({
    required Size canvas,
    required List<CollaborationDisplay> displays,
    required CollaborationLayout layout,
  }) {
    final selected = displays.firstWhere(
      (entry) => entry.id == layout.displayId,
      orElse: () => displays.isNotEmpty ? displays.first : _fallbackDisplay,
    );
    final selectedSize = displayPhysicalSizeMm(selected);
    final pass1Rects = _layoutPhysicalRects(displays, selected, 0);
    final pass1World = _computeWorldBounds(
      pass1Rects.values,
      selectedSize.w,
      selectedSize.h,
      0,
    );
    final pass1Scale = _worldScale(canvas, pass1World);
    final gapMm = displays.length > 1 ? _screenGapPx / pass1Scale : 0.0;
    final physRects = _layoutPhysicalRects(displays, selected, gapMm);
    final world = _computeWorldBounds(
      physRects.values,
      selectedSize.w,
      selectedSize.h,
      gapMm,
    );
    final scale = _worldScale(canvas, world);
    final worldCenter = world.center;
    final canvasCenter = canvas.center(Offset.zero);

    final selectedBox = _projectRect(
      physRects[selected.id]!,
      worldCenter,
      canvasCenter,
      scale,
    );
    final others = <PositionedDisplay>[
      for (final display in displays)
        if (display.id != selected.id)
          (
            id: display.id,
            label: display.label,
            box: _projectRect(
              physRects[display.id]!,
              worldCenter,
              canvasCenter,
              scale,
            ),
          ),
    ];
    final peerGap = displays.length > 1 ? gapMm * scale : _screenGapPx;
    final peerBox = _peerBoxFor(selectedBox, layout.edge, layout.span, peerGap);
    return DisplayArrangementMetrics(
      bounds: (
        canvas: canvas,
        displays: displays,
        selectedDisplayId: selected.id,
        gap: peerGap,
        scale: scale,
      ),
      boxes: (
        selected: selectedBox,
        peer: peerBox,
        others: others,
        blockedEdge: isCollaborationEdgeBlocked(
          displays,
          selected.id,
          layout.edge,
        ),
      ),
    );
  }

  /// Maps a drag [position] onto the closest exposed edge of any local display.
  ///
  /// Single-display setups retain direct angle-based placement around the only
  /// monitor. Multi-display setups skip fully covered edges and prefer targets
  /// whose resulting peer box does not overlap another local monitor.
  CollaborationLayout hitTestPeer(Offset position, CollaborationLayout layout) {
    if (displays.length <= 1) {
      final delta = position - selected.center;
      return layout.place(
        delta.dx / selected.width,
        delta.dy / selected.height,
      );
    }
    final boxes = _allBoxesById();
    _EdgeCandidate? bestFree;
    _EdgeCandidate? bestAny;
    for (var i = 0; i < displays.length; i++) {
      final display = displays[i];
      final box = boxes[display.id];
      if (box == null) continue;
      for (final edge in CollaborationEdge.values) {
        final candidate = _evaluateCandidate(
          (position: position, layout: layout),
          (index: i, box: box, edge: edge),
          boxes,
        );
        if (candidate == null) continue;
        if (bestAny == null || candidate.distance < bestAny.distance) {
          bestAny = candidate;
        }
        if (!candidate.overlapsLocal &&
            (bestFree == null || candidate.distance < bestFree.distance)) {
          bestFree = candidate;
        }
      }
    }
    return (bestFree ?? bestAny)?.layout ?? layout;
  }

  /// Returns the display ID under [position] if it hits a non-selected screen.
  String? hitTestOtherDisplay(Offset position) {
    for (final other in others) {
      if (other.box.rect.contains(position)) return other.id;
    }
    return null;
  }

  /// Returns the non-primary display ID under [position] for local arrangement.
  String? hitTestDraggableLocalDisplay(Offset position) {
    final boxes = _allBoxesById();
    for (final display in displays) {
      if (display.isPrimary) continue;
      final box = boxes[display.id];
      if (box != null && box.rect.contains(position)) return display.id;
    }
    return null;
  }

  /// Converts a canvas drag [delta] into a candidate OS-pixel origin for
  /// [displayId] using the inverse of `_placeRelative` against the primary
  /// display's canvas box, keeping mixed-DPI dragging 1:1 with the rendered UI.
  ({int x, int y}) canvasDeltaToPixelOrigin(String displayId, Offset delta) {
    final boxes = _allBoxesById();
    final display = displays.firstWhere((entry) => entry.id == displayId);
    final anchor = displays.firstWhere(
      (entry) => entry.isPrimary,
      orElse: () => display,
    );
    final draggedBox = boxes[displayId];
    final anchorBox = boxes[anchor.id];
    if (draggedBox == null ||
        anchorBox == null ||
        anchorBox.width <= 0 ||
        anchorBox.height <= 0) {
      return (x: display.x, y: display.y);
    }
    final newTopLeft = draggedBox.rect.topLeft + delta;
    final off = newTopLeft - anchorBox.rect.topLeft;
    final x = anchor.x + (off.dx / anchorBox.width * anchor.width).round();
    final y = anchor.y + (off.dy / anchorBox.height * anchor.height).round();
    return (x: x, y: y);
  }

  /// Indexes every local display's canvas box by display ID.
  Map<String, ScreenBox> _allBoxesById() => {
    selectedDisplayId: selected,
    for (final other in others) other.id: other.box,
  };

  /// Scores one exposed `(display, edge)` candidate for a drag [pointer].
  _EdgeCandidate? _evaluateCandidate(
    ({Offset position, CollaborationLayout layout}) pointer,
    ({int index, ScreenBox box, CollaborationEdge edge}) target,
    Map<String, ScreenBox> allBoxes,
  ) {
    final display = displays[target.index];
    final intervals = exposedEdgeIntervals(displays, target.index, target.edge);
    if (intervals.isEmpty) return null;
    final rect = target.box.rect;
    final vertical =
        target.edge == CollaborationEdge.left ||
        target.edge == CollaborationEdge.right;
    final fixed = switch (target.edge) {
      CollaborationEdge.left => rect.left,
      CollaborationEdge.right => rect.right,
      CollaborationEdge.top => rect.top,
      CollaborationEdge.bottom => rect.bottom,
    };
    final originPx = vertical ? display.y : display.x;
    final extentPx = (vertical ? display.height : display.width).clamp(
      1,
      32768,
    );
    final originCanvas = vertical ? rect.top : rect.left;
    final extentCanvas = vertical ? rect.height : rect.width;
    var bestDistance = double.infinity;
    for (final interval in intervals) {
      final segStart =
          originCanvas + (interval.start - originPx) / extentPx * extentCanvas;
      final segEnd =
          originCanvas +
          (interval.end + 1 - originPx) / extentPx * extentCanvas;
      final clampedAlong =
          (vertical ? pointer.position.dy : pointer.position.dx)
              .clamp(segStart, math.max(segStart, segEnd))
              .toDouble();
      final edgePoint = vertical
          ? Offset(fixed, clampedAlong)
          : Offset(clampedAlong, fixed);
      final distance = (pointer.position - edgePoint).distance;
      if (distance < bestDistance) bestDistance = distance;
    }
    final rawOffset = vertical
        ? (pointer.position.dy - target.box.center.dy) / target.box.height
        : (pointer.position.dx - target.box.center.dx) / target.box.width;
    final span = _spanFromOffset(rawOffset);
    final peerRect = _peerBoxFor(target.box, target.edge, span, gap).rect;
    final overlapsLocal = allBoxes.entries.any(
      // Check intersection against every local display other than the anchor.
      (entry) => entry.key != display.id && peerRect.overlaps(entry.value.rect),
    );
    return (
      layout: CollaborationLayout(
        displayId: display.id,
        edge: target.edge,
        span: span,
        options: pointer.layout.options,
      ),
      distance: bestDistance,
      overlapsLocal: overlapsLocal,
    );
  }
}
