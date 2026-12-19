/// Display selector, proportional screen diagram, and shortcut controls card.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_port.dart';
import 'display_arrangement.dart';

/// Inputs rendered by [CollaborationSettingsCard].
typedef CollaborationSettingsCardData = ({
  CollaborationSettings settings,
  CollaborationLayout? layout,
  String peerName,
  bool locked,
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
            _displayField(label),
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
  Widget _displayField(String Function(String, String) label) {
    final layout = data.layout;
    return DropdownButtonFormField<String>(
      initialValue: layout?.displayId,
      key: ValueKey(layout?.displayId),
      decoration: InputDecoration(
        labelText: label('本机跨屏显示器', 'Local display'),
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final display in data.settings.displays)
          DropdownMenuItem(
            value: display.id,
            child: Text(_displayTitle(display)),
          ),
      ],
      onChanged: data.locked
          ? null
          : (id) {
              if (id == null) return;
              onChanged(_replacedDisplay(layout, id));
            },
    );
  }

  /// Formats a display with its physical diagonal/mm when reported by EDID.
  String _displayTitle(CollaborationDisplay display) {
    if (display.widthMm > 0 && display.heightMm > 0) {
      final diagMm = math.sqrt(
        display.widthMm * display.widthMm + display.heightMm * display.heightMm,
      );
      final inches = (diagMm / 25.4).toStringAsFixed(1);
      return '${display.label} · $inches" (${display.widthMm} × ${display.heightMm} mm)';
    }
    return '${display.label} · ${display.width} × ${display.height}';
  }

  /// Builds a layout with [id] while preserving existing edge, shortcut, and
  /// clipboard sync choices.
  CollaborationLayout _replacedDisplay(CollaborationLayout? layout, String id) {
    return CollaborationLayout(
      displayId: id,
      edge: layout?.edge ?? CollaborationEdge.right,
      span: layout?.span ?? CollaborationLayout.defaultSpan,
      options: layout?.options ?? CollaborationLayout.defaultOptions,
    );
  }

  /// Renders the proportional drag diagram, edge chips, shortcut chips, and
  /// clipboard sync toggle.
  Widget _layoutEditor(
    CollaborationLayout layout,
    ThemeData theme,
    String Function(String, String) label,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        DisplayArrangement(
          data: (layout: layout, displays: data.settings.displays),
          labels: DisplayArrangementLabels(
            localName: label('本机', 'This computer'),
            peerName: data.peerName,
            hint: label('拖动对端屏幕调整相对位置', 'Drag the other display into position'),
          ),
          onChanged: data.locked ? null : onChanged,
        ),
        const SizedBox(height: 12),
        _edgeChoices(layout, label),
        const SizedBox(height: 12),
        _edgeMappingChoices(layout, theme, label),
        const SizedBox(height: 12),
        _pollingRateChoices(layout, theme, label),
        const SizedBox(height: 8),
        _clipboardToggle(layout, theme, label),
      ],
    );
  }

  /// Renders the four quick edge-selection chips.
  Widget _edgeChoices(
    CollaborationLayout layout,
    String Function(String, String) label,
  ) {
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
            onSelected: data.locked
                ? null
                : (_) => onChanged(
                    CollaborationLayout(
                      displayId: layout.displayId,
                      edge: edge,
                      options: layout.options,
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
    String Function(String, String) label,
  ) {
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
                onSelected: data.locked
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
    String Function(String, String) label,
  ) {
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
                onSelected: data.locked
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
    String Function(String, String) label,
  ) {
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
            onChanged: data.locked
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
