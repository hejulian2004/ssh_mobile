// Pure solver for snapping, normalizing, and validating local OS monitor
// coordinates relative to the anchored primary display.
import 'dart:math' as math;

import 'collaboration_layout.dart';

/// Minimum coordinate bound accepted by native OS display writers.
const int _minOriginPx = -100000;

/// Maximum coordinate bound accepted by native OS display writers.
const int _maxOriginPx = 100000;

/// Inclusive candidate position for placing a dragged monitor against an anchor.
typedef _SnapCandidate = ({int x, int y, double distance});

/// Mutable integer rectangle used while normalizing local monitor positions.
final class _IntRect {
  /// Creates an integer display rectangle for [display].
  _IntRect(this.display, this.x, this.y);

  final CollaborationDisplay display;
  int x;
  int y;

  /// Right exclusive edge coordinate.
  int get right => x + display.width;

  /// Bottom exclusive edge coordinate.
  int get bottom => y + display.height;

  /// Produces an immutable [CollaborationDisplay] with the normalized origin.
  CollaborationDisplay toDisplay() => (
    id: display.id,
    label: display.label,
    x: x.clamp(_minOriginPx, _maxOriginPx),
    y: y.clamp(_minOriginPx, _maxOriginPx),
    width: display.width,
    height: display.height,
    widthMm: display.widthMm,
    heightMm: display.heightMm,
    isPrimary: display.isPrimary,
  );
}

/// Returns `true` when [a] and [b] overlap strictly inside their interiors.
bool _rectsOverlap(_IntRect a, _IntRect b) =>
    a.x < b.right && b.x < a.right && a.y < b.bottom && b.y < a.bottom;

/// Returns `true` when [a] and [b] share a positive-length boundary segment.
bool _rectsShareEdge(_IntRect a, _IntRect b) {
  final touchX =
      (a.right == b.x || b.right == a.x) && a.y < b.bottom && b.y < a.bottom;
  final touchY =
      (a.bottom == b.y || b.bottom == a.y) && a.x < b.right && b.x < a.right;
  return touchX || touchY;
}

/// Finds the primary monitor index, falling back to `(0, 0)` or index `0`.
int _primaryIndex(List<_IntRect> rects) {
  final marked = rects.indexWhere((entry) => entry.display.isPrimary);
  if (marked >= 0) return marked;
  final origin = rects.indexWhere((entry) => entry.x == 0 && entry.y == 0);
  return origin >= 0 ? origin : 0;
}

/// Evaluates the four snapped edge positions of [moving] around [anchor] while
/// keeping [desiredX]/[desiredY] clamped to positive edge overlap.
List<_SnapCandidate> _edgeCandidates(
  _IntRect moving,
  _IntRect anchor,
  ({int x, int y}) desired,
) {
  final minAlignX = anchor.x - moving.display.width + 1;
  final maxAlignX = anchor.right - 1;
  final minAlignY = anchor.y - moving.display.height + 1;
  final maxAlignY = anchor.bottom - 1;
  final clampedX = desired.x
      .clamp(minAlignX, math.max(minAlignX, maxAlignX))
      .toInt();
  final clampedY = desired.y
      .clamp(minAlignY, math.max(minAlignY, maxAlignY))
      .toInt();
  final raw = [
    (x: anchor.right, y: clampedY),
    (x: anchor.x - moving.display.width, y: clampedY),
    (x: clampedX, y: anchor.bottom),
    (x: clampedX, y: anchor.y - moving.display.height),
  ];
  return [
    for (final pt in raw)
      (
        x: pt.x,
        y: pt.y,
        distance: math.sqrt(
          (pt.x - desired.x) * (pt.x - desired.x) +
              (pt.y - desired.y) * (pt.y - desired.y),
        ),
      ),
  ];
}

/// Scores one snapped `(x, y)` origin by Euclidean distance from [desired].
_SnapCandidate _scoredCandidate(int x, int y, ({int x, int y}) desired) => (
  x: x,
  y: y,
  distance: math.sqrt(
    (x - desired.x) * (x - desired.x) + (y - desired.y) * (y - desired.y),
  ),
);

/// Generates slide-past candidates along [anchor]'s edge when a primary snap
/// collides with [blocker], keeping positive edge overlap with [anchor].
List<({int x, int y})> _slidePastCandidates(
  _IntRect moving,
  _IntRect anchor,
  _IntRect blocker,
  ({int x, int y}) candidate,
) {
  final minAlignX = anchor.x - moving.display.width + 1;
  final maxAlignX = anchor.right - 1;
  final minAlignY = anchor.y - moving.display.height + 1;
  final maxAlignY = anchor.bottom - 1;
  final onVerticalEdge =
      candidate.x == anchor.right ||
      candidate.x == anchor.x - moving.display.width;
  if (onVerticalEdge) {
    return [
      for (final y in [blocker.bottom, blocker.y - moving.display.height])
        if (y >= minAlignY && y <= maxAlignY) (x: candidate.x, y: y),
    ];
  }
  return [
    for (final x in [blocker.right, blocker.x - moving.display.width])
      if (x >= minAlignX && x <= maxAlignX) (x: x, y: candidate.y),
  ];
}

/// Places [moving] flush against the rightmost rectangle in [connected] so
/// normalization always guarantees a valid non-overlapping attachment.
({int x, int y}) _outerRightFallback(List<_IntRect> connected) {
  var rightmost = connected.first;
  for (final rect in connected.skip(1)) {
    if (rect.right > rightmost.right) rightmost = rect;
  }
  return (x: rightmost.right, y: rightmost.y);
}

/// Picks the closest non-overlapping edge position attaching [moving] to one of
/// the already-placed [connected] rectangles.
({int x, int y}) _nearestFreeEdge(
  _IntRect moving,
  List<_IntRect> connected,
  ({int x, int y}) desired,
) {
  _SnapCandidate? best;

  /// Accepts [x]/[y] if non-overlapping and closer to [desired] than [best].
  void consider(int x, int y) {
    final probe = _IntRect(moving.display, x, y);
    if (connected.any((other) => _rectsOverlap(probe, other))) return;
    final scored = _scoredCandidate(x, y, desired);
    if (best == null || scored.distance < best!.distance) best = scored;
  }

  for (final anchor in connected) {
    for (final candidate in _edgeCandidates(moving, anchor, desired)) {
      final probe = _IntRect(moving.display, candidate.x, candidate.y);
      final blockers = [
        for (final other in connected)
          if (_rectsOverlap(probe, other)) other,
      ];
      if (blockers.isEmpty) {
        if (best == null || candidate.distance < best!.distance) {
          best = candidate;
        }
        continue;
      }
      for (final blocker in blockers) {
        for (final slid in _slidePastCandidates(moving, anchor, blocker, (
          x: candidate.x,
          y: candidate.y,
        ))) {
          consider(slid.x, slid.y);
        }
      }
    }
  }
  if (best != null) return (x: best!.x, y: best!.y);
  return connected.isEmpty ? desired : _outerRightFallback(connected);
}

/// Normalizes [displays] so the primary display sits at `(0, 0)`, no pair
/// overlaps, and every monitor forms a single edge-connected component.
List<CollaborationDisplay> normalizeLocalDisplayOrigins(
  List<CollaborationDisplay> displays,
) {
  if (displays.isEmpty) return const [];
  final rects = [for (final d in displays) _IntRect(d, d.x, d.y)];
  final rootIndex = _primaryIndex(rects);
  final shiftX = rects[rootIndex].x;
  final shiftY = rects[rootIndex].y;
  for (final rect in rects) {
    rect.x -= shiftX;
    rect.y -= shiftY;
  }

  final connected = <_IntRect>[rects[rootIndex]];
  final remaining = <_IntRect>[
    for (var i = 0; i < rects.length; i++)
      if (i != rootIndex) rects[i],
  ];

  // Attach already-valid neighbors first so untouched chains stay put.
  var progress = true;
  while (progress && remaining.isNotEmpty) {
    progress = false;
    for (var i = remaining.length - 1; i >= 0; i--) {
      final candidate = remaining[i];
      final overlapsAny = connected.any(
        (placed) => _rectsOverlap(candidate, placed),
      );
      final touchesAny = connected.any(
        (placed) => _rectsShareEdge(candidate, placed),
      );
      if (!overlapsAny && touchesAny) {
        connected.add(remaining.removeAt(i));
        progress = true;
      }
    }
  }

  // Snap any overlapping or detached monitor onto the closest free edge.
  while (remaining.isNotEmpty) {
    final next = remaining.removeAt(0);
    final snapped = _nearestFreeEdge(next, connected, (x: next.x, y: next.y));
    next.x = snapped.x;
    next.y = snapped.y;
    connected.add(next);
  }

  final byId = {
    for (final rect in connected) rect.display.id: rect.toDisplay(),
  };
  return [for (final d in displays) byId[d.id] ?? d];
}

/// Moves the non-primary monitor [draggedId] toward [targetOrigin] in OS
/// pixels, snapping cleanly onto the closest free edge of another monitor.
List<CollaborationDisplay> snapLocalDisplay(
  List<CollaborationDisplay> displays,
  String draggedId,
  ({int x, int y}) targetOrigin,
) {
  final index = displays.indexWhere((entry) => entry.id == draggedId);
  if (index < 0 || displays[index].isPrimary || displays.length <= 1) {
    return displays;
  }
  final others = [
    for (var i = 0; i < displays.length; i++)
      if (i != index) _IntRect(displays[i], displays[i].x, displays[i].y),
  ];
  final moving = _IntRect(displays[index], targetOrigin.x, targetOrigin.y);
  final snapped = _nearestFreeEdge(moving, others, targetOrigin);
  final updated = [
    for (var i = 0; i < displays.length; i++)
      if (i == index)
        _IntRect(displays[i], snapped.x, snapped.y).toDisplay()
      else
        displays[i],
  ];
  return normalizeLocalDisplayOrigins(updated);
}

/// Returns `true` when any display's `(x, y)` origin differs between lists.
bool localOriginsChanged(
  List<CollaborationDisplay> original,
  List<CollaborationDisplay> draft,
) {
  if (original.length != draft.length) return true;
  final byId = {for (final d in original) d.id: d};
  for (final next in draft) {
    final prev = byId[next.id];
    if (prev == null || prev.x != next.x || prev.y != next.y) return true;
  }
  return false;
}
