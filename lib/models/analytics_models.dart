// lib/models/analytics_models.dart
import 'package:ecosense/models/sensor_readings.dart';

class AnalyticsResult {
  final int totalRecords;
  final MetricSummary noise;
  final MetricSummary light;
  final MetricSummary pressure;
  final PredictionResult predictions;
  final List<TimeSeriesPoint> timeSeries;
  final List<LocationGroup> locationInsights;
  final bool isLocalFallback;

  const AnalyticsResult({
    required this.totalRecords,
    required this.noise,
    required this.light,
    required this.pressure,
    required this.predictions,
    required this.timeSeries,
    required this.locationInsights,
    this.isLocalFallback = false,
  });

  factory AnalyticsResult.fromJson(
    Map<String, dynamic> json, {
    bool isLocalFallback = false,
  }) {
    final rawSeries = (json['timeSeries'] ?? json['time_series']) as List?;
    final rawLocations =
        (json['locationInsights'] ?? json['location_insights']) as List?;

    return AnalyticsResult(
      totalRecords:
          (json['totalRecords'] ?? json['total_records'] as num?)?.toInt() ?? 0,
      noise: MetricSummary.fromJson(
        Map<String, dynamic>.from(json['noise'] ?? const {}),
      ),
      light: MetricSummary.fromJson(
        Map<String, dynamic>.from(json['light'] ?? const {}),
      ),
      pressure: MetricSummary.fromJson(
        Map<String, dynamic>.from(json['pressure'] ?? const {}),
      ),
      predictions: PredictionResult.fromJson(
        Map<String, dynamic>.from(json['predictions'] ?? const {}),
      ),
      timeSeries: rawSeries
              ?.map((item) => TimeSeriesPoint.fromJson(
                  Map<String, dynamic>.from(item as Map)))
              .toList() ??
          const [],
      locationInsights: rawLocations
              ?.map((item) => LocationGroup.fromJson(
                  Map<String, dynamic>.from(item as Map)))
              .toList() ??
          const [],
      isLocalFallback: isLocalFallback,
    );
  }

  Map<String, dynamic> toJson() => {
        'total_records': totalRecords,
        'noise': noise.toJson(),
        'light': light.toJson(),
        'pressure': pressure.toJson(),
        'predictions': predictions.toJson(),
        'time_series': timeSeries.map((e) => e.toJson()).toList(),
        'location_insights': locationInsights.map((e) => e.toJson()).toList(),
      };
}

class MetricSummary {
  final double average;
  final double min;
  final double max;

  const MetricSummary({
    required this.average,
    required this.min,
    required this.max,
  });

  factory MetricSummary.fromJson(Map<String, dynamic> json) {
    return MetricSummary(
      average: (json['average'] as num?)?.toDouble() ?? 0.0,
      min: (json['min'] as num?)?.toDouble() ?? 0.0,
      max: (json['max'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'average': average,
        'min': min,
        'max': max,
      };
}

class PredictionResult {
  final double nextNoise;
  final double nextLight;
  final double nextPressure;
  final String noiseTrend; // "Increasing", "Decreasing", or "Stable"
  final String lightTrend;
  final String pressureTrend;

  const PredictionResult({
    required this.nextNoise,
    required this.nextLight,
    required this.nextPressure,
    required this.noiseTrend,
    required this.lightTrend,
    required this.pressureTrend,
  });

  factory PredictionResult.fromJson(Map<String, dynamic> json) {
    return PredictionResult(
      nextNoise: (json['nextNoise'] ?? json['next_noise'] as num?)?.toDouble() ?? 0.0,
      nextLight: (json['nextLight'] ?? json['next_light'] as num?)?.toDouble() ?? 0.0,
      nextPressure:
          (json['nextPressure'] ?? json['next_pressure'] as num?)?.toDouble() ?? 0.0,
      noiseTrend: (json['noiseTrend'] ?? json['noise_trend'] ?? 'Stable').toString(),
      lightTrend: (json['lightTrend'] ?? json['light_trend'] ?? 'Stable').toString(),
      pressureTrend:
          (json['pressureTrend'] ?? json['pressure_trend'] ?? 'Stable').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'next_noise': nextNoise,
        'next_light': nextLight,
        'next_pressure': nextPressure,
        'noise_trend': noiseTrend,
        'light_trend': lightTrend,
        'pressure_trend': pressureTrend,
      };
}

class TimeSeriesPoint {
  final DateTime bucket;
  final double avgNoise;
  final double avgLight;
  final double avgPressure;
  final int recordCount;

  const TimeSeriesPoint({
    required this.bucket,
    required this.avgNoise,
    required this.avgLight,
    required this.avgPressure,
    required this.recordCount,
  });

  factory TimeSeriesPoint.fromJson(Map<String, dynamic> json) {
    return TimeSeriesPoint(
      bucket: DateTime.tryParse(json['bucket']?.toString() ?? '') ?? DateTime.now(),
      avgNoise: (json['avg_noise'] ?? json['avgNoise'] as num?)?.toDouble() ?? 0.0,
      avgLight: (json['avg_light'] ?? json['avgLight'] as num?)?.toDouble() ?? 0.0,
      avgPressure:
          (json['avg_pressure'] ?? json['avgPressure'] as num?)?.toDouble() ?? 0.0,
      recordCount:
          (json['record_count'] ?? json['recordCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'bucket': bucket.toUtc().toIso8601String(),
        'avg_noise': avgNoise,
        'avg_light': avgLight,
        'avg_pressure': avgPressure,
        'record_count': recordCount,
      };
}

class LocationGroup {
  final String coordinates;
  final String readableAddress;
  final double avgNoise;
  final double avgLight;
  final double avgPressure;
  final int recordCount;
  final String noiseTrend;
  final String lightTrend;
  final String pressureTrend;

  const LocationGroup({
    required this.coordinates,
    required this.readableAddress,
    required this.avgNoise,
    required this.avgLight,
    required this.avgPressure,
    required this.recordCount,
    required this.noiseTrend,
    required this.lightTrend,
    required this.pressureTrend,
  });

  factory LocationGroup.fromJson(Map<String, dynamic> json) {
    return LocationGroup(
      coordinates: (json['coordinates'] ?? '').toString(),
      readableAddress:
          (json['readableAddress'] ?? json['readable_address'] ?? 'Unknown Zone')
              .toString(),
      avgNoise: (json['avgNoise'] ?? json['avg_noise'] as num?)?.toDouble() ?? 0.0,
      avgLight: (json['avgLight'] ?? json['avg_light'] as num?)?.toDouble() ?? 0.0,
      avgPressure:
          (json['avgPressure'] ?? json['avg_pressure'] as num?)?.toDouble() ?? 0.0,
      recordCount:
          (json['recordCount'] ?? json['record_count'] as num?)?.toInt() ?? 0,
      noiseTrend: (json['noiseTrend'] ?? json['noise_trend'] ?? 'Stable').toString(),
      lightTrend: (json['lightTrend'] ?? json['light_trend'] ?? 'Stable').toString(),
      pressureTrend:
          (json['pressureTrend'] ?? json['pressure_trend'] ?? 'Stable').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'coordinates': coordinates,
        'readable_address': readableAddress,
        'avg_noise': avgNoise,
        'avg_light': avgLight,
        'avg_pressure': avgPressure,
        'record_count': recordCount,
        'noise_trend': noiseTrend,
        'light_trend': lightTrend,
        'pressure_trend': pressureTrend,
      };
}

class SensorData {
  final String userId;
  final String submittedByName;
  final SensorReadings readings;

  const SensorData({
    required this.userId,
    required this.submittedByName,
    required this.readings,
  });

  factory SensorData.fromJson(Map<String, dynamic> json) {
    String contributor = 'Anonymous';
    if (json['users'] is Map &&
        (json['users']['display_name']?.toString().trim().isNotEmpty ?? false)) {
      contributor = json['users']['display_name'].toString();
    } else if (json['submitted_by_name']?.toString().trim().isNotEmpty ?? false) {
      contributor = json['submitted_by_name'].toString();
    } else if (json['submittedByName']?.toString().trim().isNotEmpty ?? false) {
      contributor = json['submittedByName'].toString();
    }

    return SensorData(
      userId: (json['author_id'] ?? json['user_id'] ?? json['userId'] ?? 'Unknown')
          .toString(),
      submittedByName: contributor,
      readings: SensorReadings.fromJson(json),
    );
  }
}
