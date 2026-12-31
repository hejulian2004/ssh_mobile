// Input tuning controls card: edge mapping, polling rate, clipboard, and shortcut keycaps.
import 'package:material_ui/material_ui.dart';

import 'collaboration_layout.dart';
import 'collaboration_studio_theme.dart';

/// Input tuning and shortcut recovery panel paired with the display stage.
class CollaborationControlsPanel extends StatelessWidget {
  /// Creates the grouped input tuning card for [layout].
  const CollaborationControlsPanel({
    super.key,
    required this.layout,
    required this.locked,
    required this.onChanged,
  });

  /// Active draft layout being edited, or `null` when no display is selected.
  final CollaborationLayout? layout;

  /// Whether session activity or local display editing locks peer controls.
  final bool locked;

  /// Invoked when the user updates edge mapping, polling rate, or clipboard sync.
  final ValueChanged<CollaborationLayout> onChanged;

  /// Builds the elevated tuning card and tactile shortcut keycap strip.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = CollaborationStudioTokens.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    /// Picks localized copy for the active locale.
    String label(String chinese, String english) => zh ? chinese : english;
    final current = layout;
    return DecoratedBox(
      decoration: tokens.cardDecoration(),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader(theme, colors, tokens, label),
            if (current != null) ...[
              const SizedBox(height: 16),
              _edgeMappingSection(context, current, tokens),
              const SizedBox(height: 16),
              _pollingRateSection(context, current, tokens),
              const SizedBox(height: 16),
              Divider(height: 1, color: tokens.cardBorder),
              const SizedBox(height: 12),
              _clipboardRow(context, current, tokens),
            ],
            const SizedBox(height: 16),
            _shortcutBanner(context, tokens, label),
          ],
        ),
      ),
    );
  }

  /// Renders the panel title and an optional live-lock indicator pill.
  Widget _panelHeader(
    ThemeData theme,
    ColorScheme colors,
    CollaborationStudioTokens tokens,
    String Function(String, String) label,
  ) {
    return Row(
      children: [
        Icon(Icons.tune_rounded, size: 17, color: colors.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label('跨屏与输入', 'Crossing & input'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
            ),
          ),
        ),
        if (locked)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: tokens.subtleFill,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tokens.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 11,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  label('会话中已锁定', 'Locked'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Renders proportional vs. physical-aligned edge-crossing mode chips.
  Widget _edgeMappingSection(
    BuildContext context,
    CollaborationLayout current,
    CollaborationStudioTokens tokens,
  ) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          zh ? '跨屏位置映射' : 'Edge position mapping',
          style: _sectionLabelStyle(context),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (mode, name) in [
              (
                CollaborationEdgeMapping.proportional,
                zh ? '按比例映射' : 'Proportional',
              ),
              (
                CollaborationEdgeMapping.aligned,
                zh ? '按绝对位置（超出拦住）' : 'Aligned (block outside)',
              ),
            ])
              tokens.buildStudioChip(
                context,
                label: name,
                selected: current.edgeMapping == mode,
                onSelected: locked
                    ? null
                    : (_) => onChanged(current.withOptions(edgeMapping: mode)),
              ),
          ],
        ),
      ],
    );
  }

  /// Renders the selectable mouse polling-rate chips in tabular numerals.
  Widget _pollingRateSection(
    BuildContext context,
    CollaborationLayout current,
    CollaborationStudioTokens tokens,
  ) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          zh ? '鼠标回报率' : 'Mouse polling rate',
          style: _sectionLabelStyle(context),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hz in CollaborationLayout.pollingRatePresets)
              tokens.buildStudioChip(
                context,
                label: zh ? '$hz 赫兹' : '$hz Hz',
                selected: current.pollingRateHz == hz,
                onSelected: locked
                    ? null
                    : (_) => onChanged(current.withOptions(pollingRateHz: hz)),
              ),
          ],
        ),
      ],
    );
  }

  /// Renders the clipboard synchronization switch row.
  Widget _clipboardRow(
    BuildContext context,
    CollaborationLayout current,
    CollaborationStudioTokens tokens,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: tokens.subtleFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.cardBorder),
          ),
          child: Icon(
            Icons.content_paste_go_rounded,
            size: 17,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                zh ? '同步剪贴板' : 'Sync clipboard',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                zh
                    ? '会话期间自动同步文本、图片和文件，并支持拖到边缘传文件'
                    : 'Sync copied text, images, and files during a session, including edge drag-and-drop',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Switch.adaptive(
          value: current.syncClipboard,
          onChanged: locked
              ? null
              : (enabled) =>
                    onChanged(current.withOptions(syncClipboard: enabled)),
        ),
      ],
    );
  }

  /// Renders the shortcut guidance footer with miniature tactile keycaps.
  Widget _shortcutBanner(
    BuildContext context,
    CollaborationStudioTokens tokens,
    String Function(String, String) label,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.subtleFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _keycap(context, 'Ctrl', tokens),
              _keycapPlus(colors),
              _keycap(context, 'Alt', tokens),
              _keycapPlus(colors),
              _keycap(context, 'Esc', tokens),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label('紧急收回控制', 'Take control back'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            label(
              '指针越过选定边缘后，主控设备的键鼠会切到被控设备。Ctrl + Alt + Esc 收回控制。',
              'Move the pointer through the selected edge to switch the controller onto the controlled computer. Ctrl + Alt + Esc takes control back.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  /// Renders one miniature sculpted keyboard keycap.
  Widget _keycap(
    BuildContext context,
    String text,
    CollaborationStudioTokens tokens,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.keycapBg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: tokens.keycapBorder),
        boxShadow: [
          BoxShadow(
            color: tokens.cardShadow,
            blurRadius: 1,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Text(
        text,
        style: tokens.monoStyle(
          context,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  /// Renders a subtle plus separator between keycaps.
  Widget _keycapPlus(ColorScheme colors) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Text(
      '+',
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: colors.onSurfaceVariant,
      ),
    ),
  );

  /// Shared muted eyebrow typography for control groups.
  TextStyle? _sectionLabelStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    );
  }
}
