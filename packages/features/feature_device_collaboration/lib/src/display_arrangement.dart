// Drag the peer display to choose which local screen edge opens the route.
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_port.dart';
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
/// and editing mode shown in one proportional diagram.
typedef DisplayArrangementData = ({
  CollaborationLayout layout,
  List<CollaborationDisplay> displays,
  CollaborationDisplaySizeMm? peerDisplay,
  Map<String, Uint8List> displayWallpapers,
  Uint8List? peerWallpaper,
  CollaborationArrangementMode mode,
  ValueChanged<List<CollaborationDisplay>>? onLocalDisplaysChanged,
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

  /// Draws local displays and the peer in real proportions so users can align
  /// the shared edge accurately.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final multiDisplay = widget.data.displays.length > 1;
    final editable = _isLocalMode
        ? widget.data.onLocalDisplaysChanged != null
        : widget.onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: SizedBox(
            height: multiDisplay ? 268 : 232,
            child: LayoutBuilder(
              builder: (context, constraints) => _buildCanvas(
                Size(constraints.maxWidth, constraints.maxHeight),
                colors,
                editable,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(widget.labels.hint, style: theme.textTheme.bodySmall),
      ],
    );
  }

  /// Builds the interactive stack inside the measured [canvas] bounds.
  Widget _buildCanvas(Size canvas, ColorScheme colors, bool editable) {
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
    final edgeColor = metrics.blockedEdge ? colors.error : colors.primary;
    final peerAlpha = _isLocalMode ? 0.5 : 1.0;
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
              _screen(
                other.box,
                _ScreenFace(
                  other.label,
                  (
                    fill: colors.surfaceContainerHigh.withValues(alpha: 0.7),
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
                border: _isLocalMode && !(primaryById[other.id] ?? false)
                    ? colors.primary.withValues(alpha: 0.65)
                    : colors.outlineVariant,
                key: ValueKey('arrangement_other_${other.id}'),
              ),
            _screen(
              metrics.selected,
              _ScreenFace(
                selectedLabel,
                (
                  fill: colors.surfaceContainerHighest,
                  foreground: colors.onSurface,
                ),
                _isLocalMode &&
                        (primaryById[metrics.selectedDisplayId] ?? false)
                    ? Icons.lock_outline
                    : Icons.computer_outlined,
                backdrop: (
                  wallpaper:
                      widget.data.displayWallpapers[metrics.selectedDisplayId],
                  opacity: 1.0,
                ),
              ),
              border:
                  _isLocalMode &&
                      !(primaryById[metrics.selectedDisplayId] ?? false)
                  ? colors.primary
                  : colors.primary.withValues(alpha: 0.45),
              key: const ValueKey('arrangement_local_selected'),
            ),
            _screen(
              metrics.peer,
              _ScreenFace(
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
              key: const ValueKey('arrangement_peer'),
            ),
            _edge(metrics.selected, edgeColor),
          ],
        ),
      ),
    );
  }

  /// Marks the portion of the local edge that opens the other computer.
  Widget _edge(ScreenBox selected, Color color) {
    final low = _layout.low / 65535;
    final span = (_layout.high - _layout.low) / 65535;
    final vertical =
        _layout.edge == CollaborationEdge.left ||
        _layout.edge == CollaborationEdge.right;
    final rect = selected.rect;
    return Positioned(
      left: vertical
          ? rect.left +
                (_layout.edge == CollaborationEdge.right ? rect.width - 3 : 0)
          : rect.left + low * rect.width,
      top: vertical
          ? rect.top + low * rect.height
          : rect.top +
                (_layout.edge == CollaborationEdge.bottom
                    ? rect.height - 3
                    : 0),
      width: vertical ? 3 : rect.width * span,
      height: vertical ? rect.height * span : 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  /// Paints one labeled screen rectangle scaled to its display aspect ratio,
  /// using its desktop wallpaper thumbnail when available.
  Widget _screen(ScreenBox box, _ScreenFace face, {Color? border, Key? key}) {
    final compact = box.height < 42 || box.width < 46;
    final rect = box.rect;
    final wallpaper = face.wallpaper;
    final hasWallpaper = wallpaper != null && wallpaper.isNotEmpty;
    final fg = hasWallpaper
        ? Colors.white.withValues(alpha: face.opacity)
        : face.foreground;
    final textShadows = hasWallpaper
        ? const [Shadow(color: Color(0x99000000), blurRadius: 4)]
        : null;
    final labelContent = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!compact) Icon(face.icon, size: 17, color: fg),
          Text(
            face.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: compact ? 10 : 12,
              fontWeight: hasWallpaper ? FontWeight.w500 : null,
              shadows: textShadows,
            ),
          ),
        ],
      ),
    );
    return Positioned(
      key: key,
      left: rect.left,
      top: rect.top,
      width: box.width,
      height: box.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
          decoration: BoxDecoration(
            color: face.fill,
            borderRadius: BorderRadius.circular(6),
          ),
          foregroundDecoration: border == null
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: border),
                ),
          child: hasWallpaper
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: face.opacity,
                      child: Image.memory(
                        wallpaper,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        // Fall back cleanly if a thumbnail fails to decode.
                        errorBuilder: (_, _, _) => ColoredBox(color: face.fill),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.22 * face.opacity),
                            Colors.black.withValues(alpha: 0.46 * face.opacity),
                          ],
                        ),
                      ),
                    ),
                    Center(child: labelContent),
                  ],
                )
              : labelContent,
        ),
      ),
    );
  }
}

/// Visual styling bundle for one rendered display box.
class _ScreenFace {
  /// Creates a face description carrying label, colors, icon, and optional
  /// wallpaper backdrop metadata.
  const _ScreenFace(
    this.label,
    this.colors,
    this.icon, {
    this.backdrop = (wallpaper: null, opacity: 1.0),
  });

  final String label;
  final ({Color fill, Color foreground}) colors;
  final IconData icon;
  final ({Uint8List? wallpaper, double opacity}) backdrop;

  /// Base fill color used when no wallpaper is present or decoding fails.
  Color get fill => colors.fill;

  /// Foreground color used when no wallpaper is present.
  Color get foreground => colors.foreground;

  /// Optional wallpaper JPEG thumbnail bytes.
  Uint8List? get wallpaper => backdrop.wallpaper;

  /// Opacity applied to wallpaper and foreground when dimmed in local mode.
  double get opacity => backdrop.opacity;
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
