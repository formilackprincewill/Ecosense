// lib/screens/sensor_insights_screen.dart
import 'dart:io';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/analytics_models.dart';
import '../services/analytics_api_service.dart';
import '../utils/sensor_thresholds.dart';

class SensorInsightsScreen extends StatefulWidget {
  const SensorInsightsScreen({super.key});

  @override
  State<SensorInsightsScreen> createState() => _SensorInsightsScreenState();
}

class _SensorInsightsScreenState extends State<SensorInsightsScreen> {
  final AnalyticsApiService _analyticsService = AnalyticsApiService();

  List<SensorData> _recentRows = [];
  AnalyticsResult? _result;
  bool _isLoading = true;
  String? _errorMessage;

  int _selectedDays = 30; // 7, 30, or 0 (All-Time)
  String _chartMetric = 'noise'; // 'noise', 'light', 'pressure'

  @override
  void initState() {
    super.initState();
    _loadDataPipeline();
  }

  Future<void> _loadDataPipeline() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final rows = await _analyticsService.fetchRecentReadings(
        limit: 250,
        days: _selectedDays > 0 ? _selectedDays : null,
      );
      final analytics = await _analyticsService.fetchSensorInsights(
        days: _selectedDays,
        preloadedRows: rows,
      );

      if (!mounted) return;
      setState(() {
        _recentRows = rows;
        _result = analytics;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load environmental analytics: $e';
      });
    }
  }

  Future<void> _exportCsv() async {
    if (_recentRows.isEmpty) return;

    try {
      final csvPayload = _analyticsService.generateCsv(_recentRows);
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/ecosense_insights_$stamp.csv');
      await file.writeAsString(csvPayload);

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'EcoSense Environmental Insights CSV Export',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('CSV export failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sensor Insights'),
        actions: [
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Export CSV',
            onPressed: _recentRows.isEmpty ? null : _exportCsv,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Telemetry',
            onPressed: _loadDataPipeline,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 48,
                          color: colors.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _loadDataPipeline,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadDataPipeline,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      // --- Time Window Selector (Wrap prevents horizontal overflow) ---
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _windowChip('7 Days', 7),
                          _windowChip('30 Days', 30),
                          _windowChip('All Time', 0),
                          if (_result != null)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              avatar: Icon(
                                _result!.isLocalFallback
                                    ? Icons.phone_android_rounded
                                    : Icons.cloud_done_rounded,
                                size: 15,
                                color: colors.primary,
                              ),
                              label: Text(
                                _result!.isLocalFallback
                                    ? 'Local Calc'
                                    : 'Supabase RPC',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (_result == null || _result!.totalRecords == 0)
                        _buildEmptyState(context)
                      else ...[
                        // --- Honest Local Calculation Notice (if SQL RPC not deployed yet) ---
                        if (_result!.isLocalFallback) ...[
                          Card(
                            color: colors.secondaryContainer.withValues(alpha: 0.45),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 18,
                                    color: colors.onSecondaryContainer,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Computing OLS trends directly from live Supabase records. Run the SQL migration to offload calculations to Supabase RPC.',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: colors.onSecondaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // --- Total Records Banner ---
                        Card(
                          color: colors.primaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'TOTAL TELEMETRY RECORDS',
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        letterSpacing: 1.1,
                                        color: colors.onPrimaryContainer,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _selectedDays == 0
                                          ? 'Across all historical readings'
                                          : 'Within the last $_selectedDays days',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: colors.onPrimaryContainer
                                            .withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${_result!.totalRecords}',
                                  style: theme.textTheme.headlineMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // --- Interactive Time-Series Chart ---
                        Text(
                          'Trend Visualization',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildTrendChartCard(context, _result!.timeSeries),
                        const SizedBox(height: 22),

                        // --- Averages & OLS Predictive Trends ---
                        Text(
                          'Averages & OLS Forecasts',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildMetricForecastCard(
                          context: context,
                          metricKey: 'noise',
                          title: 'Noise Level',
                          icon: Icons.graphic_eq_rounded,
                          summary: _result!.noise,
                          next: _result!.predictions.nextNoise,
                          trend: _result!.predictions.noiseTrend,
                          unit: 'dB',
                        ),
                        const SizedBox(height: 10),
                        _buildMetricForecastCard(
                          context: context,
                          metricKey: 'light',
                          title: 'Light Intensity',
                          icon: Icons.wb_sunny_rounded,
                          summary: _result!.light,
                          next: _result!.predictions.nextLight,
                          trend: _result!.predictions.lightTrend,
                          unit: 'lux',
                        ),
                        const SizedBox(height: 10),
                        _buildMetricForecastCard(
                          context: context,
                          metricKey: 'pressure',
                          title: 'Air Pressure',
                          icon: Icons.speed_rounded,
                          summary: _result!.pressure,
                          next: _result!.predictions.nextPressure,
                          trend: _result!.predictions.pressureTrend,
                          unit: 'hPa',
                        ),

                        // --- Spatial Zone Insights ---
                        if (_result!.locationInsights.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          Text(
                            'Spatial Zone Breakdown',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._result!.locationInsights.map(
                            (loc) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _buildLocationCard(context, loc),
                            ),
                          ),
                        ],

                        // --- Recent Telemetry Log Table ---
                        if (_recentRows.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          Text(
                            'Recent Telemetry Log',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                columnSpacing: 16,
                                horizontalMargin: 12,
                                columns: const [
                                  DataColumn(label: Text('Contributor')),
                                  DataColumn(label: Text('Noise (dB)')),
                                  DataColumn(label: Text('Light (lux)')),
                                  DataColumn(label: Text('Pressure (hPa)')),
                                  DataColumn(label: Text('Coordinates')),
                                ],
                                rows: _recentRows.take(15).map((item) {
                                  return DataRow(
                                    cells: [
                                      DataCell(
                                        SizedBox(
                                          width: 110,
                                          child: Text(
                                            item.submittedByName,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          item.readings.noiseLevel
                                                  ?.toStringAsFixed(1) ??
                                              'N/A',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          item.readings.lightIntensity
                                                  ?.toString() ??
                                              'N/A',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          item.readings.pressure
                                                  ?.toStringAsFixed(1) ??
                                              'N/A',
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          '${item.readings.latitude.toStringAsFixed(3)}, ${item.readings.longitude.toStringAsFixed(3)}',
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _windowChip(String label, int days) {
    final selected = _selectedDays == days;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (isSelected) {
        if (isSelected && _selectedDays != days) {
          setState(() => _selectedDays = days);
          _loadDataPipeline();
        }
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(
              Icons.insights_outlined,
              size: 52,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            const Text(
              'No telemetry data in this timeframe',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Capture environmental readings from the Home tab to see live OLS forecasts, charts, and zone breakdowns.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendChartCard(
    BuildContext context,
    List<TimeSeriesPoint> series,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final Color lineColor = switch (_chartMetric) {
      'noise' => const Color(0xFF0288D1),
      'light' => const Color(0xFFEF6C00),
      _ => const Color(0xFF2E7D32),
    };

    final String unit = switch (_chartMetric) {
      'noise' => 'dB',
      'light' => 'lux',
      _ => 'hPa',
    };

    final List<TimeSeriesPoint> filteredSeries = [];
    final spots = <FlSpot>[];
    double? minYVal;
    double? maxYVal;

    for (final point in series) {
      final y = switch (_chartMetric) {
        'noise' => point.avgNoise,
        'light' => point.avgLight,
        _ => point.avgPressure,
      };
      // Skip missing/zero pressure buckets so valid hPa trends aren't compressed
      if (_chartMetric == 'pressure' && y <= 0) continue;
      final idx = filteredSeries.length;
      filteredSeries.add(point);
      spots.add(FlSpot(idx.toDouble(), y));
      if (minYVal == null || y < minYVal) minYVal = y;
      if (maxYVal == null || y > maxYVal) maxYVal = y;
    }

    final double ySpread =
        (minYVal != null && maxYVal != null) ? (maxYVal - minYVal) : 10.0;
    final double yPad = ySpread < 1.0 ? 2.0 : ySpread * 0.15;
    final double? chartMinY =
        minYVal != null ? (minYVal - yPad).clamp(0.0, double.infinity) : null;
    final double? chartMaxY = maxYVal != null ? maxYVal + yPad : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'noise', label: Text('Noise')),
                  ButtonSegment(value: 'light', label: Text('Light')),
                  ButtonSegment(value: 'pressure', label: Text('Pressure')),
                ],
                selected: {_chartMetric},
                onSelectionChanged: (selection) {
                  setState(() => _chartMetric = selection.first);
                },
              ),
            ),
            const SizedBox(height: 18),
            if (spots.length < 2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'Need valid readings across at least 2 days to plot a trend curve.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              SizedBox(
                height: 200,
                child: LineChart(
                  LineChartData(
                    minY: chartMinY,
                    maxY: chartMaxY,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: colors.outlineVariant.withValues(alpha: 0.4),
                        strokeWidth: 1,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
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
                          reservedSize: 44,
                          getTitlesWidget: (val, _) => Text(
                            val.toStringAsFixed(0),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: (filteredSeries.length / 4)
                              .ceilToDouble()
                              .clamp(1, 30),
                          getTitlesWidget: (val, _) {
                            final idx = val.toInt();
                            if (idx < 0 || idx >= filteredSeries.length) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                DateFormat.Md().format(
                                  filteredSeries[idx].bucket,
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipItems: (touchedSpots) =>
                            touchedSpots.map((spot) {
                          final idx = spot.x.toInt();
                          final label = (idx >= 0 && idx < filteredSeries.length)
                              ? DateFormat.MMMd()
                                  .format(filteredSeries[idx].bucket)
                              : '';
                          return LineTooltipItem(
                            '$label\n${spot.y.toStringAsFixed(1)} $unit',
                            const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: lineColor,
                        barWidth: 3,
                        dotData: FlDotData(show: spots.length <= 14),
                        belowBarData: BarAreaData(
                          show: true,
                          color: lineColor.withValues(alpha: 0.14),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricForecastCard({
    required BuildContext context,
    required String metricKey,
    required String title,
    required IconData icon,
    required MetricSummary summary,
    required double next,
    required String trend,
    required String unit,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trendColor = SensorThresholds.trendColor(
      metricKey,
      trend,
      brightness: theme.brightness,
    );
    final trendArrow = SensorThresholds.trendArrow(trend);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Text(
                  'Forecast: ${next.toStringAsFixed(1)} $unit',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      summary.average.toStringAsFixed(1),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'avg $unit',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: trendColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$trendArrow$trend',
                    style: TextStyle(
                      color: trendColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Min: ${summary.min.toStringAsFixed(1)} $unit',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  'Max: ${summary.max.toStringAsFixed(1)} $unit',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationCard(BuildContext context, LocationGroup loc) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.location_on_rounded, size: 18, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    loc.readableAddress,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '${loc.recordCount} ${loc.recordCount == 1 ? "rec" : "recs"}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildProgressBar(
              context,
              metricKey: 'noise',
              label: 'Noise',
              val: loc.avgNoise,
              maxBound: 110.0,
              unit: 'dB',
              trend: loc.noiseTrend,
              color: const Color(0xFF0288D1),
            ),
            _buildProgressBar(
              context,
              metricKey: 'light',
              label: 'Light',
              val: loc.avgLight,
              maxBound: 5000.0,
              unit: 'lux',
              trend: loc.lightTrend,
              color: const Color(0xFFEF6C00),
            ),
            _buildProgressBar(
              context,
              metricKey: 'pressure',
              label: 'Pressure',
              val: loc.avgPressure,
              maxBound: 1100.0,
              unit: 'hPa',
              trend: loc.pressureTrend,
              color: const Color(0xFF2E7D32),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressBar(
    BuildContext context, {
    required String metricKey,
    required String label,
    required double val,
    required double maxBound,
    required String unit,
    required String trend,
    required Color color,
  }) {
    final fillPct = (val / maxBound).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$label: ${val.toStringAsFixed(1)} $unit',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                trend,
                style: TextStyle(
                  fontSize: 11,
                  color: SensorThresholds.trendColor(
                    metricKey,
                    trend,
                    brightness: Theme.of(context).brightness,
                  ),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fillPct,
              minHeight: 6,
              color: color,
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
  }
}
