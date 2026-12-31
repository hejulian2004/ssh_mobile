// Unit tests for physical display size resolution, offset clamping, and
// symmetric millimeter-aligned edge crossing span computation.
import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Covers EDID/fallback sizing, clamping bounds, and Mac↔Win symmetry.
void main() {
  const mac14 = (widthMm: 302, heightMm: 196);
  const win27 = (widthMm: 597, heightMm: 336);

  test('inputDisplayPhysicalSizeMm prefers EDID and falls back to 96 DPI', () {
    const withEdid = (
      id: 'edid',
      label: '27"',
      x: 0,
      y: 0,
      width: 2560,
      height: 1440,
      widthMm: 597,
      heightMm: 336,
      isPrimary: true,
    );
    expect(inputDisplayPhysicalSizeMm(withEdid), win27);

    const noEdid = (
      id: 'no-edid',
      label: 'FHD',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 0,
      heightMm: 0,
      isPrimary: true,
    );
    expect(inputDisplayPhysicalSizeMm(noEdid), (
      widthMm: (1920 / 3.78).round(),
      heightMm: (1080 / 3.78).round(),
    ));
  });

  test('bottom-aligned 14" Mac next to 27" Win produces exact overlap', () {
    // Win center = 168mm, Mac center = 336 - 98 = 238mm => offset = +70mm.
    final winSpan = computeEdgeSpanFromOffsetMm(
      local: win27,
      peer: mac14,
      edge: InputSharingEdge.right,
      offsetMm: 70,
    );
    // Mac perspective: mirrored offset = -70mm => full 14" edge overlaps.
    final macSpan = computeEdgeSpanFromOffsetMm(
      local: mac14,
      peer: win27,
      edge: InputSharingEdge.left,
      offsetMm: -70,
    );
    expect(winSpan.low, closeTo((140 / 336 * 65535).round(), 1));
    expect(winSpan.high, 65535);
    expect(macSpan.low, 0);
    expect(macSpan.high, 65535);
  });

  test('partial overhang yields identical physical overlap length on both', () {
    // Shift Mac center to Win bottom edge (+168mm): top half of Mac (98mm)
    // overlaps bottom 98mm of Win.
    final winSpan = computeEdgeSpanFromOffsetMm(
      local: win27,
      peer: mac14,
      edge: InputSharingEdge.right,
      offsetMm: 168,
    );
    final macSpan = computeEdgeSpanFromOffsetMm(
      local: mac14,
      peer: win27,
      edge: InputSharingEdge.left,
      offsetMm: -168,
    );
    final winOverlapMm = (winSpan.high - winSpan.low) / 65535 * win27.heightMm;
    final macOverlapMm = (macSpan.high - macSpan.low) / 65535 * mac14.heightMm;
    expect(winOverlapMm, closeTo(98.0, 0.5));
    expect(macOverlapMm, closeTo(98.0, 0.5));
    expect(winSpan.high, 65535);
    expect(macSpan.low, 0);
  });

  test('horizontal edges use widthMm and clamp to at least 15% overlap', () {
    final clamped = clampEdgeOffsetMm(
      local: win27,
      peer: mac14,
      edge: InputSharingEdge.top,
      offsetMm: 9999,
    );
    final expectedMax = ((597 + 302) / 2 - 302 * 0.15).round();
    expect(clamped, expectedMax);
    expect(
      clampEdgeOffsetMm(
        local: win27,
        peer: mac14,
        edge: InputSharingEdge.top,
        offsetMm: double.nan,
      ),
      0,
    );
  });

  test('isValidDisplayPhysicalSizeMm enforces bounds', () {
    expect(isValidDisplayPhysicalSizeMm(mac14), isTrue);
    expect(isValidDisplayPhysicalSizeMm((widthMm: 49, heightMm: 200)), isFalse);
    expect(
      isValidDisplayPhysicalSizeMm((widthMm: 200, heightMm: 5001)),
      isFalse,
    );
  });
}
