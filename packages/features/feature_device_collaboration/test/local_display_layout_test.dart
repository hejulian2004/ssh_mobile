// Verifies local monitor snapping, primary anchoring, non-overlap, and
// single-component normalization for OS display arrangement drafts.
@Timeout(Duration(seconds: 30))
library;

import 'package:feature_device_collaboration/src/local_display_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises 2-display and 3-display normalization and snapping invariants.
void main() {
  const builtIn = (
    id: 'builtin',
    label: 'Built-in Retina Display',
    x: 0,
    y: 0,
    width: 1470,
    height: 956,
    widthMm: 291,
    heightMm: 189,
    isPrimary: true,
  );
  const externalAbove = (
    id: 'u27',
    label: 'U27U2G6R4B',
    x: -225,
    y: -1080,
    width: 1920,
    height: 1080,
    widthMm: 597,
    heightMm: 336,
    isPrimary: false,
  );

  test('normalizes shifted primary back to (0, 0) preserving offsets', () {
    final normalized = normalizeLocalDisplayOrigins([
      (
        id: 'builtin',
        label: 'Built-in',
        x: 100,
        y: 200,
        width: 1470,
        height: 956,
        widthMm: 291,
        heightMm: 189,
        isPrimary: true,
      ),
      (
        id: 'u27',
        label: 'U27',
        x: 1570,
        y: 200,
        width: 1920,
        height: 1080,
        widthMm: 597,
        heightMm: 336,
        isPrimary: false,
      ),
    ]);
    expect(normalized[0].x, 0);
    expect(normalized[0].y, 0);
    expect(normalized[1].x, 1470);
    expect(normalized[1].y, 0);
  });

  test('snaps detached and overlapping monitors onto free edges', () {
    final normalized = normalizeLocalDisplayOrigins([
      builtIn,
      (
        id: 'u27',
        label: 'U27',
        x: 500,
        y: 200,
        width: 1920,
        height: 1080,
        widthMm: 597,
        heightMm: 336,
        isPrimary: false,
      ),
      (
        id: 'side',
        label: 'Side',
        x: 9000,
        y: 9000,
        width: 1920,
        height: 1080,
        widthMm: 527,
        heightMm: 296,
        isPrimary: false,
      ),
    ]);
    for (var i = 0; i < normalized.length; i++) {
      final a = normalized[i];
      for (var j = i + 1; j < normalized.length; j++) {
        final b = normalized[j];
        final overlap =
            a.x < b.x + b.width &&
            b.x < a.x + a.width &&
            a.y < b.y + b.height &&
            b.y < a.y + a.height;
        expect(overlap, isFalse);
      }
    }
    expect(
      localOriginsChanged(const [builtIn, externalAbove], normalized),
      isTrue,
    );
  });

  test(
    'snaps dragged secondary monitor to right edge and ignores primary drag',
    () {
      final moved = snapLocalDisplay(
        const [builtIn, externalAbove],
        'u27',
        (x: 1600, y: 0),
      );
      expect(moved[0], builtIn);
      expect(moved[1].x, builtIn.width);
      expect(moved[1].y, 0);
      expect(
        localOriginsChanged(const [builtIn, externalAbove], moved),
        isTrue,
      );

      final unchanged = snapLocalDisplay(
        const [builtIn, externalAbove],
        'builtin',
        (x: 500, y: 500),
      );
      expect(unchanged, const [builtIn, externalAbove]);
      expect(
        localOriginsChanged(const [builtIn, externalAbove], unchanged),
        isFalse,
      );
    },
  );

  test(
    'slides past a partial blocker on the same edge without overlapping',
    () {
      const primary = (
        id: 'a',
        label: 'A',
        x: 0,
        y: 0,
        width: 1000,
        height: 1000,
        widthMm: 500,
        heightMm: 500,
        isPrimary: true,
      );
      const topRight = (
        id: 'b',
        label: 'B',
        x: 1000,
        y: 0,
        width: 1000,
        height: 500,
        widthMm: 500,
        heightMm: 250,
        isPrimary: false,
      );
      const moving = (
        id: 'c',
        label: 'C',
        x: -1000,
        y: 0,
        width: 1000,
        height: 500,
        widthMm: 500,
        heightMm: 250,
        isPrimary: false,
      );
      final snapped = snapLocalDisplay(
        const [primary, topRight, moving],
        'c',
        (x: 1000, y: 100),
      );
      final moved = snapped.firstWhere((d) => d.id == 'c');
      // Slides cleanly below B along A's exposed lower-right edge.
      expect(moved.x, 1000);
      expect(moved.y, 500);
    },
  );
}
