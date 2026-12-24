// lib/services/sensor_manager.dart
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:light/light.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../models/sensor_readings.dart';

class SensorManager {
  StreamSubscription<int>? _lightSubscription;
  StreamSubscription<BarometerEvent>? _barometerSubscription;
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<Uint8List>? _audioStreamSubscription;
  StreamController<Uint8List>? _audioStreamController;
  Timer? _uiThrottleTimer;
  Timer? _durationTimer;

  final FlutterSoundRecorder _audioRecorder = FlutterSoundRecorder();
  bool _recorderOpened = false;

  // --- Current Live State ---
  SensorReadings _currentReadings = SensorReadings.initial();
  SensorReadings get currentReadings => _currentReadings;

  // --- Rolling Window Buffers for Quality Averaging ---
  final List<double> _pressureSamples = [];
  final List<double> _noiseSamples = [];
  final List<int> _lightSamples = [];
  double? _smoothedDb;

  VoidCallback? onReadingsUpdated;

  bool _isCapturing = false;
  bool get isCapturing => _isCapturing;

  Duration _captureDuration = Duration.zero;
  Duration get captureDuration => _captureDuration;

  // --- Hardware Availability & Diagnostics ---
  bool _barometerAvailable = true;
  bool _lightSensorAvailable = true;
  bool _microphoneAvailable = true;
  bool _permissionPermanentlyDenied = false;
  String _locationErrorMessage = '';
  String _microphoneErrorMessage = '';

  bool get barometerAvailable => _barometerAvailable;
  bool get lightSensorAvailable => _lightSensorAvailable;
  bool get microphoneAvailable => _microphoneAvailable;
  bool get permissionPermanentlyDenied => _permissionPermanentlyDenied;
  String get locationErrorMessage => _locationErrorMessage;
  String get microphoneErrorMessage => _microphoneErrorMessage;

  int get totalSampleCount => max(
        _noiseSamples.length,
        max(_lightSamples.length, _pressureSamples.length),
      );

  /// Returns an averaged, noise-reduced snapshot of all samples collected during
  /// the current or most recent capture session.
  SensorReadings get aggregatedReadings {
    final avgPressure = _pressureSamples.isEmpty
        ? _currentReadings.pressure
        : _pressureSamples.reduce((a, b) => a + b) / _pressureSamples.length;
    final avgNoise = _noiseSamples.isEmpty
        ? _currentReadings.noiseLevel
        : _noiseSamples.reduce((a, b) => a + b) / _noiseSamples.length;
    final avgLight = _lightSamples.isEmpty
        ? _currentReadings.lightIntensity
        : (_lightSamples.reduce((a, b) => a + b) / _lightSamples.length).round();

    return _currentReadings.copyWith(
      pressure: avgPressure != null
          ? double.parse(avgPressure.toStringAsFixed(2))
          : null,
      noiseLevel: avgNoise != null
          ? double.parse(avgNoise.toStringAsFixed(2))
          : null,
      lightIntensity: avgLight,
      sampleCount: max(1, totalSampleCount),
      timestamp: DateTime.now().toUtc(),
    );
  }

  bool _dirty = false;

  /// Computes approximate Sound Pressure Level (dB SPL) from raw 16-bit signed
  /// little-endian PCM bytes using RMS amplitude and a standard mobile calibration offset.
  @visibleForTesting
  static double calculateDecibelsFromPcm16(
    Uint8List buffer, {
    double calibrationOffsetDb = 95.0,
  }) {
    final sampleCount = buffer.length ~/ 2;
    if (sampleCount == 0) return 20.0;

    final byteData = ByteData.sublistView(buffer);
    double sumSquares = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      final sample = byteData.getInt16(i * 2, Endian.little);
      final normalized = sample / 32768.0;
      sumSquares += normalized * normalized;
    }

    final rms = sqrt(sumSquares / sampleCount).clamp(1e-6, 1.0);
    final dbfs = 20.0 * (log(rms) / ln10); // negative value in [-120, 0]
    final dbSpl = dbfs + calibrationOffsetDb;
    return dbSpl.clamp(20.0, 125.0);
  }

  void _updateReadings({
    int? lightIntensity,
    double? noiseLevel,
    double? pressure,
    double? latitude,
    double? longitude,
    double? altitude,
    double? gpsAccuracy,
  }) {
    _currentReadings = _currentReadings.copyWith(
      lightIntensity: lightIntensity,
      noiseLevel: noiseLevel,
      pressure: pressure,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      gpsAccuracy: gpsAccuracy,
      sampleCount: totalSampleCount,
      timestamp: DateTime.now(),
    );
    _dirty = true;
  }

  /// Starts capturing from GPS, microphone (PCM16 RMS), light sensor, and barometer.
  /// Returns `true` if capture started, `false` if required permissions were denied.
  Future<bool> startCapturing() async {
    if (_isCapturing) return true;

    _locationErrorMessage = '';
    _microphoneErrorMessage = '';
    _permissionPermanentlyDenied = false;

    final locationEnabled = await _requestLocationPermission();
    final micEnabled = await _requestMicrophonePermission();

    if (!locationEnabled) {
      onReadingsUpdated?.call();
      return false;
    }

    _isCapturing = true;
    _captureDuration = Duration.zero;
    _pressureSamples.clear();
    _noiseSamples.clear();
    _lightSamples.clear();
    _smoothedDb = null;
    _barometerAvailable = true;
    _lightSensorAvailable = true;
    _microphoneAvailable = micEnabled;
    _currentReadings = SensorReadings.initial();

    // Throttle UI redraws to 4 Hz to prevent excessive rebuilds & battery drain
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_dirty) {
        _dirty = false;
        onReadingsUpdated?.call();
      }
    });

    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isCapturing) {
        _captureDuration += const Duration(seconds: 1);
        onReadingsUpdated?.call();
      }
    });

    // --- 1. Barometer (Atmospheric Pressure in hPa) ---
    try {
      _barometerSubscription = barometerEventStream().listen(
        (BarometerEvent event) {
          if (!_isCapturing) return;
          if (event.pressure > 300 && event.pressure < 1200) {
            _pressureSamples.add(event.pressure);
            _updateReadings(pressure: event.pressure);
          }
        },
        onError: (_) {
          _barometerAvailable = false;
          _dirty = true;
        },
        cancelOnError: true,
      );
    } catch (_) {
      _barometerAvailable = false;
    }

    // --- 2. Ambient Light Sensor (lux) ---
    try {
      _lightSubscription = Light().lightSensorStream.listen(
        (int luxValue) {
          if (!_isCapturing) return;
          if (luxValue >= 0) {
            _lightSamples.add(luxValue);
            _updateReadings(lightIntensity: luxValue);
          }
        },
        onError: (_) {
          _lightSensorAvailable = false;
          _dirty = true;
        },
        cancelOnError: true,
      );
    } catch (_) {
      _lightSensorAvailable = false;
    }

    // --- 3. Microphone (PCM16 RMS dB SPL) with fresh reusable StreamController ---
    if (micEnabled) {
      await _startMicrophoneStream();
    }

    // --- 4. GPS Location (Immediate last-known + fresh fix + continuous stream) ---
    await _startLocationTracking();

    onReadingsUpdated?.call();
    return true;
  }

  Future<void> _startMicrophoneStream() async {
    try {
      await _audioStreamSubscription?.cancel();
      await _audioStreamController?.close();

      _audioStreamController = StreamController<Uint8List>.broadcast();
      _audioStreamSubscription = _audioStreamController!.stream.listen((buffer) {
        if (!_isCapturing || buffer.isEmpty) return;
        final rawDb = calculateDecibelsFromPcm16(buffer);
        // Exponential moving average for smooth meter reading
        _smoothedDb = _smoothedDb == null
            ? rawDb
            : (_smoothedDb! * 0.65) + (rawDb * 0.35);
        _noiseSamples.add(_smoothedDb!);
        _updateReadings(noiseLevel: _smoothedDb);
      });

      if (!_recorderOpened) {
        await _audioRecorder.openRecorder();
        _recorderOpened = true;
      }

      await _audioRecorder.setSubscriptionDuration(
        const Duration(milliseconds: 200),
      );

      await _audioRecorder.startRecorder(
        toStream: _audioStreamController!.sink,
        codec: Codec.pcm16,
        numChannels: 1,
        sampleRate: 16000,
      );
    } catch (e) {
      _microphoneAvailable = false;
      _microphoneErrorMessage = 'Unable to start microphone sensor.';
      if (kDebugMode) {
        debugPrint('SensorManager microphone error: $e');
      }
    }
  }

  Future<void> _startLocationTracking() async {
    // 1. Instant last-known position so stationary users don't see (0, 0)
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (_isCapturing && lastKnown != null) {
        _updateReadings(
          latitude: lastKnown.latitude,
          longitude: lastKnown.longitude,
          altitude: lastKnown.altitude,
          gpsAccuracy: lastKnown.accuracy,
        );
      }
    } catch (_) {}

    // 2. Active high-accuracy fix (works even when user is standing still)
    unawaited(
      Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      ).then((pos) {
        if (_isCapturing) {
          _updateReadings(
            latitude: pos.latitude,
            longitude: pos.longitude,
            altitude: pos.altitude,
            gpsAccuracy: pos.accuracy,
          );
        }
      }).catchError((_) {}),
    );

    // 3. Continuous refinement stream
    try {
      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen(
        (Position position) {
          if (!_isCapturing) return;
          _updateReadings(
            latitude: position.latitude,
            longitude: position.longitude,
            altitude: position.altitude,
            gpsAccuracy: position.accuracy,
          );
        },
        onError: (error) {
          if (error is LocationServiceDisabledException) {
            _locationErrorMessage =
                'Location services were disabled. Please enable GPS.';
          } else if (error is PermissionDeniedException) {
            _locationErrorMessage = 'Location permission was denied.';
          } else {
            _locationErrorMessage = 'Unable to update GPS location.';
          }
          _dirty = true;
        },
      );
    } catch (_) {
      _locationErrorMessage = 'GPS stream unavailable.';
    }
  }

  /// Stops all active sensors cleanly and preserves aggregated readings for review/submission.
  Future<void> stopCapturing() async {
    if (!_isCapturing) return;

    _isCapturing = false;
    _uiThrottleTimer?.cancel();
    _uiThrottleTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;

    await _barometerSubscription?.cancel();
    await _lightSubscription?.cancel();
    await _positionSubscription?.cancel();
    await _audioStreamSubscription?.cancel();

    _barometerSubscription = null;
    _lightSubscription = null;
    _positionSubscription = null;
    _audioStreamSubscription = null;

    try {
      if (_audioRecorder.isRecording) {
        await _audioRecorder.stopRecorder();
      }
      if (_recorderOpened) {
        await _audioRecorder.closeRecorder();
        _recorderOpened = false;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('SensorManager stop recorder error: $e');
      }
    }

    await _audioStreamController?.close();
    _audioStreamController = null;

    // Snap currentReadings to aggregated values for review before submit
    _currentReadings = aggregatedReadings;
    onReadingsUpdated?.call();
  }

  /// Clears captured readings after discarding or submitting.
  void resetSession() {
    _pressureSamples.clear();
    _noiseSamples.clear();
    _lightSamples.clear();
    _smoothedDb = null;
    _captureDuration = Duration.zero;
    _currentReadings = SensorReadings.initial();
    onReadingsUpdated?.call();
  }

  /// Reverse-geocodes coordinates via OpenStreetMap Nominatim with generic app User-Agent.
  Future<String> getCityFromOSM(double lat, double lon) async {
    final url = Uri.parse(
      'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=12&addressdetails=1',
    );

    try {
      final response = await http.get(
        url,
        headers: const {'User-Agent': 'EcoSense-Mobile/1.0 (environmental-sensing-app)'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final address = data['address'] as Map<String, dynamic>?;
        if (address != null) {
          return (address['city'] ??
                  address['town'] ??
                  address['village'] ??
                  address['suburb'] ??
                  address['state'] ??
                  'Unknown Location')
              .toString();
        }
      }
      return 'Unknown Location';
    } catch (_) {
      return 'Unknown Location';
    }
  }

  Future<bool> _requestLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _locationErrorMessage =
          'Location services are turned off. Please enable GPS in your device settings.';
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _locationErrorMessage =
            'Location permission is required to tag environmental readings.';
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _permissionPermanentlyDenied = true;
      _locationErrorMessage =
          'Location permission is permanently denied. Enable it in App Settings.';
      return false;
    }

    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  Future<bool> _requestMicrophonePermission() async {
    final status = await Permission.microphone.request();
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied) {
      _permissionPermanentlyDenied = true;
      _microphoneErrorMessage =
          'Microphone permission is permanently denied. Noise capture is disabled.';
    } else {
      _microphoneErrorMessage =
          'Microphone permission was denied. Noise capture is disabled.';
    }
    return false;
  }

  void dispose() {
    unawaited(stopCapturing());
  }
}
