class DataPoint {
  final String dataId;
  final String userId;
  final String submittedByName;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? gpsAccuracy;
  final double? pressure; // hPa
  final double? noiseLevel; // dB SPL
  final int? lightIntensity; // lux
  final int sampleCount;
  final DateTime timestamp;
  final DateTime submittedAt;

  const DataPoint({
    required this.dataId,
    required this.userId,
    required this.submittedByName,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.gpsAccuracy,
    this.pressure,
    this.noiseLevel,
    this.lightIntensity,
    this.sampleCount = 1,
    required this.timestamp,
    required this.submittedAt,
  });

  factory DataPoint.fromJson(Map<String, dynamic> data) {
    double lat = 0.0;
    double lng = 0.0;

    if (data['location'] is Map) {
      final loc = data['location'] as Map;
      lat = (loc['latitude'] as num?)?.toDouble() ?? 0.0;
      lng = (loc['longitude'] as num?)?.toDouble() ?? 0.0;
    } else {
      lat = (data['latitude'] as num?)?.toDouble() ?? 0.0;
      lng = (data['longitude'] as num?)?.toDouble() ?? 0.0;
    }

    final Map<String, dynamic> readings = data['readings'] is Map
        ? Map<String, dynamic>.from(data['readings'] as Map)
        : data;

    // Prefer joined users.display_name, then snake_case, then legacy camelCase
    String contributor = 'Anonymous';
    if (data['users'] is Map &&
        (data['users']['display_name']?.toString().trim().isNotEmpty ?? false)) {
      contributor = data['users']['display_name'].toString();
    } else if (data['submitted_by_name']?.toString().trim().isNotEmpty ?? false) {
      contributor = data['submitted_by_name'].toString();
    } else if (data['submittedByName']?.toString().trim().isNotEmpty ?? false) {
      contributor = data['submittedByName'].toString();
    }

    return DataPoint(
      dataId: (data['id'] ?? data['dataId'] ?? '').toString(),
      userId: (data['author_id'] ?? data['user_id'] ?? data['userId'] ?? 'Unknown').toString(),
      submittedByName: contributor,
      latitude: lat,
      longitude: lng,
      altitude: (data['altitude'] as num?)?.toDouble(),
      gpsAccuracy: (data['gps_accuracy'] as num?)?.toDouble(),
      pressure: (readings['pressure'] as num?)?.toDouble() ??
          (readings['air_quality'] as num?)?.toDouble(),
      noiseLevel: (readings['noise_level'] as num?)?.toDouble() ??
          (readings['noiseLevel'] as num?)?.toDouble(),
      lightIntensity: (readings['light_intensity'] as num?)?.round() ??
          (readings['lightIntensity'] as num?)?.round(),
      sampleCount: (data['sample_count'] as num?)?.toInt() ?? 1,
      timestamp: DateTime.tryParse(data['timestamp']?.toString() ?? '') ??
          DateTime.now().toUtc(),
      submittedAt: DateTime.tryParse(
            data['created_at']?.toString() ?? data['submittedAt']?.toString() ?? '',
          ) ??
          DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': dataId,
        'author_id': userId,
        'submitted_by_name': submittedByName,
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
        'gps_accuracy': gpsAccuracy,
        'pressure': pressure,
        'noise_level': noiseLevel,
        'light_intensity': lightIntensity,
        'sample_count': sampleCount,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'created_at': submittedAt.toUtc().toIso8601String(),
      };
}
