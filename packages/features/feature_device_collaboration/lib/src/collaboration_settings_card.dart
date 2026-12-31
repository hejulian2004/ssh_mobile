/// Spatial display-arrangement stage card with inline monitor picker and edge dock.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'collaboration_arrangement_bar.dart';
import 'collaboration_edge_exposure.dart';
import 'collaboration_layout.dart';
import 'collaboration_port.dart';
import 'collaboration_studio_theme.dart';
import 'display_arrangement.dart';
import 'local_display_layout.dart';

/// Optional local-display arrangement controls supplied to the stage card.
typedef CollaborationLocalArrangement = ({
  CollaborationArrangementMode mode,
  List<CollaborationDisplay> displays,
  bool busy,
  CollaborationPendingArrangement? pending,
  int remainingSeconds,
  ArrangementBarCallbacks callbacks,
  ValueChanged<List<CollaborationDisplay>> onDisplaysChanged,
});

/// Lock state and toggle handler for the top-left stage lock control.
typedef CollaborationPositionLock = ({
  bool userLocked,
  bool peerOnline,
  bool sessionLocked,
  VoidCallback onToggleLock,
});

/// Inputs rendered by [CollaborationSettingsCard].
typedef CollaborationSettingsCardData = ({
  CollaborationSettings settings,
  CollaborationLayout? layout,
  String peerName,
  bool locked,
  CollaborationLocalArrangement? localArrangement,
  CollaborationPositionLock positionLock,
});

/// Elevated spatial stage card holding the monitor selector, proportional
/// drafting canvas, multi-display mode switch, and quick edge-docking chips.
class CollaborationSettingsCard extends StatelessWidget {
  /// Creates the spatial display arrangement stage card.
  const CollaborationSettingsCard({
    super.key,
    required this.data,
    required this.onChanged,
  });

  /// Current displays, draft layout, peer name, and lock state.
  final CollaborationSettingsCardData data;

  /// Called whenever the user picks a different display or cross-screen edge.
  final ValueChanged<CollaborationLayout> onChanged;

  /// Builds the elevated stage header, drafting mat, and docked edge controls.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = CollaborationStudioTokens.of(context);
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
    final posLock = data.positionLock;
    final peerControlsLocked =
        data.locked ||
        posLock.userLocked ||
        !posLock.peerOnline ||
        localMode ||
        local?.pending != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final fill = constraints.hasBoundedHeight;
        final body = layout == null
            ? Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: tokens.stageMatBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Text(
                    label('选择一块当前连接的显示器。', 'Select a connected display.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            : _stageBody(context, layout, tokens, fillHeight: fill);
        return DecoratedBox(
          decoration: tokens.cardDecoration(),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _stageHeader(
                  context,
                  tokens,
                  label,
                  locked: peerControlsLocked,
                ),
                if (fill) Expanded(child: body) else body,
              ],
            ),
          ),
        );
      },
    );
  }

  /// Renders the stage title, inline display dropdown, and physical dimensions.
  Widget _stageHeader(
    BuildContext context,
    CollaborationStudioTokens tokens,
    String Function(String, String) label, {
    required bool locked,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = data.layout;
    final peerDisplay = data.settings.peerDisplay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.dashboard_customize_outlined,
              size: 17,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label('桌面屏幕排布', 'Desk display layout'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            ),
            if (peerDisplay != null &&
                peerDisplay.widthMm > 0 &&
                peerDisplay.heightMm > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.subtleFill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: Text(
                  '${data.peerName} · ${_formatPhysicalSpec(peerDisplay.widthMm, peerDisplay.heightMm)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.monoStyle(context, fontSize: 11),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: layout?.displayId,
          key: ValueKey(layout?.displayId),
          isExpanded: true,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
          decoration: InputDecoration(
            labelText: label('本机跨屏显示器', 'Local display'),
            isDense: true,
            filled: true,
            fillColor: tokens.subtleFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.cardBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.cardBorder),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.cardBorder),
            ),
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
        ),
      ],
    );
  }

  /// Formats a display with its physical diagonal/mm when reported by EDID.
  String _displayTitle(CollaborationDisplay d) {
    if (d.widthMm > 0 && d.heightMm > 0) {
      return '${d.label} · ${_formatPhysicalSpec(d.widthMm, d.heightMm)}';
    }
    return '${d.label} · ${d.width} × ${d.height}';
  }

  /// Formats millimeter width/height as diagonal inches plus mm dimensions.
  String _formatPhysicalSpec(int widthMm, int heightMm) {
    final diag = math.sqrt(widthMm * widthMm + heightMm * heightMm);
    return '${(diag / 25.4).toStringAsFixed(1)}" ($widthMm × $heightMm mm)';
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

  /// Renders the mode switcher, proportional drafting mat, local apply bar,
  /// and quick edge-docking chips.
  Widget _stageBody(
    BuildContext context,
    CollaborationLayout layout,
    CollaborationStudioTokens tokens, {
    required bool fillHeight,
  }) {
    final theme = Theme.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    /// Picks the localized label for the active locale.
    String label(String chinese, String english) => zh ? chinese : english;
    final local = data.localArrangement;
    final canArrange =
        local != null &&
        data.settings.canArrangeLocalDisplays &&
        data.settings.displays.length > 1;
    final mode = canArrange
        ? local.mode
        : CollaborationArrangementMode.peerEdge;
    final localMode = mode == CollaborationArrangementMode.localDisplays;
    final posLock = data.positionLock;
    final peerControlsLocked =
        data.locked ||
        posLock.userLocked ||
        !posLock.peerOnline ||
        localMode ||
        local?.pending != null;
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
        const SizedBox(height: 14),
        if (fillHeight)
          Expanded(
            child: DisplayArrangement(
              data: (
                layout: layout,
                displays: activeDisplays,
                peerDisplay: data.settings.peerDisplay,
                displayWallpapers: data.settings.displayWallpapers,
                peerWallpaper: data.settings.peerWallpaper,
                mode: mode,
                onLocalDisplaysChanged: onLocalChanged,
                topLeftControl: _lockPill(context, tokens, label),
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
          )
        else
          DisplayArrangement(
            data: (
              layout: layout,
              displays: activeDisplays,
              peerDisplay: data.settings.peerDisplay,
              displayWallpapers: data.settings.displayWallpapers,
              peerWallpaper: data.settings.peerWallpaper,
              mode: mode,
              onLocalDisplaysChanged: onLocalChanged,
              topLeftControl: _lockPill(context, tokens, label),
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
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.dangerAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: tokens.dangerAccent.withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              _blockedEdgeCopy(localMode: localMode, label: label),
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.dangerAccent,
                fontWeight: FontWeight.w500,
              ),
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
        const SizedBox(height: 14),
        Divider(height: 1, color: tokens.cardBorder),
        const SizedBox(height: 12),
        _edgeDockBar(
          context,
          layout,
          activeDisplays,
          locked: peerControlsLocked,
        ),
      ],
    );
  }

  /// Renders the top-left screen-position lock pill inside the drafting mat.
  Widget _lockPill(
    BuildContext context,
    CollaborationStudioTokens tokens,
    String Function(String, String) label,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lock = data.positionLock;
    final (icon, text, accent, interactive) = !lock.peerOnline
        ? (
            Icons.cloud_off_rounded,
            label('对端离线 · 已锁定', 'Peer offline · Locked'),
            tokens.warningAccent,
            false,
          )
        : lock.sessionLocked
        ? (
            Icons.lock_outline_rounded,
            label('会话中已锁定', 'Locked in session'),
            colors.onSurfaceVariant,
            false,
          )
        : lock.userLocked
        ? (
            Icons.lock_rounded,
            label('已锁定位置', 'Position locked'),
            tokens.seamAccent,
            true,
          )
        : (
            Icons.lock_open_rounded,
            label('锁定位置', 'Lock position'),
            colors.onSurfaceVariant,
            true,
          );
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.cardBg.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: lock.userLocked || !lock.peerOnline
              ? accent.withValues(alpha: 0.45)
              : tokens.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.cardShadow,
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: accent),
          const SizedBox(width: 5),
          Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (!interactive) return pill;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('arrangement_lock_toggle'),
        borderRadius: BorderRadius.circular(999),
        onTap: lock.onToggleLock,
        child: pill,
      ),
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

  /// Renders the quick edge-docking row directly beneath the drafting mat.
  Widget _edgeDockBar(
    BuildContext context,
    CollaborationLayout layout,
    List<CollaborationDisplay> displays, {
    required bool locked,
  }) {
    final theme = Theme.of(context);
    final tokens = CollaborationStudioTokens.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          zh ? '快速贴边' : 'Quick dock',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        for (final (edge, name) in [
          (CollaborationEdge.left, zh ? '左侧' : 'Left'),
          (CollaborationEdge.right, zh ? '右侧' : 'Right'),
          (CollaborationEdge.top, zh ? '上方' : 'Above'),
          (CollaborationEdge.bottom, zh ? '下方' : 'Below'),
        ])
          tokens.buildStudioChip(
            context,
            label: name,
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
}
