// Drag the peer display to choose which local screen edge opens the route.
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_port.dart';
import 'collaboration_studio_theme.dart';
import 'display_arrangement_backdrop.dart';
import 'display_arrangement_metrics.dart';
import 'local_display_layout.dart';

/// Names drawn on the local screen, the peer screen, and the caption.
final class DisplayArrangementLabels {
  /// Creates the three visible strings for one arrangement diagram.
  const DisplayArrangementLabels({
    required this.localName,
    required this.peerName,
    required this.hint,
  });

  /// Name of this computer.
  final String localName;

  /// Name of the paired computer.
  final String peerName;

  /// Caption under the diagram.
  final String hint;
}

/// Layout, local displays, peer physical size, optional wallpaper thumbnails,
/// editing mode, optional top-left overlay control, and fill behavior.
typedef DisplayArrangementData = ({
  CollaborationLayout layout,
  List<CollaborationDisplay> displays,
  CollaborationDisplaySizeMm? peerDisplay,
  Map<String, Uint8List> displayWallpapers,
  Uint8List? peerWallpaper,
  CollaborationArrangementMode mode,
  ValueChanged<List<CollaborationDisplay>>? onLocalDisplaysChanged,
  Widget? topLeftControl,
});

/// Renders local displays and the draggable paired computer in real physical
/// proportions, supporting multi-display edge docking and click switching.
class DisplayArrangement extends StatefulWidget {
  /// Creates an interactive arrangement diagram bound to [data] and [labels].
  const DisplayArrangement({
    super.key,
    required this.data,
    required this.labels,
    required this.onChanged,
  });

  /// Current edge, span, and connected local displays.
  final DisplayArrangementData data;

  /// Visible labels for the local computer, peer computer, and caption.
  final DisplayArrangementLabels labels;

  /// Receives updated layouts while dragging or switching displays, or `null`
  /// when editing is locked.
  final ValueChanged<CollaborationLayout>? onChanged;

  /// Creates gesture-tracking state that stabilizes coordinates mid-drag.
  @override
  State<DisplayArrangement> createState() => _DisplayArrangementState();
}

class _DisplayArrangementState extends State<DisplayArrangement> {
  /// Frozen coordinate snapshot captured at pan start to avoid feedback jumps
  /// when dragging the peer or a non-primary local display.
  DisplayArrangementMetrics? _dragMetrics;
  String? _draggedLocalId;
  Offset? _dragStartPointer;
  List<CollaborationDisplay>? _dragStartDisplays;

  /// Current edge and span layout from [widget.data].
  CollaborationLayout get _layout => widget.data.layout;

  /// Whether the canvas is currently editing local OS monitor positions.
  bool get _isLocalMode =>
      widget.data.mode == CollaborationArrangementMode.localDisplays;

  /// Handles dragging in either peer-edge mode or local-display layout mode.
  void _handlePanStart(Offset position, DisplayArrangementMetrics metrics) {
    _dragMetrics = metrics;
    if (_isLocalMode) {
      if (widget.data.onLocalDisplaysChanged == null) return;
      _draggedLocalId = metrics.hitTestDraggableLocalDisplay(position);
      _dragStartPointer = position;
      _dragStartDisplays = widget.data.displays;
      return;
    }
    _movePeer(position, metrics);
  }

  /// Applies drag movement against the frozen pan-start geometry snapshot.
  void _handlePanUpdate(Offset position, DisplayArrangementMetrics fallback) {
    if (_isLocalMode) {
      final callback = widget.data.onLocalDisplaysChanged;
      final draggedId = _draggedLocalId;
      final start = _dragStartPointer;
      final startDisplays = _dragStartDisplays;
      final basis = _dragMetrics;
      if (callback == null ||
          draggedId == null ||
          start == null ||
          startDisplays == null ||
          basis == null) {
        return;
      }
      final candidateOrigin = basis.canvasDeltaToPixelOrigin(
        draggedId,
        position - start,
      );
      callback(snapLocalDisplay(startDisplays, draggedId, candidateOrigin));
      return;
    }
    _movePeer(position, fallback);
  }

  /// Handles dragging by mapping [position] against the stabilized snapshot.
  void _movePeer(Offset position, DisplayArrangementMetrics fallback) {
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    final basis = _dragMetrics?.canvas == fallback.canvas
        ? _dragMetrics!
        : fallback;
    _dragMetrics = basis;
    final next = basis.hitTestPeer(position, _layout);
    if (next != _layout) onChanged(next);
  }

  /// Switches the active local display when tapping an unselected screen.
  void _handleTapUp(Offset position, DisplayArrangementMetrics metrics) {
    if (_isLocalMode) return;
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    final tappedId = metrics.hitTestOtherDisplay(position);
    if (tappedId != null) {
      final edge = firstUsableCollaborationEdge(
        widget.data.displays,
        tappedId,
        preferred: _layout.edge,
      );
      final targetDisplay = widget.data.displays.firstWhere(
        (d) => d.id == tappedId,
      );
      final localMm = displayPhysicalSizeMm(targetDisplay);
      final peerMm = peerPhysicalSizeMm(widget.data.peerDisplay, localMm);
      final offsetMm = edge == _layout.edge
          ? clampCollaborationOffsetMm(
              local: localMm,
              peer: peerMm,
              edge: edge,
              offsetMm: _layout.offsetMm.toDouble(),
            )
          : 0;
      final span = computeCollaborationEdgeSpan(
        local: localMm,
        peer: peerMm,
        edge: edge,
        offsetMm: offsetMm,
      );
      onChanged(
        CollaborationLayout.aligned(
          displayId: tappedId,
          edge: edge,
          alignment: (span: span, offsetMm: offsetMm),
          options: _layout.options,
        ),
      );
      return;
    }
    final next = metrics.hitTestPeer(position, _layout);
    if (next != _layout) onChanged(next);
  }

  /// Clears the frozen drag snapshot once a pan gesture finishes or cancels.
  void _endDrag() {
    _dragMetrics = null;
    _draggedLocalId = null;
    _dragStartPointer = null;
    _dragStartDisplays = null;
  }

  /// Draws the architectural drafting mat, physical-scale screens, and caption.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = CollaborationStudioTokens.of(context);
    final multiDisplay = widget.data.displays.length > 1;
    final editable = _isLocalMode
        ? widget.data.onLocalDisplaysChanged != null
        : widget.onChanged != null;
    final mat = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.stageMatBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.cardBorder),
        ),
        child: CustomPaint(
          painter: StageDotGridPainter(dotColor: tokens.stageDotColor),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wideStage = constraints.maxWidth >= 520;
              final fallbackHeight = wideStage
                  ? (multiDisplay ? 350.0 : 320.0)
                  : (multiDisplay ? 300.0 : 268.0);
              final resolvedHeight = constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : fallbackHeight;
              return SizedBox(
                height: resolvedHeight,
                child: _buildCanvas(
                  Size(constraints.maxWidth, resolvedHeight),
                  colors,
                  tokens,
                  editable,
                ),
              );
            },
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, outer) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (outer.hasBoundedHeight) Expanded(child: mat) else mat,
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                editable
                    ? Icons.open_with_rounded
                    : Icons.lock_outline_rounded,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.labels.hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Builds the interactive stack inside the measured [canvas] bounds.
  Widget _buildCanvas(
    Size canvas,
    ColorScheme colors,
    CollaborationStudioTokens tokens,
    bool editable,
  ) {
    final metrics = DisplayArrangementMetrics.compute(
      canvas: canvas,
      displays: widget.data.displays,
      layout: _layout,
      peerDisplay: widget.data.peerDisplay,
    );
    final primaryById = {
      for (final d in widget.data.displays) d.id: d.isPrimary,
    };
    final selectedDisplayLabel = widget.data.displays
        .where((d) => d.id == metrics.selectedDisplayId)
        .map((d) => d.label)
        .firstOrNull;
    final selectedLabel =
        _isLocalMode &&
            selectedDisplayLabel != null &&
            selectedDisplayLabel.isNotEmpty
        ? selectedDisplayLabel
        : widget.labels.localName;
    final seamColor = metrics.blockedEdge
        ? tokens.dangerAccent
        : tokens.seamAccent;
    final peerAlpha = _isLocalMode ? 0.5 : 1.0;
    final seamRect = DisplayArrangementCrossingSeam.computeSeamRect(
      metrics.selected,
      _layout,
    );
    return MouseRegion(
      cursor: editable ? SystemMouseCursors.grab : SystemMouseCursors.basic,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        // Defer drag snapshot capture to pan start so mid-drag target changes
        // cannot rescale coordinates under the pointer, and accept 2D drags at
        // touch slop so an enclosing ListView cannot steal vertical drags.
        gestures: editable
            ? {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      () => TapGestureRecognizer(),
                      (instance) {
                        instance.onTapUp = (event) =>
                            _handleTapUp(event.localPosition, metrics);
                      },
                    ),
                _ArrangementPanRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      _ArrangementPanRecognizer
                    >(() => _ArrangementPanRecognizer(), (instance) {
                      instance.onStart = (event) =>
                          _handlePanStart(event.localPosition, metrics);
                      instance.onUpdate = (event) =>
                          _handlePanUpdate(event.localPosition, metrics);
                      instance.onEnd = (_) => _endDrag();
                      instance.onCancel = _endDrag;
                    }),
              }
            : const {},
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final other in metrics.others)
              _positionedTile(
                box: other.box,
                face: ArrangementScreenFace(
                  other.label,
                  (
                    fill: colors.surfaceContainerHigh.withValues(alpha: 0.78),
                    foreground: colors.onSurfaceVariant,
                  ),
                  _isLocalMode && (primaryById[other.id] ?? false)
                      ? Icons.lock_outline
                      : Icons.monitor_outlined,
                  backdrop: (
                    wallpaper: widget.data.displayWallpapers[other.id],
                    opacity: 1.0,
                  ),
                ),
                style: (
                  border: _isLocalMode && !(primaryById[other.id] ?? false)
                      ? tokens.seamAccent.withValues(alpha: 0.75)
                      : tokens.cardBorder,
                  elevated: false,
                ),
                key: ValueKey('arrangement_other_${other.id}'),
              ),
            _positionedTile(
              box: metrics.selected,
              face: ArrangementScreenFace(
                selectedLabel,
                (
                  fill: colors.surfaceContainerHighest,
                  foreground: colors.onSurface,
                ),
                _isLocalMode &&
                        (primaryById[metrics.selectedDisplayId] ?? false)
                    ? Icons.lock_outline
                    : Icons.laptop_mac_rounded,
                backdrop: (
                  wallpaper:
                      widget.data.displayWallpapers[metrics.selectedDisplayId],
                  opacity: 1.0,
                ),
              ),
              style: (
                border:
                    _isLocalMode &&
                        !(primaryById[metrics.selectedDisplayId] ?? false)
                    ? tokens.seamAccent
                    : tokens.seamAccent.withValues(alpha: 0.55),
                elevated: true,
              ),
              key: const ValueKey('arrangement_local_selected'),
            ),
            _positionedTile(
              box: metrics.peer,
              face: ArrangementScreenFace(
                widget.labels.peerName,
                (
                  fill: colors.primaryContainer.withValues(alpha: peerAlpha),
                  foreground: colors.onPrimaryContainer.withValues(
                    alpha: peerAlpha,
                  ),
                ),
                Icons.mouse_outlined,
                backdrop: (
                  wallpaper: widget.data.peerWallpaper,
                  opacity: peerAlpha,
                ),
              ),
              style: (
                border: colors.onSurface.withValues(alpha: 0.16 * peerAlpha),
                elevated: !_isLocalMode,
              ),
              key: const ValueKey('arrangement_peer'),
            ),
            Positioned.fromRect(
              rect: seamRect,
              child: DisplayArrangementCrossingSeam(
                selected: metrics.selected,
                layout: _layout,
                color: seamColor,
              ),
            ),
            if (widget.data.topLeftControl case final control?)
              Positioned(left: 12, top: 12, child: control),
          ],
        ),
      ),
    );
  }

  /// Wraps one [DisplayArrangementScreenTile] in a direct [Stack] [Positioned].
  Widget _positionedTile({
    required ScreenBox box,
    required ArrangementScreenFace face,
    required ArrangementTileStyle style,
    Key? key,
  }) {
    return Positioned.fromRect(
      key: key,
      rect: box.rect,
      child: DisplayArrangementScreenTile(box: box, face: face, style: style),
    );
  }
}

/// Claims 2D drags at scrollable hit slop so an enclosing vertical ListView
/// does not steal upward or downward peer drags while short taps still work.
final class _ArrangementPanRecognizer extends PanGestureRecognizer {
  /// Accepts pan movement once it crosses normal touch slop instead of double
  /// pan slop so descendant drags win ties with ancestor scrollables.
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final slop =
        deviceTouchSlop ?? computeHitSlop(pointerDeviceKind, gestureSettings);
    return globalDistanceMoved.abs() > slop;
  }
}
