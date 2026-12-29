// Verifies exposed edge intervals, blocked-edge detection, and fallback edges.
@Timeout(Duration(seconds: 30))
library;

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_device_collaboration/src/collaboration_edge_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

/// Covers single-monitor, partial overhang, and fully blocked edge scenarios.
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

  test('computes overhang intervals on partially covered edges', () {
    const displays = [builtIn, externalAbove];
    expect(exposedEdgeIntervals(displays, 0, CollaborationEdge.top), isEmpty);
    expect(exposedEdgeIntervals(displays, 1, CollaborationEdge.bottom), const [
      (start: -215, end: -1),
      (start: 1470, end: 1684),
    ]);
  });

  test('returns false for unknown display IDs and falls back past blocks', () {
    const displays = [builtIn, externalAbove];
    expect(
      isCollaborationEdgeBlocked(displays, 'missing', CollaborationEdge.top),
      isFalse,
    );
    expect(
      firstUsableCollaborationEdge(
        displays,
        'builtin',
        preferred: CollaborationEdge.top,
      ),
      CollaborationEdge.right,
    );
  });

  test('returns empty intervals for displays smaller than corner margins', () {
    const tiny = (
      id: 'tiny',
      label: 'Tiny',
      x: 0,
      y: 0,
      width: 16,
      height: 16,
      widthMm: 50,
      heightMm: 50,
      isPrimary: true,
    );
    expect(
      exposedEdgeIntervals(const [tiny], 0, CollaborationEdge.left),
      isEmpty,
    );
    expect(
      firstUsableCollaborationEdge(
        const [tiny],
        'tiny',
        preferred: CollaborationEdge.bottom,
      ),
      CollaborationEdge.bottom,
    );
  });
}
