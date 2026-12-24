// lib/models/sensor_readings.dart

class SensorReadings {
  /// Ambient Light Sensor (lux)
  final int? lightIntensity;

  /// Microphone (Estimated Sound Pressure Level in dB SPL, 0–130 dB)
  final double? noiseLevel;

  /// Barometer (Atmospheric Pressure in hPa)
  final double? pressure;

  /// GPS Location
  final double latitude;
  final double longitude;
  final double? altitude; // meters
  final double? gpsAccuracy; // meters

  /// Number of aggregated samples in the current capture window
  final int sampleCount;

  /// Timestamp of the reading
  final DateTime timestamp;

  const SensorReadings({
    this.lightIntensity,
    this.noiseLevel,
    this.pressure,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.gpsAccuracy,
    this.sampleCount = 0,
    required this.timestamp,
  });

  bool get hasValidLocation =>
      latitude.abs() > 1e-6 || longitude.abs() > 1e-6;

  bool get hasAnySensorData =>
      lightIntensity != null || noiseLevel != null || pressure != null;

  static SensorReadings initial() => SensorReadings(
        latitude: 0.0,
        longitude: 0.0,
        timestamp: DateTime.now(),
      );

  factory SensorReadings.fromJson(Map<String, dynamic> json) {
    return SensorReadings(
      lightIntensity: (json['light_intensity'] ?? json['lightIntensity'] as num?)
          ?.round(),
      noiseLevel: (json['noise_level'] ?? json['noiseLevel'] as num?)?.toDouble(),
      pressure: (json['pressure'] ?? json['air_quality'] as num?)?.toDouble(),
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      altitude: (json['altitude'] as num?)?.toDouble(),
      gpsAccuracy: (json['gps_accuracy'] as num?)?.toDouble(),
      sampleCount: (json['sample_count'] as num?)?.toInt() ?? 1,
      timestamp: json['timestamp'] != null
          ? (DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  SensorReadings copyWith({
    int? lightIntensity,
    double? noiseLevel,
    double? pressure,
    double? latitude,
    double? longitude,
    double? altitude,
    double? gpsAccuracy,
    int? sampleCount,
    DateTime? timestamp,
  }) {
    return SensorReadings(
      lightIntensity: lightIntensity ?? this.lightIntensity,
      noiseLevel: noiseLevel ?? this.noiseLevel,
      pressure: pressure ?? this.pressure,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      gpsAccuracy: gpsAccuracy ?? this.gpsAccuracy,
      sampleCount: sampleCount ?? this.sampleCount,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  @override
  String toString() {
    return 'SensorReadings('
        'light: $lightIntensity lux, '
        'noise: ${noiseLevel?.toStringAsFixed(1)} dB, '
        'pressure: ${pressure?.toStringAsFixed(1)} hPa, '
        'lat: $latitude, lng: $longitude, acc: $gpsAccuracy m, '
        'samples: $sampleCount, time: $timestamp)';
  }
}
