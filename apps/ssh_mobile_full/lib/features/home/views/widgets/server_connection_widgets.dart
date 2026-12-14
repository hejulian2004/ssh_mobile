part of '../home_screen.dart';

// --- Top-Level Library-Private Formatting & Color Helpers ---

Color _panelColor(BuildContext context) {
  return Theme.of(context).colorScheme.surface;
}

Color _panelBorderColor(BuildContext context) {
  return Theme.of(context).colorScheme.outlineVariant;
}

Color _panelTextColor(BuildContext context) {
  return Theme.of(context).colorScheme.onSurface;
}

Color _panelMutedTextColor(BuildContext context) {
  return Theme.of(context).colorScheme.onSurfaceVariant;
}

IconData _getStatusIcon(ConnectionConfig conn, SshConnectionState? state) {
  if (state != null) {
    if (state == SshConnectionState.connected) return Icons.link;
    if (state == SshConnectionState.connecting) return Icons.sync;
    return Icons.link_off;
  }
  return Icons.dns_outlined;
}

Color _healthColor(BuildContext context, monitoring.ServerHealthLevel level) {
  final status = AppStatusColors.of(context);
  return switch (level) {
    monitoring.ServerHealthLevel.healthy => status.success,
    monitoring.ServerHealthLevel.warning => status.warning,
    monitoring.ServerHealthLevel.critical => status.error,
    monitoring.ServerHealthLevel.unknown => status.neutral,
  };
}

IconData _healthIcon(monitoring.ServerHealthLevel level) {
  return switch (level) {
    monitoring.ServerHealthLevel.healthy => Icons.verified_rounded,
    monitoring.ServerHealthLevel.warning => Icons.warning_amber_rounded,
    monitoring.ServerHealthLevel.critical => Icons.error_rounded,
    monitoring.ServerHealthLevel.unknown => Icons.help_outline_rounded,
  };
}

String _healthLabel(AppStrings strings, monitoring.ServerHealthLevel level) {
  final en = strings.language == AppLanguage.en;
  return switch (level) {
    monitoring.ServerHealthLevel.healthy => en ? 'Healthy' : '正常',
    monitoring.ServerHealthLevel.warning => en ? 'Warning' : '警告',
    monitoring.ServerHealthLevel.critical => en ? 'Critical' : '危险',
    monitoring.ServerHealthLevel.unknown => strings.noMonitoringData,
  };
}

// --- Extracted Sub-widgets ---

class _ServerEmptyState extends StatelessWidget {
  final AppStrings strings;

  const _ServerEmptyState({required this.strings});

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.terminal_rounded,
      title: strings.noConnections,
      message: strings.addHint,
      action: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
        onPressed: () => Navigator.pushNamed(
          context,
          '/add',
          arguments: context.read<ConnectionViewModel>(),
        ),
        icon: const Icon(Icons.add_rounded),
        label: Text(strings.addConnection),
      ),
    );
  }
}

class _ServerSelectionBar extends StatelessWidget {
  final AppStrings strings;
  final Set<String> selectedServerIds;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  const _ServerSelectionBar({
    required this.strings,
    required this.selectedServerIds,
    required this.onCancel,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final count = selectedServerIds.length;
    return SafeArea(
      bottom: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: Row(
          children: [
            Text(
              strings.selectedServers(count),
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.close, size: 18),
              label: Text(strings.cancel),
              onPressed: onCancel,
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(strings.delete),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
                disabledBackgroundColor: colorScheme.error.withValues(
                  alpha: 0.12,
                ),
                disabledForegroundColor: colorScheme.error.withValues(
                  alpha: 0.38,
                ),
              ),
              onPressed: count > 0 ? onDelete : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerConnectionCard extends StatefulWidget {
  final ({
    ConnectionConfig conn,
    SshConnectionOverview sessionSummary,
    AppStrings strings,
  })
  server;
  final ({int connIndex, bool reorderable, bool windowsExpanded, bool isGrid})
  layout;
  final ({
    bool isSelected,
    bool serverSelectionMode,
    ValueChanged<bool?>? onSelectedChanged,
  })
  selection;
  final ({
    VoidCallback onTap,
    VoidCallback onLongPress,
    VoidCallback onOpenNewTerminal,
    VoidCallback onToggleConnectionWindows,
    ValueChanged<String> onAction,
  })
  actions;
  const _ServerConnectionCard({
    required this.server,
    required this.layout,
    required this.selection,
    required this.actions,
  });

  @override
  State<_ServerConnectionCard> createState() => _ServerConnectionCardState();
}

final class _ConnectionCardFrame {
  const _ConnectionCardFrame({
    required this.margin,
    required this.padding,
    required this.background,
    required this.border,
  });

  final EdgeInsets margin;
  final EdgeInsets padding;
  final Color background;
  final Color border;
}

final class _ConnectionCardMetrics {
  const _ConnectionCardMetrics({
    required this.scale,
    required this.sessionCount,
    required this.mutedTextColor,
    required this.success,
  });

  final double scale;
  final int sessionCount;
  final Color mutedTextColor;
  final Color success;
}

class _ServerConnectionCardState extends State<_ServerConnectionCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final scale = mobileUiScaleOf(context);
    final sessionCount = widget.server.sessionSummary.count;
    final metrics = _ConnectionCardMetrics(
      scale: scale,
      sessionCount: sessionCount,
      mutedTextColor: _panelMutedTextColor(context),
      success: Theme.of(context).colorScheme.secondary,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: TactileFeedback(
        onTap: widget.actions.onTap,
        onLongPress: widget.actions.onLongPress,
        child: _wrapConnectionCard(
          _connectionCardFrame(scale),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildConnectionCardHeader(scale),
              if (widget.layout.isGrid)
                ..._buildGridConnectionDetails(metrics)
              else if (_compactMobileConnectionCard(context))
                ..._buildCompactConnectionDetails(metrics)
              else
                ..._buildRegularConnectionDetails(metrics),
              if (_connectionWindowsExpanded(sessionCount))
                ..._buildEmbeddedConnectionWindows(),
            ],
          ),
        ),
      ),
    );
  }

  bool _compactMobileConnectionCard(BuildContext context) =>
      !widget.layout.isGrid && WindowSizeClass.of(context).isCompact;

  bool _connectionWindowsExpanded(int sessionCount) =>
      widget.layout.windowsExpanded &&
      !widget.layout.isGrid &&
      sessionCount > 0;

  _ConnectionCardFrame _connectionCardFrame(double scale) {
    final isActive = widget.server.sessionSummary.hasConnected;
    final colorScheme = Theme.of(context).colorScheme;
    final success = colorScheme.secondary;
    final cardColor = _panelColor(context);
    final borderColor = isActive
        ? success.withValues(alpha: 0.42)
        : _panelBorderColor(context);
    final cardBgColor = widget.selection.isSelected
        ? colorScheme.primary.withValues(alpha: 0.12)
        : cardColor;
    final activeBorderColor = widget.selection.isSelected
        ? colorScheme.primary.withValues(alpha: 0.54)
        : borderColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final extColors = Theme.of(context).extension<ExtendedColors>();
    final compactMobileCard = _compactMobileConnectionCard(context);
    final boxBorderColor = _isHovered
        ? (extColors?.cardHoverBorder ??
              colorScheme.primary.withValues(alpha: 0.34))
        : activeBorderColor;
    final boxBgColor = _isHovered
        ? Color.alphaBlend(
            colorScheme.primary.withValues(alpha: isDark ? 0.06 : 0.035),
            cardBgColor,
          )
        : cardBgColor;
    final cardMargin = EdgeInsets.only(
      bottom: widget.layout.isGrid ? 0 : (6 * scale),
    );
    final cardPadding = EdgeInsets.all(
      widget.layout.isGrid ? 10 * scale : (compactMobileCard ? 8 : 14) * scale,
    );
    return _ConnectionCardFrame(
      margin: cardMargin,
      padding: cardPadding,
      background: boxBgColor,
      border: boxBorderColor,
    );
  }

  Widget _wrapConnectionCard(_ConnectionCardFrame frame, Widget child) {
    if (appUiStyleOf(context) != AppUiStyle.redesigned) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        margin: frame.margin,
        padding: frame.padding,
        decoration: BoxDecoration(
          color: frame.background,
          borderRadius: BorderRadius.circular(
            widget.layout.isGrid ? AppTheme.radiusMedium : AppTheme.radiusSmall,
          ),
          border: Border.all(color: frame.border, width: 1),
        ),
        child: child,
      );
    }
    return Padding(
      padding: frame.margin,
      child: AppCard(
        variant: AppCardVariant.tile,
        selected: widget.selection.isSelected,
        padding: frame.padding,
        child: child,
      ),
    );
  }

  Widget _buildConnectionCardHeader(double scale) {
    final isActive = widget.server.sessionSummary.hasConnected;
    final latestState = widget.server.sessionSummary.latestState;
    final colorScheme = Theme.of(context).colorScheme;
    final primary = colorScheme.primary;
    final success = colorScheme.secondary;
    final textColor = _panelTextColor(context);
    final mutedTextColor = _panelMutedTextColor(context);
    final compactMobileCard = _compactMobileConnectionCard(context);
    return Row(
      children: [
        if (!widget.selection.serverSelectionMode && widget.layout.reorderable)
          Padding(
            padding: EdgeInsets.only(right: 4 * scale),
            child: Tooltip(
              message: widget.server.strings.reorderServer,
              child: ReorderableDragStartListener(
                index: widget.layout.connIndex,
                child: SizedBox.square(
                  key: ValueKey('server-drag-handle-${widget.server.conn.id}'),
                  dimension: 48,
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 20 * scale,
                    color: mutedTextColor.withValues(alpha: 0.58),
                  ),
                ),
              ),
            ),
          ),
        if (widget.selection.serverSelectionMode)
          Checkbox(
            value: widget.selection.isSelected,
            onChanged: widget.selection.onSelectedChanged,
          ),
        Container(
          width: 36 * scale,
          height: 36 * scale,
          decoration: BoxDecoration(
            color: isActive
                ? success.withValues(alpha: 0.15)
                : primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          ),
          child: Icon(
            _getStatusIcon(widget.server.conn, latestState),
            color: isActive ? success : primary,
            size: 20 * scale,
          ),
        ),
        SizedBox(width: 12 * scale),
        Expanded(
          child: compactMobileCard
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverflowScrollText(
                      widget.server.conn.name,
                      selectable: false,
                      maxLines: 1,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 2 * scale),
                    Text(
                      '${widget.server.conn.username}@${widget.server.conn.host}:${widget.server.conn.port}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTextSize.metadata,
                        color: mutedTextColor,
                      ),
                    ),
                  ],
                )
              : OverflowScrollText(
                  widget.server.conn.name,
                  selectable: false,
                  maxLines: 1,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
        if (!widget.selection.serverSelectionMode)
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert,
              color: mutedTextColor,
              size: 20 * scale,
            ),
            onSelected: widget.actions.onAction,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit, size: 18 * scale),
                    SizedBox(width: 8 * scale),
                    Text(widget.server.strings.edit),
                  ],
                ),
              ),
              if (MacosFinderService.isSupportedPlatform)
                PopupMenuItem(
                  value: 'finder',
                  child: Row(
                    children: [
                      Icon(Icons.folder_shared_outlined, size: 18 * scale),
                      SizedBox(width: 8 * scale),
                      Text(MacosFinderPage.menuTitle(widget.server.strings)),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete,
                      size: 18 * scale,
                      color: colorScheme.error,
                    ),
                    SizedBox(width: 8 * scale),
                    Text(
                      widget.server.strings.delete,
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }

  List<Widget> _buildGridConnectionDetails(_ConnectionCardMetrics metrics) {
    final scale = metrics.scale;
    final sessionCount = metrics.sessionCount;
    final mutedTextColor = metrics.mutedTextColor;
    final success = metrics.success;
    final colorScheme = Theme.of(context).colorScheme;
    return [
      SizedBox(height: 8 * scale),
      Row(
        children: [
          Icon(
            Icons.dns_outlined,
            size: 13 * scale,
            color: mutedTextColor.withValues(alpha: 0.72),
          ),
          SizedBox(width: 5 * scale),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                '${widget.server.conn.username}@${widget.server.conn.host}:${widget.server.conn.port}',
                style: TextStyle(
                  fontSize: AppTextSize.bodyMedium,
                  color: mutedTextColor,
                ),
              ),
            ),
          ),
          if (sessionCount > 0) ...[
            SizedBox(width: 8 * scale),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: 6 * scale,
                vertical: 2 * scale,
              ),
              decoration: BoxDecoration(
                color: success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
              child: Text(
                widget.server.strings.language == AppLanguage.en
                    ? '$sessionCount window${sessionCount == 1 ? "" : "s"}'
                    : '$sessionCount 个窗口',
                style: TextStyle(
                  color: success,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
      SizedBox(height: 6 * scale),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child:
            Selector<
              monitoring.MonitoringService?,
              monitoring.ServerHealthSnapshot?
            >(
              selector: (_, monitor) =>
                  monitor?.healthFor(widget.server.conn.id),
              builder: (context, health, _) => health == null
                  ? const SizedBox.shrink()
                  : _buildHealthChip(context, health, widget.server.strings),
            ),
      ),
      SizedBox(height: 12 * scale),
      Divider(height: 1, color: colorScheme.outlineVariant),
      SizedBox(height: 8 * scale),
      Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.standard,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            tooltip: widget.server.strings.newWindow,
            icon: Icon(Icons.add_to_photos_outlined, size: 16 * scale),
            onPressed: widget.actions.onOpenNewTerminal,
          ),
          if (sessionCount > 0) ...[
            const SizedBox(width: 4),
            IconButton(
              visualDensity: VisualDensity.standard,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: widget.server.strings.windows,
              icon: Icon(Icons.terminal_outlined, size: 16 * scale),
              onPressed: () => Navigator.pushNamed(
                context,
                '/terminal-windows',
                arguments: widget.server.conn.id,
              ),
            ),
          ],
          const Spacer(),
        ],
      ),
    ];
  }

  List<Widget> _buildCompactConnectionDetails(_ConnectionCardMetrics metrics) {
    final scale = metrics.scale;
    final sessionCount = metrics.sessionCount;
    return [
      SizedBox(height: 2 * scale),
      Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (sessionCount > 0) ...[
                  Flexible(
                    child: TextButton.icon(
                      onPressed: widget.actions.onToggleConnectionWindows,
                      icon: Icon(
                        widget.layout.windowsExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16 * scale,
                      ),
                      label: Text(
                        widget.server.strings.language == AppLanguage.en
                            ? 'Window List · $sessionCount'
                            : '窗口列表 · $sessionCount',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8 * scale,
                          vertical: 4 * scale,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 8 * scale),
                ],
                Flexible(
                  child: TextButton.icon(
                    onPressed: widget.actions.onOpenNewTerminal,
                    icon: Icon(Icons.add_to_photos_outlined, size: 16 * scale),
                    label: Text(
                      widget.server.strings.newWindow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8 * scale,
                        vertical: 4 * scale,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildRegularConnectionDetails(_ConnectionCardMetrics metrics) {
    final scale = metrics.scale;
    final sessionCount = metrics.sessionCount;
    final mutedTextColor = metrics.mutedTextColor;
    final success = metrics.success;
    return [
      SizedBox(height: 8 * scale),
      Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  Icons.dns_outlined,
                  size: 13 * scale,
                  color: mutedTextColor.withValues(alpha: 0.72),
                ),
                SizedBox(width: 5 * scale),
                Flexible(
                  child: Text(
                    '${widget.server.conn.username}@${widget.server.conn.host}:${widget.server.conn.port}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTextSize.bodyMedium,
                      color: mutedTextColor,
                    ),
                  ),
                ),
                Selector<
                  monitoring.MonitoringService?,
                  monitoring.ServerHealthSnapshot?
                >(
                  selector: (_, monitor) =>
                      monitor?.healthFor(widget.server.conn.id),
                  builder: (context, health, _) => health == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: EdgeInsets.only(left: 8 * scale),
                          child: _buildHealthChip(
                            context,
                            health,
                            widget.server.strings,
                          ),
                        ),
                ),
                if (sessionCount > 0) ...[
                  Padding(
                    padding: EdgeInsets.only(left: 8 * scale),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6 * scale,
                        vertical: 2 * scale,
                      ),
                      decoration: BoxDecoration(
                        color: success.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                      ),
                      child: Text(
                        widget.server.strings.language == AppLanguage.en
                            ? '$sessionCount window${sessionCount == 1 ? "" : "s"}'
                            : '$sessionCount 个窗口',
                        style: TextStyle(
                          color: success,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!widget.selection.serverSelectionMode) ...[
            SizedBox(width: 12 * scale),
            if (sessionCount > 0) ...[
              TextButton.icon(
                onPressed: widget.actions.onToggleConnectionWindows,
                icon: Icon(
                  widget.layout.windowsExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 16 * scale,
                ),
                label: Text(
                  widget.server.strings.language == AppLanguage.en
                      ? 'Window List · $sessionCount'
                      : '窗口列表 · $sessionCount',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.symmetric(
                    horizontal: 8 * scale,
                    vertical: 4 * scale,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              SizedBox(width: 8 * scale),
            ],
            TextButton.icon(
              onPressed: widget.actions.onOpenNewTerminal,
              icon: Icon(Icons.add_to_photos_outlined, size: 16 * scale),
              label: Text(
                widget.server.strings.newWindow,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: TextButton.styleFrom(
                padding: EdgeInsets.symmetric(
                  horizontal: 8 * scale,
                  vertical: 4 * scale,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ],
      ),
    ];
  }

  List<Widget> _buildEmbeddedConnectionWindows() {
    final scale = mobileUiScaleOf(context);
    final colorScheme = Theme.of(context).colorScheme;
    return [
      SizedBox(height: 8 * scale),
      Divider(height: 1, color: colorScheme.outlineVariant),
      TerminalWindowsPage(
        key: PageStorageKey<String>('server-windows-${widget.server.conn.id}'),
        connectionId: widget.server.conn.id,
        showHeader: false,
        embedded: true,
      ),
    ];
  }

  Widget _buildHealthChip(
    BuildContext context,
    monitoring.ServerHealthSnapshot health,
    AppStrings strings,
  ) {
    final color = _healthColor(context, health.level);
    final label = _healthLabel(strings, health.level);
    final detail = health.details.isEmpty ? label : health.details.join(' / ');
    final text = health.level == monitoring.ServerHealthLevel.unknown
        ? label
        : '${strings.language == AppLanguage.en ? 'Health' : '健康'} ${health.score} · $detail';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_healthIcon(health.level), size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
