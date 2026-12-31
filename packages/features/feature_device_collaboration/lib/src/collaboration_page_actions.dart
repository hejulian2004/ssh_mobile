// Session bridge actions and status banners for CollaborationPage.
part of 'collaboration_page.dart';

/// Builds bridge action buttons and status/error banners for [CollaborationPage].
extension _CollaborationPageActions on _CollaborationPageState {
  /// Resolves the semantic bridge status tone for [CollaborationRoleCard].
  CollaborationBridgeTone _roleTone(
    CollaborationPhase phase,
    bool active,
    bool reconnecting,
  ) {
    if (active) {
      return phase == CollaborationPhase.connecting
          ? CollaborationBridgeTone.reconnecting
          : CollaborationBridgeTone.active;
    }
    if (reconnecting) return CollaborationBridgeTone.reconnecting;
    return CollaborationBridgeTone.idle;
  }

  /// Builds the status line displayed inside the role card.
  String? _roleDetail(
    CollaborationPhase phase,
    bool active,
    bool reconnecting,
  ) {
    if (active) {
      return phase == CollaborationPhase.connecting && reconnecting
          ? label('正在自动重连…', 'Reconnecting automatically…')
          : _phase(phase);
    }
    if (reconnecting) {
      return label('正在后台自动重连…', 'Reconnecting in the background…');
    }
    return null;
  }

  /// Builds the primary role card actions for active, reconnecting, and idle states.
  Widget _roleAction(
    CollaborationSettings settings,
    CollaborationLayout? layout,
    bool active,
    bool reconnecting,
  ) {
    final colors = Theme.of(context).colorScheme;
    if (active) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          onPressed: _busy ? null : _endSession,
          style: FilledButton.styleFrom(
            backgroundColor: colors.errorContainer.withValues(alpha: 0.72),
            foregroundColor: colors.onErrorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          icon: const Icon(Icons.stop_rounded, size: 18),
          label: Text(label('结束', 'End')),
        ),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        if (reconnecting) ...[
          _retryButton(settings, layout),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _endSession,
            icon: const Icon(Icons.stop_rounded, size: 18),
            label: Text(label('停止重连', 'Stop reconnecting')),
          ),
        ] else
          _startButton(settings, layout),
        _allowButton(settings, layout),
        if (widget.port.bluetoothEnabled && settings.authorized)
          OutlinedButton.icon(
            onPressed:
                _busy ||
                    !settings.permitted ||
                    layout == null ||
                    _hasPendingArrangement
                ? null
                : () => _run(
                    () => widget.port.pairAndStart(widget.peerId, layout),
                  ),
            icon: const Icon(Icons.bluetooth_searching, size: 18),
            label: Text(label('蓝牙配对并连接', 'Pair and connect via Bluetooth')),
          ),
      ],
    );
  }

  /// Triggers an immediate reconnect attempt while keep-alive is backing off.
  Widget _retryButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final ready =
        !_busy &&
        !_hasPendingArrangement &&
        settings.permitted &&
        settings.authorized &&
        layout != null;
    return FilledButton.icon(
      onPressed: ready
          ? () => _run(() => widget.port.start(widget.peerId, layout))
          : null,
      icon: const Icon(Icons.refresh_rounded, size: 18),
      label: Text(label('立即重试', 'Retry now')),
    );
  }

  /// Starts bidirectional keyboard/mouse sharing with the peer.
  Widget _startButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final ready =
        !_busy &&
        !_hasPendingArrangement &&
        settings.permitted &&
        settings.authorized &&
        layout != null;
    return FilledButton.icon(
      onPressed: ready
          ? () => _run(() => widget.port.start(widget.peerId, layout))
          : null,
      icon: const Icon(Icons.keyboard_rounded, size: 18),
      label: Text(label('开始', 'Start')),
    );
  }

  /// Saves the layout and allows the peer to control this computer.
  Widget _allowButton(
    CollaborationSettings settings,
    CollaborationLayout? layout,
  ) {
    final dirty = !settings.authorized || layout != settings.layout;
    final ready =
        !_busy &&
        !_hasPendingArrangement &&
        settings.permitted &&
        layout != null &&
        dirty;
    return OutlinedButton(
      onPressed: ready ? _authorize : null,
      child: Text(
        settings.authorized ? label('保存', 'Save') : label('允许', 'Allow'),
      ),
    );
  }

  /// Displays the latest action error inside a subtle tinted banner.
  Widget _resultBanner(CollaborationStudioTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.dangerAccent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: tokens.dangerAccent.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: tokens.dangerAccent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _resultMessage(),
                style: TextStyle(
                  color: tokens.dangerAccent,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Displays the pending layout sync notice when the peer is offline.
  Widget _syncPendingBanner(CollaborationStudioTokens tokens) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.seamAccent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.seamAccent.withValues(alpha: 0.28)),
        ),
        child: Row(
          children: [
            Icon(Icons.sync_rounded, size: 18, color: tokens.seamAccent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label(
                  '屏幕排布待同步，对端在线后将自动同步。',
                  'Display layout pending sync; will sync automatically when the peer is online.',
                ),
                style: TextStyle(
                  color: tokens.seamAccent,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lays out the desktop right control column first, then stretches the left
/// stage card to match the exact right-column height in a single layout pass
/// without invoking intrinsic queries on descendant [LayoutBuilder]s.
class _WorkbenchEqualHeightRow extends MultiChildRenderObjectWidget {
  /// Creates an 8:5 desktop workbench row aligning [left] to [right]'s height.
  _WorkbenchEqualHeightRow({
    required Widget left,
    required Widget right,
    this.minHeight = 520.0,
  }) : super(children: [left, right]);

  /// Minimum shared height so multi-display stage controls stay roomy.
  final double minHeight;

  /// Creates the single-pass equal-height render object.
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWorkbenchEqualHeightRow(minHeight: minHeight);

  /// Updates [minHeight] when switching between single and multi-display hosts.
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderWorkbenchEqualHeightRow renderObject,
  ) {
    renderObject.minHeight = minHeight;
  }
}

/// Parent data storing child paint offsets for [_RenderWorkbenchEqualHeightRow].
class _WorkbenchRowParentData extends ContainerBoxParentData<RenderBox> {}

/// Single-pass 8:5 row layout that sizes the left stage to the right column's
/// measured height so both cards align flush at top and bottom.
class _RenderWorkbenchEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WorkbenchRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WorkbenchRowParentData> {
  /// Creates the render object with an initial [minHeight] floor.
  _RenderWorkbenchEqualHeightRow({required double minHeight})
    : _minHeight = minHeight;

  static const double _gap = 20.0;
  double _minHeight;

  /// Updates the minimum shared column height and schedules layout if changed.
  set minHeight(double value) {
    if (_minHeight == value) return;
    _minHeight = value;
    markNeedsLayout();
  }

  /// Attaches [_WorkbenchRowParentData] to each child.
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WorkbenchRowParentData) {
      child.parentData = _WorkbenchRowParentData();
    }
  }

  /// Measures the right column first and constrains the left stage to match it.
  @override
  void performLayout() {
    final left = firstChild!;
    final right = childAfter(left)!;
    final totalWidth = constraints.maxWidth;
    final usableWidth = totalWidth - _gap;
    final leftWidth = usableWidth * 8 / 13;
    final rightWidth = usableWidth - leftWidth;

    right.layout(
      BoxConstraints.tightFor(width: rightWidth),
      parentUsesSize: true,
    );
    final targetHeight = right.size.height < _minHeight
        ? _minHeight
        : right.size.height;
    if (targetHeight > right.size.height) {
      right.layout(
        BoxConstraints.tightFor(width: rightWidth, height: targetHeight),
        parentUsesSize: true,
      );
    }
    left.layout(
      BoxConstraints.tightFor(width: leftWidth, height: targetHeight),
      parentUsesSize: true,
    );
    (left.parentData! as _WorkbenchRowParentData).offset = Offset.zero;
    (right.parentData! as _WorkbenchRowParentData).offset = Offset(
      leftWidth + _gap,
      0,
    );
    size = Size(totalWidth, targetHeight);
  }

  /// Paints both columns in child order.
  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  /// Routes pointer hit tests to both columns.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
