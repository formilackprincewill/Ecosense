import 'package:ecosense/providers/auth_provider.dart';
import 'package:ecosense/providers/sensor_provider.dart';
import 'package:ecosense/utils/sensor_thresholds.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

class LiveSensorReadingsPage extends StatefulWidget {
  const LiveSensorReadingsPage({super.key});

  @override
  State<LiveSensorReadingsPage> createState() => _LiveSensorReadingsPageState();
}

class _LiveSensorReadingsPageState extends State<LiveSensorReadingsPage> {
  static const int _recommendedSeconds = 5;
  bool _isSubmitting = false;
  bool _hasCapturedSession = false;

  Future<void> _startCapture() async {
    final sensorProvider = context.read<SensorProvider>();
    final started = await sensorProvider.startCapturing();
    if (!mounted) return;

    if (started) {
      setState(() => _hasCapturedSession = true);
      if (!sensorProvider.microphoneAvailable &&
          sensorProvider.microphoneErrorMessage.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sensorProvider.microphoneErrorMessage),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      final msg = sensorProvider.locationErrorMessage.isNotEmpty
          ? sensorProvider.locationErrorMessage
          : 'Location permission is required to capture readings.';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Permission Required'),
          content: Text(msg),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            if (sensorProvider.permissionPermanentlyDenied)
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  openAppSettings();
                },
                child: const Text('Open Settings'),
              ),
          ],
        ),
      );
    }
  }

  Future<void> _stopCaptureOnly() async {
    await context.read<SensorProvider>().stopCapturing();
  }

  void _discardSession() {
    context.read<SensorProvider>().resetSession();
    setState(() => _hasCapturedSession = false);
  }

  Future<void> _submitReadings() async {
    final sensorProvider = context.read<SensorProvider>();
    final authProvider = context.read<AuthProvider>();

    if (sensorProvider.isCapturing) {
      await sensorProvider.stopCapturing();
    }
    if (!mounted) return;

    if (!authProvider.isLoggedIn || authProvider.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please log in to submit environmental data.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final readings = sensorProvider.aggregatedReadings;
    if (!readings.hasValidLocation) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Waiting for GPS lock. Move to an open area and capture again.',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (!readings.hasAnySensorData) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'No sensor data recorded yet. Capture for at least 3–5 seconds.',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final result = await sensorProvider.submitDataAndAwardPoints(
        userId: authProvider.user!.id,
        submittedByName: authProvider.userProfile?.name,
        latitude: readings.latitude,
        longitude: readings.longitude,
        altitude: readings.altitude,
        gpsAccuracy: readings.gpsAccuracy,
        pressure: readings.pressure,
        noiseLevel: readings.noiseLevel,
        lightIntensity: readings.lightIntensity,
        sampleCount: readings.sampleCount,
        timestamp: readings.timestamp,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      if (result['success'] == true) {
        sensorProvider.resetSession();
        setState(() => _hasCapturedSession = false);
        authProvider.refreshUserProfileAndHistory();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['message']?.toString() ?? 'Data submitted successfully!',
            ),
            backgroundColor: result['wasCached'] == true
                ? Colors.amber.shade800
                : Colors.green.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['error']?.toString() ?? 'Failed to submit data.',
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Submission error: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final sensorProvider = context.watch<SensorProvider>();
    final readings = sensorProvider.currentReadings;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isCapturing = sensorProvider.isCapturing;
    final elapsedSecs = sensorProvider.captureDuration.inSeconds;
    final windowProgress = (elapsedSecs / _recommendedSeconds).clamp(0.0, 1.0);

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && sensorProvider.isCapturing) {
          sensorProvider.stopCapturing();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Live Environmental Scan'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new),
            onPressed: () async {
              if (sensorProvider.isCapturing) {
                await sensorProvider.stopCapturing();
              }
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          actions: [
            if (isCapturing)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Chip(
                  avatar: const Icon(
                    Icons.fiber_manual_record,
                    size: 14,
                    color: Colors.red,
                  ),
                  label: Text(_formatDuration(sensorProvider.captureDuration)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // --- Sampling Quality Banner ---
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isCapturing
                              ? Icons.sensors_rounded
                              : (_hasCapturedSession
                                  ? Icons.check_circle_outline
                                  : Icons.info_outline),
                          color: isCapturing
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isCapturing
                                ? (elapsedSecs < _recommendedSeconds
                                    ? 'Averaging samples… hold steady for ${_recommendedSeconds - elapsedSecs}s'
                                    : 'Optimal window reached (${sensorProvider.totalSampleCount} samples averaged)')
                                : (_hasCapturedSession
                                    ? 'Session paused — review averaged readings & submit'
                                    : 'Tap Start Scan to collect a 5-second averaged reading'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isCapturing) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: windowProgress,
                          minHeight: 6,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // --- GPS Status Pill ---
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: readings.hasValidLocation
                      ? Colors.green.withValues(alpha: 0.15)
                      : Colors.amber.withValues(alpha: 0.15),
                  child: Icon(
                    readings.hasValidLocation
                        ? Icons.gps_fixed_rounded
                        : Icons.gps_not_fixed_rounded,
                    color: readings.hasValidLocation
                        ? Colors.green.shade700
                        : Colors.amber.shade800,
                  ),
                ),
                title: Text(
                  readings.hasValidLocation
                      ? 'GPS Locked${readings.gpsAccuracy != null ? " (±${readings.gpsAccuracy!.toStringAsFixed(0)} m)" : ""}'
                      : (isCapturing ? 'Acquiring GPS lock…' : 'GPS Inactive'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  readings.hasValidLocation
                      ? '${readings.latitude.toStringAsFixed(5)}, ${readings.longitude.toStringAsFixed(5)}'
                          '${readings.altitude != null ? " • Alt ${readings.altitude!.toStringAsFixed(0)} m" : ""}'
                      : 'Location coordinates will appear once locked',
                ),
              ),
            ),
            const SizedBox(height: 12),

            // --- Air Pressure Card ---
            _buildTelemetryCard(
              context: context,
              icon: Icons.speed_rounded,
              title: 'Air Pressure',
              value: readings.pressure != null
                  ? readings.pressure!.toStringAsFixed(1)
                  : '--',
              unit: 'hPa',
              grade: sensorProvider.barometerAvailable
                  ? SensorThresholds.pressureGrade(readings.pressure)
                  : 'No Barometer Sensor',
              accentColor: SensorThresholds.pressureColor(
                readings.pressure,
                brightness: theme.brightness,
              ),
              progress: readings.pressure != null
                  ? ((readings.pressure! - 950) / 100).clamp(0.0, 1.0)
                  : 0.0,
              subtitle: sensorProvider.barometerAvailable
                  ? 'Standard sea-level pressure is ~1013.2 hPa'
                  : 'This device does not include a hardware barometer',
            ),
            const SizedBox(height: 12),

            // --- Noise Level Card ---
            _buildTelemetryCard(
              context: context,
              icon: Icons.graphic_eq_rounded,
              title: 'Ambient Noise Level',
              value: readings.noiseLevel != null
                  ? readings.noiseLevel!.toStringAsFixed(1)
                  : '--',
              unit: 'dB SPL',
              grade: sensorProvider.microphoneAvailable
                  ? SensorThresholds.noiseGrade(readings.noiseLevel)
                  : 'Mic Disabled',
              accentColor: SensorThresholds.noiseColor(
                readings.noiseLevel,
                brightness: theme.brightness,
              ),
              progress: readings.noiseLevel != null
                  ? (readings.noiseLevel! / 110.0).clamp(0.0, 1.0)
                  : 0.0,
              subtitle: sensorProvider.microphoneAvailable
                  ? 'RMS PCM16 microphone estimate (<45 Quiet, >80 Hazardous)'
                  : sensorProvider.microphoneErrorMessage,
            ),
            const SizedBox(height: 12),

            // --- Light Intensity Card ---
            _buildTelemetryCard(
              context: context,
              icon: Icons.wb_sunny_rounded,
              title: 'Light Intensity',
              value: readings.lightIntensity?.toString() ?? '--',
              unit: 'lux',
              grade: sensorProvider.lightSensorAvailable
                  ? SensorThresholds.lightGrade(readings.lightIntensity)
                  : 'No Light Sensor',
              accentColor: SensorThresholds.lightColor(
                readings.lightIntensity,
                brightness: theme.brightness,
              ),
              progress: readings.lightIntensity != null
                  ? (readings.lightIntensity! / 5000.0).clamp(0.0, 1.0)
                  : 0.0,
              subtitle: sensorProvider.lightSensorAvailable
                  ? 'Ambient illuminance (keep top sensor uncovered)'
                  : 'Ambient light sensor not available on this device',
            ),
            const SizedBox(height: 24),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(
                top: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: _buildActionButtons(isCapturing, readings.hasAnySensorData),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(bool isCapturing, bool hasData) {
    if (_isSubmitting) {
      return const SizedBox(
        height: 50,
        child: FilledButton(
          onPressed: null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              SizedBox(width: 12),
              Text('Submitting Reading...'),
            ],
          ),
        ),
      );
    }

    if (isCapturing) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _stopCaptureOnly,
              icon: const Icon(Icons.pause_rounded),
              label: const Text('Pause'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _submitReadings,
              icon: const Icon(Icons.cloud_upload_rounded),
              label: const Text('Stop & Submit'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
              ),
            ),
          ),
        ],
      );
    }

    if (_hasCapturedSession && hasData) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _discardSession,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Discard'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 50),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _submitReadings,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Submit Reading'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton.icon(
        onPressed: _startCapture,
        icon: const Icon(Icons.play_arrow_rounded),
        label: const Text(
          'Start Sensor Scan',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildTelemetryCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String value,
    required String unit,
    required String grade,
    required Color accentColor,
    required double progress,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: accentColor.withValues(alpha: 0.15),
                  child: Icon(icon, color: accentColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    grade,
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  unit,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: colors.surfaceContainerHighest,
                color: accentColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
