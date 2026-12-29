// Mode switch and apply/confirm/revert controls for local display arrangement.
import 'package:material_ui/material_ui.dart';

import 'collaboration_port.dart';

/// State and callbacks consumed by [CollaborationArrangementControls].
typedef ArrangementBarData = ({
  CollaborationArrangementMode mode,
  bool busy,
  bool dirty,
  CollaborationPendingArrangement? pending,
  int remainingSeconds,
});

/// Actions triggered by [CollaborationArrangementControls].
typedef ArrangementBarCallbacks = ({
  ValueChanged<CollaborationArrangementMode> onModeChanged,
  VoidCallback onApply,
  VoidCallback onDiscard,
  VoidCallback onConfirm,
  VoidCallback onRevert,
});

/// Mode toggle between peer-edge placement and local OS display arrangement.
class CollaborationArrangementModeBar extends StatelessWidget {
  /// Creates the segmented mode switcher for multi-display hosts.
  const CollaborationArrangementModeBar({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  /// Currently selected editing mode.
  final CollaborationArrangementMode mode;

  /// Invoked when the user switches editing modes, or `null` when disabled.
  final ValueChanged<CollaborationArrangementMode>? onChanged;

  /// Builds the localized segmented mode toggle.
  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    /// Picks Chinese or English copy for the active locale.
    String label(String chinese, String english) => zh ? chinese : english;
    return SegmentedButton<CollaborationArrangementMode>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: CollaborationArrangementMode.peerEdge,
          icon: const Icon(Icons.mouse_outlined, size: 16),
          label: Text(label('调整跨屏位置', 'Cross-screen edge')),
        ),
        ButtonSegment(
          value: CollaborationArrangementMode.localDisplays,
          icon: const Icon(Icons.desktop_windows_outlined, size: 16),
          label: Text(label('调整本机显示器排布', 'Local display layout')),
        ),
      ],
      selected: {mode},
      onSelectionChanged: onChanged == null
          ? null
          : (selection) {
              if (selection.isNotEmpty) onChanged!(selection.first);
            },
    );
  }
}

/// Apply/Discard buttons for draft OS edits and the 15-second confirm banner.
class CollaborationArrangementActionBar extends StatelessWidget {
  /// Creates the local display apply/confirm/revert control strip.
  const CollaborationArrangementActionBar({
    super.key,
    required this.data,
    required this.callbacks,
  });

  /// Current pending/draft state and remaining countdown seconds.
  final ArrangementBarData data;

  /// Action callbacks wired to the collaboration route.
  final ArrangementBarCallbacks callbacks;

  /// Renders either the confirmation countdown banner or Apply/Discard actions.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    /// Picks Chinese or English copy for the active locale.
    String label(String chinese, String english) => zh ? chinese : english;
    final pending = data.pending;
    if (pending != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.secondaryContainer.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              pending.layoutChanged
                  ? label(
                      '已应用显示器排布，请在 ${data.remainingSeconds} 秒内确认保留（保留后将同步调整跨屏边缘）',
                      'Display layout applied. Keep changes within ${data.remainingSeconds}s (updates cross-screen edge on confirm).',
                    )
                  : label(
                      '已应用显示器排布，请在 ${data.remainingSeconds} 秒内确认保留',
                      'Display layout applied. Keep changes within ${data.remainingSeconds}s.',
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSecondaryContainer,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: data.busy ? null : callbacks.onRevert,
                  child: Text(label('还原', 'Revert')),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: data.busy ? null : callbacks.onConfirm,
                  child: Text(
                    label(
                      '保留更改 (${data.remainingSeconds}s)',
                      'Keep changes (${data.remainingSeconds}s)',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (data.mode != CollaborationArrangementMode.localDisplays) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: data.busy || !data.dirty ? null : callbacks.onApply,
          icon: const Icon(Icons.display_settings_outlined, size: 18),
          label: Text(label('应用显示器排布', 'Apply display layout')),
        ),
        if (data.dirty)
          OutlinedButton(
            onPressed: data.busy ? null : callbacks.onDiscard,
            child: Text(label('放弃更改', 'Discard')),
          ),
      ],
    );
  }
}
