import 'package:ecosense/models/data_point.dart';
import 'package:ecosense/providers/auth_provider.dart';
import 'package:ecosense/providers/sensor_provider.dart';
import 'package:ecosense/screens/data_export_screen.dart';
import 'package:ecosense/screens/map.dart';
import 'package:ecosense/screens/sensor_reading.dart';
import 'package:ecosense/screens/settingsStuff/settings.dart';
import 'package:ecosense/services/data_service.dart';
import 'package:ecosense/utils/sensor_thresholds.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class HomePage extends StatefulWidget {
  final VoidCallback? onOpenMap;

  const HomePage({super.key, this.onOpenMap});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final DataService _dataService = DataService();
  DataPoint? _latestPoint;
  List<DataPoint> _recentContributions = [];
  bool _isLoadingData = true;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoadingData = true);
    final results = await Future.wait([
      _dataService.fetchMostRecentGlobalDataPoint(),
      _dataService.fetchLatestGlobalData(limit: 15),
    ]);
    if (!mounted) return;
    setState(() {
      _latestPoint = results[0] as DataPoint?;
      _recentContributions = results[1] as List<DataPoint>;
      _isLoadingData = false;
    });
  }

  Future<void> _handleRefresh() async {
    final authProvider = context.read<AuthProvider>();
    await Future.wait([
      _loadDashboardData(),
      authProvider.refreshUserProfileAndHistory(),
    ]);
  }

  Future<void> _openScanPage() async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const LiveSensorReadingsPage()),
    );
    if (submitted == true && mounted) {
      await _handleRefresh();
    }
  }

  void _openMap() {
    if (widget.onOpenMap != null) {
      widget.onOpenMap!();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const GlobalMapViewScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final sensorProvider = context.watch<SensorProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = authProvider.userProfile;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              profile != null ? 'Hi, ${profile.name}' : 'EcoSense',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Environmental Telemetry Dashboard',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Export Data',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DataExportScreen()),
              );
            },
            icon: const Icon(Icons.cloud_download_outlined),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _handleRefresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            // --- User EcoPoints Pill ---
            if (profile != null)
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.eco_rounded,
                          size: 18,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${profile.points} EcoPoints',
                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (authProvider.userStats != null &&
                      authProvider.userStats!.rank > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Rank #${authProvider.userStats!.rank}',
                        style: TextStyle(
                          color: colors.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),

            // --- Offline Pending Sync Banner ---
            if (sensorProvider.pendingQueueCount > 0) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.amber.withValues(alpha: 0.14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        color: Colors.amber.shade900,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${sensorProvider.pendingQueueCount} offline reading${sensorProvider.pendingQueueCount == 1 ? "" : "s"} waiting to sync',
                          style: TextStyle(
                            color: Colors.amber.shade900,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: sensorProvider.isSyncing
                            ? null
                            : () async {
                                final synced =
                                    await sensorProvider.syncPendingQueue();
                                if (!context.mounted) return;
                                if (synced > 0) {
                                  await _handleRefresh();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Synced $synced queued reading${synced == 1 ? "" : "s"}!',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        child: Text(
                          sensorProvider.isSyncing ? 'Syncing...' : 'Sync Now',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),

            // --- Latest Community Snapshot ---
            Text(
              'Latest Global Snapshot',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),

            if (_isLoadingData)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: _buildMetricCard(
                      context: context,
                      icon: Icons.speed_rounded,
                      title: 'Pressure',
                      value: _latestPoint?.pressure != null
                          ? '${_latestPoint!.pressure!.toStringAsFixed(1)} hPa'
                          : 'N/A',
                      grade: SensorThresholds.pressureGrade(
                        _latestPoint?.pressure,
                      ),
                      accent: SensorThresholds.pressureColor(
                        _latestPoint?.pressure,
                        brightness: theme.brightness,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildMetricCard(
                      context: context,
                      icon: Icons.graphic_eq_rounded,
                      title: 'Noise',
                      value: _latestPoint?.noiseLevel != null
                          ? '${_latestPoint!.noiseLevel!.toStringAsFixed(1)} dB'
                          : 'N/A',
                      grade: SensorThresholds.noiseGrade(
                        _latestPoint?.noiseLevel,
                      ),
                      accent: SensorThresholds.noiseColor(
                        _latestPoint?.noiseLevel,
                        brightness: theme.brightness,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildMetricCard(
                      context: context,
                      icon: Icons.wb_sunny_rounded,
                      title: 'Light',
                      value: _latestPoint?.lightIntensity != null
                          ? '${_latestPoint!.lightIntensity} lux'
                          : 'N/A',
                      grade: SensorThresholds.lightGrade(
                        _latestPoint?.lightIntensity,
                      ),
                      accent: SensorThresholds.lightColor(
                        _latestPoint?.lightIntensity,
                        brightness: theme.brightness,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 16),

            // --- Primary Actions ---
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _openScanPage,
                    icon: const Icon(Icons.sensors_rounded),
                    label: const Text('Start Scan'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openMap,
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Explore Map'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // --- Latest Contributions ---
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Latest Contributions',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_recentContributions.isNotEmpty)
                  Text(
                    '${_recentContributions.length} recent',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            if (_isLoadingData)
              const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_recentContributions.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.eco_outlined,
                        size: 44,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'No environmental readings yet',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap Start Scan to submit the first measurement!',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              SizedBox(
                height: 154,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _recentContributions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) => _buildContributionCard(
                    context,
                    _recentContributions[index],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String value,
    required String grade,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                grade,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContributionCard(BuildContext context, DataPoint dp) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final formattedTime = DateFormat.MMMd().add_jm().format(dp.timestamp.toLocal());

    return SizedBox(
      width: 245,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      Icons.location_on_rounded,
                      size: 16,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dp.submittedByName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          formattedTime,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${dp.latitude.toStringAsFixed(3)}°, ${dp.longitude.toStringAsFixed(3)}°',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (dp.pressure != null)
                    _metricChip(
                      '${dp.pressure!.toStringAsFixed(1)} hPa',
                      SensorThresholds.pressureColor(
                        dp.pressure,
                        brightness: theme.brightness,
                      ),
                    ),
                  if (dp.noiseLevel != null)
                    _metricChip(
                      '${dp.noiseLevel!.toStringAsFixed(1)} dB',
                      SensorThresholds.noiseColor(
                        dp.noiseLevel,
                        brightness: theme.brightness,
                      ),
                    ),
                  if (dp.lightIntensity != null)
                    _metricChip(
                      '${dp.lightIntensity} lux',
                      SensorThresholds.lightColor(
                        dp.lightIntensity,
                        brightness: theme.brightness,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
