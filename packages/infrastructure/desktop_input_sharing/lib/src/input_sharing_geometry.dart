// Pure physical millimeter display-size and edge-overlap geometry helpers
// shared across desktop input sharing coordination and layout sync.

import 'dart:math' as math;

import 'input_sharing_models.dart';

/// Minimum accepted physical display edge dimension in millimeters.
const int minDisplayPhysicalMm = 50;

/// Maximum accepted physical display edge dimension in millimeters.
const int maxDisplayPhysicalMm = 5000;

/// Maximum absolute signed center-to-center edge offset in millimeters.
const int maxEdgeOffsetMm = 10000;

/// Fallback pixel density (96 DPI ≈ 3.78 px/mm) when EDID size is unavailable.
const double _fallbackPxPerMm = 3.78;

/// Minimum fraction of the shorter shared edge kept overlapping when clamping.
const double _minOverlapFraction = 0.15;

/// Physical width and height of a single monitor in millimeters.
typedef InputSharingDisplaySizeMm = ({int widthMm, int heightMm});

/// Returns `true` when [size] carries valid bounded positive millimeter values.
bool isValidDisplayPhysicalSizeMm(InputSharingDisplaySizeMm size) =>
    size.widthMm >= minDisplayPhysicalMm &&
    size.widthMm <= maxDisplayPhysicalMm &&
    size.heightMm >= minDisplayPhysicalMm &&
    size.heightMm <= maxDisplayPhysicalMm;

/// Resolves [display]'s physical dimensions in millimeters, falling back to
/// 96 DPI estimation when EDID dimensions are absent.
InputSharingDisplaySizeMm inputDisplayPhysicalSizeMm(
  InputSharingDisplay display,
) {
  if (display.widthMm > 0 && display.heightMm > 0) {
    return (
      widthMm: display.widthMm
          .clamp(minDisplayPhysicalMm, maxDisplayPhysicalMm)
          .toInt(),
      heightMm: display.heightMm
          .clamp(minDisplayPhysicalMm, maxDisplayPhysicalMm)
          .toInt(),
    );
  }
  return (
    widthMm: (display.width.clamp(24, 32768) / _fallbackPxPerMm)
        .round()
        .clamp(minDisplayPhysicalMm, maxDisplayPhysicalMm)
        .toInt(),
    heightMm: (display.height.clamp(24, 32768) / _fallbackPxPerMm)
        .round()
        .clamp(minDisplayPhysicalMm, maxDisplayPhysicalMm)
        .toInt(),
  );
}

/// Returns the millimeter length of [size] along the axis of [edge].
int edgeAxisLengthMm(InputSharingDisplaySizeMm size, InputSharingEdge edge) =>
    edge == InputSharingEdge.left || edge == InputSharingEdge.right
    ? size.heightMm
    : size.widthMm;

/// Clamps [offsetMm] (peer center minus local center along [edge]) so at least
/// 15% of the shorter shared edge remains overlapping.
int clampEdgeOffsetMm({
  required InputSharingDisplaySizeMm local,
  required InputSharingDisplaySizeMm peer,
  required InputSharingEdge edge,
  required double offsetMm,
}) {
  if (!offsetMm.isFinite) return 0;
  final localLen = edgeAxisLengthMm(local, edge).toDouble();
  final peerLen = edgeAxisLengthMm(peer, edge).toDouble();
  final minOverlap = math.min(localLen, peerLen) * _minOverlapFraction;
  final maxOffset = math.max(0.0, (localLen + peerLen) / 2 - minOverlap);
  return offsetMm
      .clamp(-maxOffset, maxOffset)
      .round()
      .clamp(-maxEdgeOffsetMm, maxEdgeOffsetMm)
      .toInt();
}

/// Computes the normalized u16 crossing interval `[low, high]` on [local]'s
/// [edge] overlapping [peer] shifted by [offsetMm] (peer center minus local
/// center along [edge]).
InputSharingEdgeSpan computeEdgeSpanFromOffsetMm({
  required InputSharingDisplaySizeMm local,
  required InputSharingDisplaySizeMm peer,
  required InputSharingEdge edge,
  required int offsetMm,
}) {
  final clamped = clampEdgeOffsetMm(
    local: local,
    peer: peer,
    edge: edge,
    offsetMm: offsetMm.toDouble(),
  );
  final localLen = edgeAxisLengthMm(local, edge).toDouble();
  final peerLen = edgeAxisLengthMm(peer, edge).toDouble();
  final startMm = math.max(0.0, localLen / 2 + clamped - peerLen / 2);
  final endMm = math.min(localLen, localLen / 2 + clamped + peerLen / 2);
  final low = (startMm / localLen * 65535).round().clamp(0, 65534).toInt();
  final high = (endMm / localLen * 65535).round().clamp(low + 1, 65535).toInt();
  return (low: low, high: high);
}
