// System Admin Monitor 的健康评分和磁盘用量展示。

part of 'system_admin_screen.dart';

/// A compact, data-first overview for the monitor's initial viewport. Keeping
/// health and storage in one panel avoids two large cards before the charts.
class _MonitorOverviewPanel extends StatelessWidget {
  final AppStrings strings;
  final List<ConnectionConfig> connections;
  final PerformanceMonitorViewModel monitor;
  final bool diskExpanded;
  final VoidCallback onDiskToggle;

  const _MonitorOverviewPanel({
    required this.strings,
    required this.connections,
    required this.monitor,
    required this.diskExpanded,
    required this.onDiskToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final alertsById = {
      for (final alert in monitor.alerts.take(20)) alert.connectionId: alert,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIconBadge(
                  icon: Icons.health_and_safety_outlined,
                  size: 32,
                  iconSize: 17,
                  color: colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _monitorText(strings, 'Live overview', '运行概览'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onDiskToggle,
                  icon: Icon(
                    diskExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                  ),
                  label: Text(_monitorText(strings, 'Storage', '存储')),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < connections.length; i++)
                  _HealthBadge(
                    strings: strings,
                    connection: connections[i],
                    seriesColor: monitorSeriesColor(i),
                    health: monitor.healthFor(connections[i].id),
                    alert: alertsById[connections[i].id],
                  ),
              ],
            ),
            if (diskExpanded) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: colors.outlineVariant),
              ),
              for (var i = 0; i < connections.length; i++)
                _DiskUsageServerBlock(
                  connection: connections[i],
                  color: monitorSeriesColor(i),
                  disks: monitor.diskUsageFor(connections[i].id),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DiskUsageServerBlock extends StatelessWidget {
  final ConnectionConfig connection;
  final Color color;
  final List<DiskUsageSnapshot> disks;

  const _DiskUsageServerBlock({
    required this.connection,
    required this.color,
    required this.disks,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LegendLabel(color: color, text: connection.name),
          const SizedBox(height: 6),
          if (disks.isEmpty)
            Text('-', style: TextStyle(color: colorScheme.onSurfaceVariant))
          else
            for (final disk in disks.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 82,
                      child: OverflowScrollText(
                        disk.mount,
                        selectable: false,
                        maxLines: 1,
                        style: const TextStyle(fontSize: AppTextSize.metadata),
                      ),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: disk.usedPercent / 100,
                        color: color,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${disk.usedPercent.toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _HealthBadge extends StatelessWidget {
  final AppStrings strings;
  final ConnectionConfig connection;
  final ServerHealthSnapshot health;
  final MonitorAlert? alert;
  final Color seriesColor;

  const _HealthBadge({
    required this.strings,
    required this.connection,
    required this.health,
    required this.seriesColor,
    this.alert,
  });

  @override
  Widget build(BuildContext context) {
    final color = _healthColor(context, health.level);
    final status = _healthLabel(strings, health.level);
    final detail =
        alert?.message ??
        (health.details.isEmpty ? null : health.details.join(' / '));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 4,
                child: Container(color: seriesColor),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 4),
                    Icon(_healthIcon(health.level), color: color, size: 17),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OverflowScrollText(
                            '${connection.name} · ${health.score} · $status',
                            selectable: false,
                            maxLines: 1,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          if (detail != null)
                            OverflowScrollText(
                              detail,
                              selectable: false,
                              maxLines: 1,
                              style: TextStyle(
                                color: color,
                                fontSize: AppTextSize.caption,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Explains the next explicit action without initiating a connection.
class _MonitorResponsiveEmptyState extends StatelessWidget {
  const _MonitorResponsiveEmptyState({
    required this.strings,
    this.selected = 0,
    this.message,
  });
  final SystemAdminStrings strings;
  final int selected;
  final String? message;

  /// Distinguish an idle selection from a running monitor with no target.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = selected > 0;
    final title =
        message ??
        (ready
            ? _monitorText(
                strings,
                selected == 1
                    ? '1 server selected'
                    : '$selected servers selected',
                '已选 $selected 台服务器',
              )
            : _monitorText(strings, 'Select servers to monitor', '选择要监控的服务器'));
    final hint = ready
        ? _monitorText(
            strings,
            'Start monitoring to see live resource usage.',
            '点击「开始」查看 CPU、内存、磁盘和网络趋势。',
          )
        : _monitorText(
            strings,
            'Choose one or more servers, then start monitoring.',
            '可多选服务器进行对比，点击「开始」后才会采样。',
          );
    return LayoutBuilder(
      builder: (context, bounds) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bounds.maxHeight >= 210) ...[
                  ExcludeSemantics(
                    child: CustomPaint(
                      size: const Size(224, 80),
                      painter: _MonitorPulse(theme.colorScheme.primary),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (message == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.55,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Decorative pulse with no axis or values, separate from sampled metrics.
class _MonitorPulse extends CustomPainter {
  const _MonitorPulse(this.color);
  final Color color;

  /// Fade both ends of the trace into the page background.
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final faint = color.withValues(alpha: 0);
    final trace = Path()
      ..moveTo(0, 46)
      ..lineTo(63, 46)
      ..lineTo(76, 35)
      ..lineTo(89, 51)
      ..lineTo(105, 9)
      ..lineTo(122, 70)
      ..lineTo(137, 34)
      ..lineTo(148, 46)
      ..lineTo(224, 46);
    canvas.drawOval(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: .12), faint],
        ).createShader(bounds),
    );
    canvas.drawPath(
      trace,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          colors: [faint, color, color, faint],
        ).createShader(bounds),
    );
    canvas.drawCircle(const Offset(169, 46), 4, Paint()..color = color);
  }

  /// Only a theme change affects the idle illustration.
  @override
  bool shouldRepaint(_MonitorPulse oldDelegate) => oldDelegate.color != color;
}
