// lib/providers/sensor_provider.dart
import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/sensor_readings.dart';
import '../services/sensor_manager.dart';

class SensorProvider with ChangeNotifier {
  final SensorManager _sensorManager = SensorManager();
  final SupabaseClient _supabase = Supabase.instance.client;

  static const String _cachedDataKey = 'offline_sensor_data_queue';

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _isSyncing = false;
  int _pendingQueueCount = 0;

  SensorReadings get currentReadings => _sensorManager.currentReadings;
  SensorReadings get aggregatedReadings => _sensorManager.aggregatedReadings;
  bool get isCapturing => _sensorManager.isCapturing;
  Duration get captureDuration => _sensorManager.captureDuration;
  int get totalSampleCount => _sensorManager.totalSampleCount;
  bool get barometerAvailable => _sensorManager.barometerAvailable;
  bool get lightSensorAvailable => _sensorManager.lightSensorAvailable;
  bool get microphoneAvailable => _sensorManager.microphoneAvailable;
  bool get permissionPermanentlyDenied =>
      _sensorManager.permissionPermanentlyDenied;
  String get locationErrorMessage => _sensorManager.locationErrorMessage;
  String get microphoneErrorMessage => _sensorManager.microphoneErrorMessage;

  int get pendingQueueCount => _pendingQueueCount;
  bool get isSyncing => _isSyncing;

  SensorProvider() {
    _sensorManager.onReadingsUpdated = notifyListeners;
    _initOfflineSync();
  }

  Future<void> _initOfflineSync() async {
    await _refreshPendingQueueCount();

    // Auto-sync queued offline readings on startup if online
    try {
      final status = await Connectivity().checkConnectivity();
      if (!status.contains(ConnectivityResult.none) && _pendingQueueCount > 0) {
        unawaited(syncPendingQueue());
      }
    } catch (_) {}

    // Automatically sync whenever connectivity is restored
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      if (!results.contains(ConnectivityResult.none) && _pendingQueueCount > 0) {
        unawaited(syncPendingQueue());
      }
    });
  }

  Future<bool> startCapturing() async {
    final started = await _sensorManager.startCapturing();
    notifyListeners();
    return started;
  }

  Future<void> stopCapturing() async {
    await _sensorManager.stopCapturing();
    notifyListeners();
  }

  void resetSession() {
    _sensorManager.resetSession();
    notifyListeners();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _sensorManager.dispose();
    super.dispose();
  }

  Future<void> _refreshPendingQueueCount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_cachedDataKey) ?? const [];
      if (_pendingQueueCount != list.length) {
        _pendingQueueCount = list.length;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Submits averaged environmental readings to Supabase (or caches locally if offline).
  /// Points (+10) are awarded atomically via the database trigger `trg_award_points_on_insert`.
  Future<Map<String, dynamic>> submitDataAndAwardPoints({
    required String userId,
    String? submittedByName,
    required double latitude,
    required double longitude,
    double? altitude,
    double? gpsAccuracy,
    double? pressure,
    double? noiseLevel,
    int? lightIntensity,
    int sampleCount = 1,
    required DateTime timestamp,
  }) async {
    final payload = <String, dynamic>{
      'userId': userId,
      'submittedByName': submittedByName ?? 'Anonymous',
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'gpsAccuracy': gpsAccuracy,
      'pressure': pressure,
      'noiseLevel': noiseLevel,
      'lightIntensity': lightIntensity,
      'sampleCount': sampleCount,
      'timestamp': timestamp.toUtc().toIso8601String(),
    };

    final connectivityResult = await Connectivity().checkConnectivity();
    if (connectivityResult.contains(ConnectivityResult.none)) {
      final cached = await _cacheDataLocally(payload);
      if (cached) {
        return {
          'success': true,
          'message':
              'Saved offline. Your reading will sync automatically when back online.',
          'wasCached': true,
        };
      }
      return {'success': false, 'error': 'Failed to cache data locally.'};
    }

    final result = await _submitDataOnline(payload);
    if (result['success'] == true) {
      unawaited(syncPendingQueue());
      return result;
    }

    // If online upload failed due to transient network error, cache it safely!
    final cached = await _cacheDataLocally(payload);
    if (cached) {
      return {
        'success': true,
        'message':
            'Network issue detected — reading saved to offline queue and will retry automatically.',
        'wasCached': true,
      };
    }
    return result;
  }

  Future<Map<String, dynamic>> _submitDataOnline(
    Map<String, dynamic> payload,
  ) async {
    final fullRow = <String, dynamic>{
      'author_id': payload['userId'],
      'submitted_by_name': payload['submittedByName'] ?? 'Anonymous',
      'latitude': payload['latitude'],
      'longitude': payload['longitude'],
      'altitude': payload['altitude'],
      'gps_accuracy': payload['gpsAccuracy'],
      'pressure': payload['pressure'],
      'noise_level': payload['noiseLevel'],
      'light_intensity': payload['lightIntensity'],
      'sample_count': payload['sampleCount'] ?? 1,
      'timestamp': payload['timestamp'],
    };

    try {
      final response = await _supabase
          .from('data_points')
          .insert(fullRow)
          .select('id')
          .single();

      return {
        'success': true,
        'message': 'Reading submitted! +10 EcoPoints awarded.',
        'data_id': response['id'],
      };
    } on PostgrestException catch (e) {
      // Backward compatibility if optional columns haven't been migrated yet
      if (e.code == '42703' || e.message.contains('column')) {
        try {
          final minimalRow = <String, dynamic>{
            'author_id': payload['userId'],
            'latitude': payload['latitude'],
            'longitude': payload['longitude'],
            'pressure': payload['pressure'],
            'noise_level': payload['noiseLevel'],
            'light_intensity': payload['lightIntensity'],
            'timestamp': payload['timestamp'],
          };
          final response = await _supabase
              .from('data_points')
              .insert(minimalRow)
              .select('id')
              .single();
          return {
            'success': true,
            'message': 'Reading submitted successfully!',
            'data_id': response['id'],
          };
        } catch (fallbackErr) {
          return {
            'success': false,
            'error': 'Submission failed: $fallbackErr',
          };
        }
      }
      return {'success': false, 'error': e.message};
    } catch (e) {
      return {'success': false, 'error': 'Submission failed: $e'};
    }
  }

  Future<bool> _cacheDataLocally(Map<String, dynamic> dataToCache) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedListJson =
          List<String>.from(prefs.getStringList(_cachedDataKey) ?? const []);
      cachedListJson.add(jsonEncode(dataToCache));
      final ok = await prefs.setStringList(_cachedDataKey, cachedListJson);
      if (ok) {
        _pendingQueueCount = cachedListJson.length;
        notifyListeners();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Syncs all pending offline readings with a concurrency lock to prevent duplicates.
  /// Returns the number of records successfully uploaded.
  Future<int> syncPendingQueue() async {
    if (_isSyncing) return 0;

    final connectivity = await Connectivity().checkConnectivity();
    if (connectivity.contains(ConnectivityResult.none)) return 0;

    _isSyncing = true;
    notifyListeners();

    int uploadedCount = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedListJson = prefs.getStringList(_cachedDataKey);
      if (cachedListJson == null || cachedListJson.isEmpty) {
        _pendingQueueCount = 0;
        return 0;
      }

      final List<String> remaining = [];
      for (final itemJson in cachedListJson) {
        try {
          final payload = jsonDecode(itemJson) as Map<String, dynamic>;
          final result = await _submitDataOnline(payload);
          if (result['success'] == true) {
            uploadedCount++;
          } else {
            remaining.add(itemJson);
          }
        } catch (_) {
          // Drop malformed entry rather than blocking queue forever
        }
      }

      if (remaining.isEmpty) {
        await prefs.remove(_cachedDataKey);
      } else {
        await prefs.setStringList(_cachedDataKey, remaining);
      }
      _pendingQueueCount = remaining.length;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }

    return uploadedCount;
  }

  /// Pure helper for testing offline queue JSON round-trip serialization.
  @visibleForTesting
  static Map<String, dynamic> serializeQueueItem(SensorReadings readings, String userId) {
    return {
      'userId': userId,
      'latitude': readings.latitude,
      'longitude': readings.longitude,
      'altitude': readings.altitude,
      'gpsAccuracy': readings.gpsAccuracy,
      'pressure': readings.pressure,
      'noiseLevel': readings.noiseLevel,
      'lightIntensity': readings.lightIntensity,
      'sampleCount': readings.sampleCount,
      'timestamp': readings.timestamp.toUtc().toIso8601String(),
    };
  }
}
