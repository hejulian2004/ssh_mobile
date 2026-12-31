/// Display selector, proportional screen diagram, and shortcut controls card.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'collaboration_arrangement_bar.dart';
import 'collaboration_edge_exposure.dart';
import 'collaboration_layout.dart';
import 'collaboration_port.dart';
import 'display_arrangement.dart';
import 'local_display_layout.dart';

/// Optional local-display arrangement controls supplied to the settings card.
typedef CollaborationLocalArrangement = ({
  CollaborationArrangementMode mode,
  List<CollaborationDisplay> displays,
  bool busy,
  CollaborationPendingArrangement? pending,
  int remainingSeconds,
  ArrangementBarCallbacks callbacks,
  ValueChanged<List<CollaborationDisplay>> onDisplaysChanged,
});

/// Inputs rendered by [CollaborationSettingsCard].
typedef CollaborationSettingsCardData = ({
  CollaborationSettings settings,
  CollaborationLayout? layout,
  String peerName,
  bool locked,
  CollaborationLocalArrangement? localArrangement,
});

/// Grouped display picker, proportional arrangement canvas, and shortcut mode
/// controls for one paired device.
class CollaborationSettingsCard extends StatelessWidget {
  /// Creates the display and layout settings surface.
  const CollaborationSettingsCard({
    super.key,
    required this.data,
    required this.onChanged,
  });

  /// Current displays, draft layout, peer name, and lock state.
  final CollaborationSettingsCardData data;

  /// Called whenever the user picks a different display, edge, span, or
  /// shortcut mode.
  final ValueChanged<CollaborationLayout> onChanged;

  /// Builds the grouped display, arrangement, and shortcut controls card.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    /// Picks the localized label for the active locale.
    String label(String chinese, String english) => zh ? chinese : english;
    final layout = data.layout;
    final local = data.localArrangement;
    final canArrange =
        local != null &&
        data.settings.canArrangeLocalDisplays &&
        data.settings.displays.length > 1;
    final localMode =
        canArrange && local.mode == CollaborationArrangementMode.localDisplays;
    final peerControlsLocked =
        data.locked || localMode || local?.pending != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _displayField(label, locked: peerControlsLocked),
            if (layout == null) ...[
              const SizedBox(height: 12),
              Text(label('选择一块当前连接的显示器。', 'Select a connected display.')),
            ] else
              _layoutEditor(layout, theme, label),
            const SizedBox(height: 16),
            _shortcutHint(theme, colors, label),
          ],
        ),
      ),
    );
  }

  /// Renders the dropdown for choosing the local cross-screen display.
  Widget _displayField(
    String Function(String, String) label, {
    required bool locked,
  }) {
    final layout = data.layout;
    return DropdownButtonFormField<String>(
      initialValue: layout?.displayId,
      key: ValueKey(layout?.displayId),
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label('本机跨屏显示器', 'Local display'),
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final display in data.settings.displays)
          DropdownMenuItem(
            value: display.id,
            child: Text(
              _displayTitle(display),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: locked
          ? null
          : (id) {
              if (id == null) return;
              onChanged(_replacedDisplay(layout, id));
            },
    );
  }

  /// Formats a display with its physical diagonal/mm when reported by EDID.
  String _displayTitle(CollaborationDisplay d) {
    if (d.widthMm > 0 && d.heightMm > 0) {
      final diag = math.sqrt(d.widthMm * d.widthMm + d.heightMm * d.heightMm);
      return '${d.label} · ${(diag / 25.4).toStringAsFixed(1)}" (${d.widthMm} × ${d.heightMm} mm)';
    }
    return '${d.label} · ${d.width} × ${d.height}';
  }

  /// Builds a layout with [id] while preserving existing edge, shortcut, and
  /// clipboard sync choices, falling back to an exposed edge if needed.
  CollaborationLayout _replacedDisplay(CollaborationLayout? layout, String id) {
    final preferred = layout?.edge ?? CollaborationEdge.right;
    final edge = firstUsableCollaborationEdge(
      data.settings.displays,
      id,
      preferred: preferred,
    );
    return alignedCollaborationLayout(
      displays: data.settings.displays,
      target: (
        displayId: id,
        edge: edge,
        rawOffsetMm: edge == preferred && layout != null ? layout.offsetMm : 0,
      ),
      options: layout?.options ?? CollaborationLayout.defaultOptions,
      peerDisplay: data.settings.peerDisplay,
    );
  }

  /// Renders the proportional drag diagram, edge chips, shortcut chips, and
  /// clipboard sync toggle.
  Widget _layoutEditor(
    CollaborationLayout layout,
    ThemeData theme,
    String Function(String, String) label,
  ) {
    final local = data.localArrangement;
    final canArrange =
        local != null &&
        data.settings.canArrangeLocalDisplays &&
        data.settings.displays.length > 1;
    final mode = canArrange
        ? local.mode
        : CollaborationArrangementMode.peerEdge;
    final localMode = mode == CollaborationArrangementMode.localDisplays;
    final peerControlsLocked =
        data.locked || localMode || local?.pending != null;
    final activeDisplays = localMode && local != null
        ? local.displays
        : data.settings.displays;
    final blocked = isCollaborationEdgeBlocked(
      activeDisplays,
      layout.displayId,
      layout.edge,
    );
    final dirty =
        local != null &&
        localOriginsChanged(data.settings.displays, local.displays);
    final onLocalChanged =
        localMode && local != null && !local.busy && local.pending == null
        ? local.onDisplaysChanged
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canArrange) ...[
          const SizedBox(height: 12),
          CollaborationArrangementModeBar(
            mode: mode,
            onChanged: local.busy || local.pending != null
                ? null
                : local.callbacks.onModeChanged,
          ),
        ],
        const SizedBox(height: 12),
        DisplayArrangement(
          data: (
            layout: layout,
            displays: activeDisplays,
            peerDisplay: data.settings.peerDisplay,
            displayWallpapers: data.settings.displayWallpapers,
            peerWallpaper: data.settings.peerWallpaper,
            mode: mode,
            onLocalDisplaysChanged: onLocalChanged,
          ),
          labels: DisplayArrangementLabels(
            localName: label('本机', 'This computer'),
            peerName: data.peerName,
            hint: _layoutHint(
              localMode: localMode,
              multiDisplay: activeDisplays.length > 1,
              label: label,
            ),
          ),
          onChanged: peerControlsLocked ? null : onChanged,
        ),
        if (blocked) ...[
          const SizedBox(height: 4),
          Text(
            _blockedEdgeCopy(localMode: localMode, label: label),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (canArrange && (localMode || local.pending != null)) ...[
          const SizedBox(height: 12),
          CollaborationArrangementActionBar(
            data: (
              mode: mode,
              busy: local.busy,
              dirty: dirty,
              pending: local.pending,
              remainingSeconds: local.remainingSeconds,
            ),
            callbacks: local.callbacks,
          ),
        ],
        const SizedBox(height: 12),
        _edgeChoices(layout, activeDisplays, label, locked: peerControlsLocked),
        const SizedBox(height: 12),
        _edgeMappingChoices(layout, theme, label, locked: peerControlsLocked),
        const SizedBox(height: 12),
        _pollingRateChoices(layout, theme, label, locked: peerControlsLocked),
        const SizedBox(height: 8),
        _clipboardToggle(layout, theme, label, locked: peerControlsLocked),
      ],
    );
  }

  /// Returns localized interaction guidance for the active arrangement mode.
  String _layoutHint({
    required bool localMode,
    required bool multiDisplay,
    required String Function(String, String) label,
  }) {
    if (localMode) {
      return label(
        '拖动副显示器吸附到其他显示器的边缘，主显示器固定为原点；点击“应用显示器排布”写入系统（15 秒内可确认保留或自动还原）',
        'Drag a secondary display to snap onto another monitor. Primary stays anchored at (0, 0). Apply writes to the OS with a 15-second confirm/revert window.',
      );
    }
    if (multiDisplay) {
      return label(
        '拖动对端屏幕到任意本机显示器的空闲边缘，点击其他显示器可切换；切换上方模式可调整本机显示器位置',
        'Drag the paired display to any exposed edge of a local display, or tap a local display to switch. Switch modes above to rearrange local monitors.',
      );
    }
    return label('拖动对端屏幕调整相对位置', 'Drag the other display into position');
  }

  /// Returns localized warning text when the selected cross-screen edge is blocked.
  String _blockedEdgeCopy({
    required bool localMode,
    required String Function(String, String) label,
  }) {
    if (localMode) {
      return label(
        '应用并保留后，当前跨屏边缘将被遮挡，将自动切换到最近的空闲边缘并同步给对端。',
        'If kept, the current cross-screen edge will be covered by another local display and will automatically move to the nearest exposed edge and sync to the peer.',
      );
    }
    return label(
      '当前选中的边缘被另一块本机显示器遮挡，请拖动对端屏幕或选择其他边缘。',
      'The selected edge is covered by another local display. Drag the paired display or choose another edge.',
    );
  }

  /// Renders the four quick edge-selection chips.
  Widget _edgeChoices(
    CollaborationLayout layout,
    List<CollaborationDisplay> displays,
    String Function(String, String) label, {
    required bool locked,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (edge, name) in [
          (CollaborationEdge.left, label('左侧', 'Left')),
          (CollaborationEdge.right, label('右侧', 'Right')),
          (CollaborationEdge.top, label('上方', 'Above')),
          (CollaborationEdge.bottom, label('下方', 'Below')),
        ])
          ChoiceChip(
            label: Text(name),
            selected: layout.edge == edge,
            // Disable edges completely covered by another local monitor.
            onSelected:
                locked ||
                    isCollaborationEdgeBlocked(displays, layout.displayId, edge)
                ? null
                : (_) => onChanged(
                    alignedCollaborationLayout(
                      displays: displays,
                      target: (
                        displayId: layout.displayId,
                        edge: edge,
                        rawOffsetMm: 0,
                      ),
                      options: layout.options,
                      peerDisplay: data.settings.peerDisplay,
                    ),
                  ),
          ),
      ],
    );
  }

  /// Renders the proportional vs. aligned edge-crossing mode chips.
  Widget _edgeMappingChoices(
    CollaborationLayout layout,
    ThemeData theme,
    String Function(String, String) label, {
    required bool locked,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label('跨屏位置映射', 'Edge position mapping'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (mode, name) in [
              (
                CollaborationEdgeMapping.proportional,
                label('按比例映射', 'Proportional'),
              ),
              (
                CollaborationEdgeMapping.aligned,
                label('按绝对位置（超出拦住）', 'Aligned (block outside)'),
              ),
            ])
              ChoiceChip(
                label: Text(name),
                selected: layout.edgeMapping == mode,
                onSelected: locked
                    ? null
                    : (_) => onChanged(layout.withOptions(edgeMapping: mode)),
              ),
          ],
        ),
      ],
    );
  }

  /// Renders the selectable mouse polling-rate chips.
  Widget _pollingRateChoices(
    CollaborationLayout layout,
    ThemeData theme,
    String Function(String, String) label, {
    required bool locked,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label('鼠标回报率', 'Mouse polling rate'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hz in CollaborationLayout.pollingRatePresets)
              ChoiceChip(
                label: Text(label('$hz 赫兹', '$hz Hz')),
                selected: layout.pollingRateHz == hz,
                onSelected: locked
                    ? null
                    : (_) => onChanged(layout.withOptions(pollingRateHz: hz)),
              ),
          ],
        ),
      ],
    );
  }

  /// Renders the clipboard synchronization switch for active sessions.
  Widget _clipboardToggle(
    CollaborationLayout layout,
    ThemeData theme,
    String Function(String, String) label, {
    required bool locked,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label('同步剪贴板', 'Sync clipboard'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label(
                    '会话期间自动同步文本、图片和文件，并支持拖到边缘传文件',
                    'Sync copied text, images, and files during a session, including edge drag-and-drop',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: layout.syncClipboard,
            onChanged: locked
                ? null
                : (enabled) =>
                      onChanged(layout.withOptions(syncClipboard: enabled)),
          ),
        ],
      ),
    );
  }

  /// Renders the edge-crossing and emergency-return shortcut hint banner.
  Widget _shortcutHint(
    ThemeData theme,
    ColorScheme colors,
    String Function(String, String) label,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.keyboard_command_key_rounded,
            size: 16,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label(
                '指针越过选定边缘后，主控设备的键鼠会切到被控设备。Ctrl + Alt + Esc 收回控制。',
                'Move the pointer through the selected edge to switch the controller onto the controlled computer. Ctrl + Alt + Esc takes control back.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
