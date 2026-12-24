// lib/services/analytics_api_service.dart
import 'dart:math';
import 'package:csv/csv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/analytics_models.dart';

class AnalyticsApiService {
  final SupabaseClient? _client;

  AnalyticsApiService({SupabaseClient? client}) : _client = client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Fetches recent sensor readings from Supabase with a safe upper bound.
  Future<List<SensorData>> fetchRecentReadings({
    int limit = 250,
    int? days,
  }) async {
    dynamic query = _supabase
        .from('data_points')
        .select('*, users(display_name)');

    if (days != null && days > 0) {
      final cutoff = DateTime.now().toUtc().subtract(Duration(days: days));
      query = query.gte('timestamp', cutoff.toIso8601String());
    }

    final List<dynamic> response =
        await query.order('timestamp', ascending: false).limit(limit);

    return response
        .map((json) => SensorData.fromJson(Map<String, dynamic>.from(json as Map)))
        .toList();
  }

  /// Calls the Supabase SQL RPC `get_sensor_insights(p_days)`.
  /// Falls back to exact client-side OLS statistical analysis of real Supabase
  /// rows if the RPC has not yet been deployed to the database.
  Future<AnalyticsResult> fetchSensorInsights({
    int days = 30,
    List<SensorData>? preloadedRows,
  }) async {
    try {
      final dynamic rpcData = await _supabase.rpc(
        'get_sensor_insights',
        params: {'p_days': days},
      );

      if (rpcData is Map) {
        return AnalyticsResult.fromJson(
          Map<String, dynamic>.from(rpcData),
          isLocalFallback: false,
        );
      }
    } catch (_) {
      // RPC may not be deployed yet — fall back to computing honest analytics locally
    }

    final rows = preloadedRows ?? await fetchRecentReadings(days: days);
    return computeLocalAnalytics(rows);
  }

  /// Pure statistical engine (mean/min/max, OLS linear regression forecast,
  /// daily time-series, and spatial grid clustering) computed directly on real rows.
  static AnalyticsResult computeLocalAnalytics(List<SensorData> rows) {
    if (rows.isEmpty) {
      return const AnalyticsResult(
        totalRecords: 0,
        noise: MetricSummary(average: 0, min: 0, max: 0),
        light: MetricSummary(average: 0, min: 0, max: 0),
        pressure: MetricSummary(average: 0, min: 0, max: 0),
        predictions: PredictionResult(
          nextNoise: 0,
          nextLight: 0,
          nextPressure: 0,
          noiseTrend: 'Stable',
          lightTrend: 'Stable',
          pressureTrend: 'Stable',
        ),
        timeSeries: [],
        locationInsights: [],
        isLocalFallback: true,
      );
    }

    // Sort chronologically for OLS trend regression
    final sorted = List<SensorData>.from(rows)
      ..sort((a, b) => a.readings.timestamp.compareTo(b.readings.timestamp));

    final noiseVals = sorted
        .map((e) => e.readings.noiseLevel)
        .whereType<double>()
        .toList();
    final lightVals = sorted
        .map((e) => e.readings.lightIntensity?.toDouble())
        .whereType<double>()
        .toList();
    final pressureVals = sorted
        .map((e) => e.readings.pressure)
        .whereType<double>()
        .toList();

    final noiseSummary = _summarize(noiseVals);
    final lightSummary = _summarize(lightVals);
    final pressureSummary = _summarize(pressureVals);

    final noiseReg = _linearRegression(noiseVals);
    final lightReg = _linearRegression(lightVals);
    final pressureReg = _linearRegression(pressureVals);

    final predictions = PredictionResult(
      nextNoise: _round2(noiseReg.nextValue.clamp(0.0, 140.0)),
      nextLight: _round2(max(0.0, lightReg.nextValue)),
      nextPressure: pressureVals.isEmpty
          ? 0.0
          : _round2(pressureReg.nextValue.clamp(850.0, 1100.0)),
      noiseTrend: _classifySlope(noiseReg.slope, 0.25),
      lightTrend: _classifySlope(lightReg.slope, 5.0),
      pressureTrend: _classifySlope(pressureReg.slope, 0.15),
    );

    // Daily time-series buckets
    final Map<DateTime, List<SensorData>> dayBuckets = {};
    for (final row in sorted) {
      final ts = row.readings.timestamp.toUtc();
      final day = DateTime.utc(ts.year, ts.month, ts.day);
      dayBuckets.putIfAbsent(day, () => []).add(row);
    }

    final sortedDays = dayBuckets.keys.toList()..sort();
    final timeSeries = sortedDays.map((day) {
      final items = dayBuckets[day]!;
      return TimeSeriesPoint(
        bucket: day,
        avgNoise: _round2(
          _avg(items.map((e) => e.readings.noiseLevel).whereType<double>()),
        ),
        avgLight: _round2(
          _avg(items
              .map((e) => e.readings.lightIntensity?.toDouble())
              .whereType<double>()),
        ),
        avgPressure: _round2(
          _avg(items.map((e) => e.readings.pressure).whereType<double>()),
        ),
        recordCount: items.length,
      );
    }).toList();

    // Spatial grid clustering (~1.1 km resolution at 2 decimal places)
    final Map<String, List<SensorData>> zoneGroups = {};
    for (final row in sorted) {
      final latKey = row.readings.latitude.toStringAsFixed(2);
      final lngKey = row.readings.longitude.toStringAsFixed(2);
      final key = '$latKey, $lngKey';
      zoneGroups.putIfAbsent(key, () => []).add(row);
    }

    final sortedZones = zoneGroups.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    final locationInsights = sortedZones.take(10).map((entry) {
      final items = entry.value;
      final zNoise =
          items.map((e) => e.readings.noiseLevel).whereType<double>().toList();
      final zLight = items
          .map((e) => e.readings.lightIntensity?.toDouble())
          .whereType<double>()
          .toList();
      final zPressure =
          items.map((e) => e.readings.pressure).whereType<double>().toList();

      return LocationGroup(
        coordinates: entry.key,
        readableAddress: 'Zone (${entry.key})',
        avgNoise: _round2(_avg(zNoise)),
        avgLight: _round2(_avg(zLight)),
        avgPressure: _round2(_avg(zPressure)),
        recordCount: items.length,
        noiseTrend: _classifySlope(_linearRegression(zNoise).slope, 0.25),
        lightTrend: _classifySlope(_linearRegression(zLight).slope, 5.0),
        pressureTrend: _classifySlope(_linearRegression(zPressure).slope, 0.15),
      );
    }).toList();

    return AnalyticsResult(
      totalRecords: sorted.length,
      noise: noiseSummary,
      light: lightSummary,
      pressure: pressureSummary,
      predictions: predictions,
      timeSeries: timeSeries,
      locationInsights: locationInsights,
      isLocalFallback: true,
    );
  }

  static MetricSummary _summarize(List<double> values) {
    if (values.isEmpty) {
      return const MetricSummary(average: 0, min: 0, max: 0);
    }
    double sum = 0;
    double minV = values.first;
    double maxV = values.first;
    for (final v in values) {
      sum += v;
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    return MetricSummary(
      average: _round2(sum / values.length),
      min: _round2(minV),
      max: _round2(maxV),
    );
  }

  static ({double slope, double nextValue}) _linearRegression(
    List<double> values,
  ) {
    final n = values.length;
    if (n == 0) return (slope: 0.0, nextValue: 0.0);
    if (n == 1) return (slope: 0.0, nextValue: values.first);

    double sumX = 0;
    double sumY = 0;
    double sumXY = 0;
    double sumXX = 0;
    for (int i = 0; i < n; i++) {
      final x = (i + 1).toDouble();
      final y = values[i];
      sumX += x;
      sumY += y;
      sumXY += x * y;
      sumXX += x * x;
    }
    final denom = n * sumXX - sumX * sumX;
    if (denom.abs() < 1e-9) {
      return (slope: 0.0, nextValue: sumY / n);
    }
    final slope = (n * sumXY - sumX * sumY) / denom;
    final intercept = (sumY - slope * sumX) / n;
    final nextVal = intercept + slope * (n + 1);
    return (slope: slope, nextValue: nextVal);
  }

  static String _classifySlope(double slope, double threshold) {
    if (slope > threshold) return 'Increasing';
    if (slope < -threshold) return 'Decreasing';
    return 'Stable';
  }

  static double _avg(Iterable<double> values) {
    double sum = 0;
    int count = 0;
    for (final v in values) {
      sum += v;
      count++;
    }
    return count == 0 ? 0.0 : sum / count;
  }

  static double _round2(double value) => (value * 100).roundToDouble() / 100;

  /// Generates RFC-4180 compliant CSV payload using the `csv` package.
  String generateCsv(List<SensorData> data) {
    final List<List<dynamic>> rows = [
      [
        'Timestamp (UTC)',
        'Contributor',
        'Author ID',
        'Noise (dB)',
        'Light (lux)',
        'Pressure (hPa)',
        'Latitude',
        'Longitude',
        'Altitude (m)',
        'Sample Count',
      ],
      ...data.map(
        (row) => [
          row.readings.timestamp.toUtc().toIso8601String(),
          row.submittedByName,
          row.userId,
          row.readings.noiseLevel?.toStringAsFixed(2) ?? '',
          row.readings.lightIntensity?.toString() ?? '',
          row.readings.pressure?.toStringAsFixed(2) ?? '',
          row.readings.latitude.toStringAsFixed(6),
          row.readings.longitude.toStringAsFixed(6),
          row.readings.altitude?.toStringAsFixed(1) ?? '',
          row.readings.sampleCount,
        ],
      ),
    ];
    return const CsvEncoder().convert(rows);
  }
}
