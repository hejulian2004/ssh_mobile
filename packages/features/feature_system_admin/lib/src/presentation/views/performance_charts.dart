// System Admin Monitor 的性能曲线和样本图表组件。

part of 'system_admin_screen.dart';

class _MetricChart extends StatelessWidget {
  static const int _maxChartPointsPerSeries = 140;

  final String metricKey;
  final String title;
  final String unit;
  final List<ConnectionConfig> connections;
  final Map<String, List<PerformanceSample>> samplesByConnection;
  final double Function(PerformanceSample sample) valueFor;
  final String Function(PerformanceSample sample) latestTextFor;
  final double chartHeight;
  final double? maxY;
  final bool expanded;
  final VoidCallback onToggle;

  const _MetricChart({
    required this.metricKey,
    required this.title,
    required this.unit,
    required this.connections,
    required this.samplesByConnection,
    required this.chartHeight,
    required this.valueFor,
    required this.latestTextFor,
    required this.expanded,
    required this.onToggle,
    this.maxY,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final latest = !expanded && connections.length == 1
        ? samplesByConnection[connections.first.id]?.lastOrNull
        : null;
    Widget? expandedContent;
    if (expanded) {
      final start = _oldestVisibleSampleTime();
      final series = <LineChartBarData>[];
      final latestLabels = <Widget>[];
      var dynamicMax = 1.0;
      var maxX = 10.0;

      for (var i = 0; i < connections.length; i++) {
        final connection = connections[i];
        final rawSamples =
            samplesByConnection[connection.id] ?? const <PerformanceSample>[];
        final cachedSeries = _MetricChartSeriesCache.getOrCreate(
          _ChartSeriesRequest(
            connectionId: connection.id,
            metricKey: metricKey,
            visibleSamples: rawSamples,
            startTime: start,
          ),
          _ChartSeriesFormat(valueFor: valueFor, latestTextFor: latestTextFor),
        );
        if (cachedSeries.spots.isEmpty) continue;
        final color = _serverColor(i);
        if (cachedSeries.dynamicMax > dynamicMax) {
          dynamicMax = cachedSeries.dynamicMax;
        }
        if (cachedSeries.maxX > maxX) maxX = cachedSeries.maxX;

        series.add(
          LineChartBarData(
            spots: cachedSeries.spots,
            isCurved: false,
            barWidth: 2,
            color: color,
            dotData: FlDotData(show: cachedSeries.spots.length == 1),
            belowBarData: BarAreaData(
              show: connections.length == 1,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: .20),
                  color.withValues(alpha: .015),
                ],
              ),
            ),
          ),
        );
        latestLabels.add(
          _LegendLabel(
            color: color,
            text: connection.name,
            reading: cachedSeries.latestText,
          ),
        );
      }

      final chartMaxY = maxY ?? max(1, dynamicMax * 1.2);
      final leftInterval = max(1.0, chartMaxY / 4);
      final bottomInterval = max(10.0, maxX / 4);

      expandedContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: max(32, MediaQuery.textScalerOf(context).scale(28)),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: latestLabels.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => latestLabels[index],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: chartHeight,
            child: RepaintBoundary(
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: maxX,
                  minY: 0,
                  maxY: chartMaxY,
                  clipData: const FlClipData.all(),
                  lineTouchData: const LineTouchData(enabled: false),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        interval: leftInterval,
                        getTitlesWidget: (value, meta) => Text(
                          value >= 100
                              ? value.toStringAsFixed(0)
                              : value.toStringAsFixed(1),
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 20,
                        interval: bottomInterval,
                        getTitlesWidget: (value, meta) => Text(
                          '${value.round()}s',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: series,
                ),
                duration: Duration.zero,
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      latest == null ? unit : latestTextFor(latest),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: latest == null
                          ? Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            )
                          : Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          ?expandedContent,
        ],
      ),
    );
  }

  DateTime _oldestVisibleSampleTime() {
    DateTime? oldest;
    for (final connection in connections) {
      final samples =
          samplesByConnection[connection.id] ?? const <PerformanceSample>[];
      if (samples.isEmpty) continue;
      final first = samples.first.time;
      if (oldest == null || first.isBefore(oldest)) oldest = first;
    }
    return oldest ?? DateTime.now();
  }

  Color _serverColor(int index) => monitorSeriesColor(index);
}

class _ChartSeriesCacheKey {
  final String connectionId;
  final int sampleLength;
  final DateTime? firstTime;
  final DateTime? lastTime;
  final String metricKey;
  final DateTime startTime;

  _ChartSeriesCacheKey({
    required this.connectionId,
    required this.sampleLength,
    required this.firstTime,
    required this.lastTime,
    required this.metricKey,
    required this.startTime,
  });

  @override
  bool operator ==(Object other) {
    return other is _ChartSeriesCacheKey &&
        other.connectionId == connectionId &&
        other.sampleLength == sampleLength &&
        other.firstTime == firstTime &&
        other.lastTime == lastTime &&
        other.metricKey == metricKey &&
        other.startTime == startTime;
  }

  @override
  int get hashCode => Object.hash(
    connectionId,
    sampleLength,
    firstTime,
    lastTime,
    metricKey,
    startTime,
  );
}

class _CachedChartSeries {
  final List<FlSpot> spots;
  final double maxX;
  final double dynamicMax;
  final String latestText;

  const _CachedChartSeries({
    required this.spots,
    required this.maxX,
    required this.dynamicMax,
    required this.latestText,
  });
}

class _ChartSeriesRequest {
  const _ChartSeriesRequest({
    required this.connectionId,
    required this.metricKey,
    required this.visibleSamples,
    required this.startTime,
  });

  final String connectionId;
  final String metricKey;
  final List<PerformanceSample> visibleSamples;
  final DateTime startTime;
}

class _ChartSeriesFormat {
  const _ChartSeriesFormat({
    required this.valueFor,
    required this.latestTextFor,
  });

  final double Function(PerformanceSample) valueFor;
  final String Function(PerformanceSample) latestTextFor;
}

class _MetricChartSeriesCache {
  static final Map<_ChartSeriesCacheKey, _CachedChartSeries> _cache = {};

  static _CachedChartSeries getOrCreate(
    _ChartSeriesRequest request,
    _ChartSeriesFormat format,
  ) {
    final connectionId = request.connectionId;
    final metricKey = request.metricKey;
    final visibleSamples = request.visibleSamples;
    final startTime = request.startTime;
    final valueFor = format.valueFor;
    final latestTextFor = format.latestTextFor;
    final key = _ChartSeriesCacheKey(
      connectionId: connectionId,
      sampleLength: visibleSamples.length,
      firstTime: visibleSamples.isEmpty ? null : visibleSamples.first.time,
      lastTime: visibleSamples.isEmpty ? null : visibleSamples.last.time,
      metricKey: metricKey,
      startTime: startTime,
    );

    if (_cache.containsKey(key)) {
      return _cache[key]!;
    }

    if (visibleSamples.isEmpty) {
      const emptySeries = _CachedChartSeries(
        spots: [],
        maxX: 10.0,
        dynamicMax: 1.0,
        latestText: '',
      );
      _cache[key] = emptySeries;
      return emptySeries;
    }

    final thinned = _thinSamples(visibleSamples);
    final spots = List<FlSpot>.unmodifiable([
      for (final sample in thinned)
        FlSpot(
          sample.time.difference(startTime).inMilliseconds / 1000,
          valueFor(sample),
        ),
    ]);

    var dynamicMax = 1.0;
    var maxX = 10.0;
    for (final spot in spots) {
      if (spot.y > dynamicMax) dynamicMax = spot.y;
      if (spot.x > maxX) maxX = spot.x;
    }

    final latest = visibleSamples.last;
    final latestText = latestTextFor(latest);

    final cached = _CachedChartSeries(
      spots: spots,
      maxX: maxX,
      dynamicMax: dynamicMax,
      latestText: latestText,
    );

    _cache[key] = cached;
    if (_cache.length > 256) {
      _cache.remove(_cache.keys.first);
    }
    return cached;
  }

  static List<PerformanceSample> _thinSamples(List<PerformanceSample> samples) {
    if (samples.length <= _MetricChart._maxChartPointsPerSeries) return samples;
    final step = (samples.length / (_MetricChart._maxChartPointsPerSeries - 1))
        .ceil();
    final thinned = <PerformanceSample>[];
    for (var index = 0; index < samples.length; index += step) {
      thinned.add(samples[index]);
    }
    final last = samples.last;
    if (thinned.isEmpty || !identical(thinned.last, last)) thinned.add(last);
    return thinned;
  }
}

class _MetricChartItem {
  final String key;
  final String title;
  final _MetricSpec spec;
  final List<ConnectionConfig> connections;

  const _MetricChartItem({
    required this.key,
    required this.title,
    required this.spec,
    required this.connections,
  });
}

class _LegendLabel extends StatelessWidget {
  final Color color;
  final String text;

  final String? reading;
  const _LegendLabel({required this.color, required this.text, this.reading});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text.rich(
            TextSpan(
              text: text,
              children: [
                if (reading != null)
                  TextSpan(
                    text: ' $reading',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricSpec {
  final String key;
  final String title;
  final String unit;
  final double Function(PerformanceSample sample) valueFor;
  final String Function(PerformanceSample sample) latestTextFor;
  final double? maxY;

  const _MetricSpec({
    required this.key,
    required this.title,
    required this.unit,
    required this.valueFor,
    required this.latestTextFor,
    this.maxY,
  });
}
