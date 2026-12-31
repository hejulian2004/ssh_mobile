// Verifies multi-display geometry, gap separation, blocked-edge detection, and
// cross-display peer hit-testing for DisplayArrangement.
@Timeout(Duration(seconds: 30))
library;

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_device_collaboration/src/display_arrangement_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Covers 2-local + 1-peer and 3-local monitor layouts without native input.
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
  const canvas = Size(680, 268);

  test('detects edges fully covered by another local display', () {
    const displays = [builtIn, externalAbove];
    expect(
      isCollaborationEdgeBlocked(displays, 'builtin', CollaborationEdge.top),
      isTrue,
    );
    expect(
      isCollaborationEdgeBlocked(displays, 'builtin', CollaborationEdge.right),
      isFalse,
    );
    expect(
      isCollaborationEdgeBlocked(displays, 'builtin', CollaborationEdge.left),
      isFalse,
    );
    expect(
      isCollaborationEdgeBlocked(displays, 'builtin', CollaborationEdge.bottom),
      isFalse,
    );
    expect(
      isCollaborationEdgeBlocked(displays, 'u27', CollaborationEdge.top),
      isFalse,
    );
    expect(
      isCollaborationEdgeBlocked(displays, 'u27', CollaborationEdge.bottom),
      isFalse,
    );
  });

  test('separates adjacent local displays and peer with visual gaps', () {
    const layout = CollaborationLayout(
      displayId: 'builtin',
      edge: CollaborationEdge.right,
    );
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [builtIn, externalAbove],
      layout: layout,
    );
    final u27Rect = metrics.others.single.box.rect;
    final builtInRect = metrics.selected.rect;
    final peerRect = metrics.peer.rect;

    expect(u27Rect.bottom, lessThan(builtInRect.top - 4));
    expect(u27Rect.bottom, lessThan(peerRect.top - 4));
    expect(peerRect.left, greaterThan(builtInRect.right + 4));
    expect(peerRect.overlaps(u27Rect), isFalse);
  });

  test('keeps three local displays in a row separated without overlap', () {
    const left = (
      id: 'left',
      label: 'Left',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: true,
    );
    const middle = (
      id: 'middle',
      label: 'Middle',
      x: 1920,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: false,
    );
    const right = (
      id: 'right',
      label: 'Right',
      x: 3840,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: false,
    );
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [left, middle, right],
      layout: const CollaborationLayout(
        displayId: 'left',
        edge: CollaborationEdge.left,
      ),
    );
    final byId = {for (final entry in metrics.others) entry.id: entry.box.rect};
    final leftRect = metrics.selected.rect;
    final middleRect = byId['middle']!;
    final rightRect = byId['right']!;

    expect(middleRect.left, greaterThan(leftRect.right + 4));
    expect(rightRect.left, greaterThan(middleRect.right + 4));
    expect(middleRect.overlaps(rightRect), isFalse);
  });

  test('hit-testing moves peer to exposed edges of another local display', () {
    const layout = CollaborationLayout(
      displayId: 'builtin',
      edge: CollaborationEdge.right,
    );
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [builtIn, externalAbove],
      layout: layout,
    );
    final u27Rect = metrics.others.single.box.rect;

    final toRightOfU27 = metrics.hitTestPeer(
      Offset(u27Rect.right + 24, u27Rect.center.dy),
      layout,
    );
    expect(toRightOfU27.displayId, 'u27');
    expect(toRightOfU27.edge, CollaborationEdge.right);

    final aboveU27 = metrics.hitTestPeer(
      Offset(u27Rect.center.dx, u27Rect.top - 24),
      layout,
    );
    expect(aboveU27.displayId, 'u27');
    expect(aboveU27.edge, CollaborationEdge.top);

    final intoBlockedTop = metrics.hitTestPeer(
      Offset(metrics.selected.rect.center.dx, metrics.selected.rect.top - 2),
      layout,
    );
    expect(
      isCollaborationEdgeBlocked(
        const [builtIn, externalAbove],
        intoBlockedTop.displayId,
        intoBlockedTop.edge,
      ),
      isFalse,
    );
  });

  test('firstUsableCollaborationEdge skips blocked edges', () {
    expect(
      firstUsableCollaborationEdge(
        const [builtIn, externalAbove],
        'builtin',
        preferred: CollaborationEdge.top,
      ),
      isNot(CollaborationEdge.top),
    );
  });

  test('handles displays whose rectangles partially overlap', () {
    const overlapA = (
      id: 'a',
      label: 'A',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: true,
    );
    const overlapB = (
      id: 'b',
      label: 'B',
      x: 1000,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: false,
    );
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [overlapA, overlapB],
      layout: const CollaborationLayout(
        displayId: 'a',
        edge: CollaborationEdge.right,
      ),
    );
    expect(metrics.blockedEdge, isTrue);
    final moved = metrics.hitTestPeer(
      Offset(metrics.selected.rect.left - 30, metrics.selected.rect.center.dy),
      const CollaborationLayout(displayId: 'a', edge: CollaborationEdge.right),
    );
    expect(moved.edge, CollaborationEdge.left);
  });

  test(
    'canvasDeltaToPixelOrigin scales mixed-DPI drag by primary display ratio',
    () {
      const fhdPrimary = (
        id: 'fhd',
        label: '1080p',
        x: 0,
        y: 0,
        width: 1920,
        height: 1080,
        widthMm: 600,
        heightMm: 340,
        isPrimary: true,
      );
      const uhdSecondary = (
        id: 'uhd',
        label: '4K',
        x: 1920,
        y: 0,
        width: 3840,
        height: 2160,
        widthMm: 600,
        heightMm: 340,
        isPrimary: false,
      );
      final metrics = DisplayArrangementMetrics.compute(
        canvas: canvas,
        displays: const [fhdPrimary, uhdSecondary],
        layout: const CollaborationLayout(
          displayId: 'fhd',
          edge: CollaborationEdge.left,
        ),
      );
      // Dragging vertically by half the primary monitor's canvas height moves
      // by half the primary monitor's OS pixel height (~540px), not 1080px.
      final halfPrimaryHeight = metrics.selected.height / 2;
      final origin = metrics.canvasDeltaToPixelOrigin(
        'uhd',
        Offset(0, halfPrimaryHeight),
      );
      expect(origin.y, closeTo(540, 2));
    },
  );

  test('scales peer box to true physical millimeter ratio against local', () {
    const mac14 = (
      id: 'mac',
      label: 'MacBook',
      x: 0,
      y: 0,
      width: 1512,
      height: 982,
      widthMm: 302,
      heightMm: 196,
      isPrimary: true,
    );
    const win27 = (widthMm: 597, heightMm: 336);
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [mac14],
      layout: CollaborationLayout.aligned(
        displayId: 'mac',
        edge: CollaborationEdge.right,
        alignment: (span: CollaborationLayout.defaultSpan, offsetMm: -70),
      ),
      peerDisplay: win27,
    );
    expect(
      metrics.peer.width / metrics.selected.width,
      closeTo(597 / 302, 0.01),
    );
    expect(
      metrics.peer.height / metrics.selected.height,
      closeTo(336 / 196, 0.01),
    );
    // Exact gap separation between boxes of different sizes.
    expect(
      metrics.peer.rect.left - metrics.selected.rect.right,
      closeTo(metrics.gap, 0.5),
    );
    // Bottom edges align when 27" peer is shifted up by 70mm relative to 14".
    expect(
      metrics.peer.rect.bottom,
      closeTo(metrics.selected.rect.bottom, 0.5),
    );
  });

  test('dragging smaller peer along larger local computes physical span', () {
    const win27Display = (
      id: 'win',
      label: '27" Monitor',
      x: 0,
      y: 0,
      width: 2560,
      height: 1440,
      widthMm: 597,
      heightMm: 336,
      isPrimary: true,
    );
    const mac14Peer = (widthMm: 302, heightMm: 196);
    const layout = CollaborationLayout(
      displayId: 'win',
      edge: CollaborationEdge.right,
    );
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: const [win27Display],
      layout: layout,
      peerDisplay: mac14Peer,
    );
    // Drag pointer to the right edge shifted +70mm down (bottom-aligned).
    final dragged = metrics.hitTestPeer(
      Offset(
        metrics.selected.rect.right + 40,
        metrics.selected.center.dy + 70 * metrics.scale,
      ),
      layout,
    );
    expect(dragged.edge, CollaborationEdge.right);
    expect(dragged.offsetMm, closeTo(70, 2));
    expect(dragged.low, closeTo((140 / 336 * 65535).round(), 300));
    expect(dragged.high, 65535);
  });
}
