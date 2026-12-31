// Computes proportional multi-display geometry, edge exposure, and peer docking.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'collaboration_edge_exposure.dart';
import 'collaboration_layout.dart';

export 'collaboration_edge_exposure.dart';

/// Target visual spacing in logical pixels between adjacent monitors.
const double _screenGapPx = 8.0;

/// Outer padding in logical pixels inside the arrangement canvas.
const double _canvasPaddingPx = 12.0;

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

/// Computes the peer box anchored to [anchor] along [edge] using [peerSize]
/// and signed tangential offset + gap in [placement].
ScreenBox _peerBoxFor(
  ScreenBox anchor,
  Size peerSize,
  CollaborationEdge edge,
  ({double offsetPx, double gap}) placement,
) {
  final center =
      anchor.center +
      switch (edge) {
        CollaborationEdge.left => Offset(
          -(anchor.width + peerSize.width) / 2 - placement.gap,
          placement.offsetPx,
        ),
        CollaborationEdge.right => Offset(
          (anchor.width + peerSize.width) / 2 + placement.gap,
          placement.offsetPx,
        ),
        CollaborationEdge.top => Offset(
          placement.offsetPx,
          -(anchor.height + peerSize.height) / 2 - placement.gap,
        ),
        CollaborationEdge.bottom => Offset(
          placement.offsetPx,
          (anchor.height + peerSize.height) / 2 + placement.gap,
        ),
      };
  return ScreenBox(center, peerSize.width, peerSize.height);
}

/// Resolves tangential canvas offset in pixels for `args.layout` relative to
/// `args.anchor`.
double _peerOffsetPx(
  ({
    CollaborationLayout layout,
    ScreenBox anchor,
    ({double w, double h}) localMm,
    ({double w, double h}) peerMm,
    CollaborationDisplaySizeMm? peerDisplay,
    double scale,
  })
  args,
) {
  if (args.peerDisplay != null || args.layout.offsetMm != 0) {
    final clamped = clampCollaborationOffsetMm(
      local: args.localMm,
      peer: args.peerMm,
      edge: args.layout.edge,
      offsetMm: args.layout.offsetMm.toDouble(),
    );
    return clamped * args.scale;
  }
  final vertical =
      args.layout.edge == CollaborationEdge.left ||
      args.layout.edge == CollaborationEdge.right;
  final normalized =
      (args.layout.span.low + args.layout.span.high - 65535) / 65535;
  return normalized * (vertical ? args.anchor.height : args.anchor.width);
}

/// Metadata describing the canvas coordinate space and active display.
typedef DisplayArrangementBounds = ({
  Size canvas,
  List<CollaborationDisplay> displays,
  String selectedDisplayId,
  CollaborationDisplaySizeMm? peerDisplay,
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
    CollaborationDisplaySizeMm? peerDisplay,
  }) {
    final selected = displays.firstWhere(
      (entry) => entry.id == layout.displayId,
      orElse: () => displays.isNotEmpty ? displays.first : _fallbackDisplay,
    );
    final selectedSize = displayPhysicalSizeMm(selected);
    final peerMm = peerPhysicalSizeMm(peerDisplay, selectedSize);
    final pass1Rects = layoutLocalPhysicalRects(displays, selected, 0);
    final pass1World = computeArrangementWorldBounds(
      pass1Rects.values,
      peerMm.w,
      peerMm.h,
      0,
    );
    final pass1Scale = computeArrangementWorldScale(
      canvas,
      pass1World,
      _canvasPaddingPx,
    );
    final gapMm = displays.length > 1 ? _screenGapPx / pass1Scale : 0.0;
    final physRects = layoutLocalPhysicalRects(displays, selected, gapMm);
    final world = computeArrangementWorldBounds(
      physRects.values,
      peerMm.w,
      peerMm.h,
      gapMm,
    );
    final scale = computeArrangementWorldScale(
      canvas,
      world,
      _canvasPaddingPx,
    );
    final worldCenter = world.center;
    final canvasCenter = canvas.center(Offset.zero);

    final selectedBox = projectArrangementRect(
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
            box: projectArrangementRect(
              physRects[display.id]!,
              worldCenter,
              canvasCenter,
              scale,
            ),
          ),
    ];
    final peerGap = displays.length > 1 ? gapMm * scale : _screenGapPx;
    final peerCanvasSize = Size(peerMm.w * scale, peerMm.h * scale);
    final offsetPx = _peerOffsetPx((
      layout: layout,
      anchor: selectedBox,
      localMm: selectedSize,
      peerMm: peerMm,
      peerDisplay: peerDisplay,
      scale: scale,
    ));
    final peerBox = _peerBoxFor(selectedBox, peerCanvasSize, layout.edge, (
      offsetPx: offsetPx,
      gap: peerGap,
    ));
    final centered = _centerUnionInCanvas(
      canvas: canvas,
      selected: selectedBox,
      peer: peerBox,
      others: others,
    );
    return DisplayArrangementMetrics(
      bounds: (
        canvas: canvas,
        displays: displays,
        selectedDisplayId: selected.id,
        peerDisplay: peerDisplay,
        gap: peerGap,
        scale: scale,
      ),
      boxes: (
        selected: centered.selected,
        peer: centered.peer,
        others: centered.others,
        blockedEdge: isCollaborationEdgeBlocked(
          displays,
          selected.id,
          layout.edge,
        ),
      ),
    );
  }

  /// Translates the combined `[selected, ...others, peer]` bounding box so the
  /// entire multi-screen group sits visually centered inside [canvas] without
  /// altering physical scale, aspect ratios, or inter-screen gaps.
  static ({
    ScreenBox selected,
    ScreenBox peer,
    List<PositionedDisplay> others,
  })
  _centerUnionInCanvas({
    required Size canvas,
    required ScreenBox selected,
    required ScreenBox peer,
    required List<PositionedDisplay> others,
  }) {
    var union = selected.rect.expandToInclude(peer.rect);
    for (final other in others) {
      union = union.expandToInclude(other.box.rect);
    }
    final targetCenter = canvas.center(Offset.zero);
    final rawDx = targetCenter.dx - union.center.dx;
    final rawDy = targetCenter.dy - union.center.dy;
    final minDx = _canvasPaddingPx - union.left;
    final maxDx = (canvas.width - _canvasPaddingPx) - union.right;
    final minDy = _canvasPaddingPx - union.top;
    final maxDy = (canvas.height - _canvasPaddingPx) - union.bottom;
    final dx = minDx <= maxDx ? rawDx.clamp(minDx, maxDx) : rawDx;
    final dy = minDy <= maxDy ? rawDy.clamp(minDy, maxDy) : rawDy;
    final shift = Offset(dx, dy);
    if (shift == Offset.zero) {
      return (selected: selected, peer: peer, others: others);
    }
    return (
      selected: ScreenBox(selected.center + shift, selected.width, selected.height),
      peer: ScreenBox(peer.center + shift, peer.width, peer.height),
      others: [
        for (final other in others)
          (
            id: other.id,
            label: other.label,
            box: ScreenBox(
              other.box.center + shift,
              other.box.width,
              other.box.height,
            ),
          ),
      ],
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
      final nx = delta.dx / selected.width;
      final ny = delta.dy / selected.height;
      final lateral = nx.abs() >= ny.abs();
      final edge = lateral
          ? (nx < 0 ? CollaborationEdge.left : CollaborationEdge.right)
          : (ny < 0 ? CollaborationEdge.top : CollaborationEdge.bottom);
      final localDisplay = displays.isNotEmpty
          ? displays.first
          : _fallbackDisplay;
      final localMm = displayPhysicalSizeMm(localDisplay);
      final peerMm = peerPhysicalSizeMm(bounds.peerDisplay, localMm);
      final rawOffsetMm = (lateral ? delta.dy : delta.dx) / scale;
      final offsetMm = clampCollaborationOffsetMm(
        local: localMm,
        peer: peerMm,
        edge: edge,
        offsetMm: rawOffsetMm,
      );
      final span = computeCollaborationEdgeSpan(
        local: localMm,
        peer: peerMm,
        edge: edge,
        offsetMm: offsetMm,
      );
      return CollaborationLayout.aligned(
        displayId: layout.displayId,
        edge: edge,
        alignment: (span: span, offsetMm: offsetMm),
        options: layout.options,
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
    final localMm = displayPhysicalSizeMm(display);
    final peerMm = peerPhysicalSizeMm(bounds.peerDisplay, localMm);
    final rawOffsetMm =
        (vertical
            ? pointer.position.dy - target.box.center.dy
            : pointer.position.dx - target.box.center.dx) /
        scale;
    final offsetMm = clampCollaborationOffsetMm(
      local: localMm,
      peer: peerMm,
      edge: target.edge,
      offsetMm: rawOffsetMm,
    );
    final span = computeCollaborationEdgeSpan(
      local: localMm,
      peer: peerMm,
      edge: target.edge,
      offsetMm: offsetMm,
    );
    final peerCanvasSize = Size(peerMm.w * scale, peerMm.h * scale);
    final peerRect = _peerBoxFor(target.box, peerCanvasSize, target.edge, (
      offsetPx: offsetMm * scale,
      gap: gap,
    )).rect;
    final overlapsLocal = allBoxes.entries.any(
      // Check intersection against every local display other than the anchor.
      (entry) => entry.key != display.id && peerRect.overlaps(entry.value.rect),
    );
    return (
      layout: CollaborationLayout.aligned(
        displayId: display.id,
        edge: target.edge,
        alignment: (span: span, offsetMm: offsetMm),
        options: pointer.layout.options,
      ),
      distance: bestDistance,
      overlapsLocal: overlapsLocal,
    );
  }
}
