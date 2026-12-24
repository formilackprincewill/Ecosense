import 'dart:math';
import 'dart:typed_data';

import 'package:ecosense/app_theme.dart';
import 'package:ecosense/models/analytics_models.dart';
import 'package:ecosense/models/data_point.dart';
import 'package:ecosense/models/sensor_readings.dart';
import 'package:ecosense/providers/sensor_provider.dart';
import 'package:ecosense/screens/onboarding.dart';
import 'package:ecosense/services/analytics_api_service.dart';
import 'package:ecosense/services/data_service.dart';
import 'package:ecosense/services/sensor_manager.dart';
import 'package:ecosense/utils/sensor_thresholds.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _generateSinePcm16(double amplitudeFraction, {int samples = 1024}) {
  final byteData = ByteData(samples * 2);
  for (int i = 0; i < samples; i++) {
    final val = (sin(2 * pi * i / 32) * amplitudeFraction * 32767).round();
    byteData.setInt16(i * 2, val.clamp(-32768, 32767), Endian.little);
  }
  return byteData.buffer.asUint8List();
}

void main() {
  group('SensorManager PCM16 dB SPL calculation', () {
    test('silence maps to minimum floor (20 dB)', () {
      final silence = Uint8List(512);
      final db = SensorManager.calculateDecibelsFromPcm16(silence);
      expect(db, equals(20.0));
    });

    test('louder PCM16 sine wave produces higher positive dB SPL', () {
      final quiet = _generateSinePcm16(0.01);
      final loud = _generateSinePcm16(0.5);

      final quietDb = SensorManager.calculateDecibelsFromPcm16(quiet);
      final loudDb = SensorManager.calculateDecibelsFromPcm16(loud);

      expect(quietDb, greaterThan(30.0));
      expect(loudDb, greaterThan(quietDb));
      expect(loudDb, lessThanOrEqualTo(125.0));
    });
  });

  group('DataPoint parsing & Air Pressure standardization', () {
    test('parses standardized Supabase row with joined users.display_name', () {
      final dp = DataPoint.fromJson({
        'id': 'dp-1',
        'author_id': 'user-1',
        'users': {'display_name': 'Ada Lovelace'},
        'latitude': 4.153,
        'longitude': 9.279,
        'pressure': 1012.4,
        'noise_level': 54.2,
        'light_intensity': 420,
        'sample_count': 12,
        'timestamp': '2026-12-20T10:00:00Z',
        'created_at': '2026-12-20T10:00:01Z',
      });

      expect(dp.dataId, 'dp-1');
      expect(dp.userId, 'user-1');
      expect(dp.submittedByName, 'Ada Lovelace');
      expect(dp.pressure, closeTo(1012.4, 0.01));
      expect(dp.noiseLevel, closeTo(54.2, 0.01));
      expect(dp.lightIntensity, 420);
      expect(dp.sampleCount, 12);
    });

    test('gracefully falls back to legacy air_quality column', () {
      final dp = DataPoint.fromJson({
        'id': 'legacy-1',
        'author_id': 'u-2',
        'submittedByName': 'Legacy User',
        'latitude': 1.0,
        'longitude': 2.0,
        'air_quality': 1009,
        'timestamp': '2026-01-01T00:00:00Z',
      });

      expect(dp.pressure, equals(1009.0));
      expect(dp.submittedByName, equals('Legacy User'));
    });
  });

  group('AnalyticsApiService local statistical & OLS engine', () {
    test('computes accurate summary, increasing trend, time series, and spatial groups', () {
      final rows = [
        SensorData(
          userId: 'u1',
          submittedByName: 'Alice',
          readings: SensorReadings(
            latitude: 4.151,
            longitude: 9.281,
            pressure: 1010.0,
            noiseLevel: 40.0,
            lightIntensity: 200,
            timestamp: DateTime.utc(2026, 12, 18, 9),
          ),
        ),
        SensorData(
          userId: 'u2',
          submittedByName: 'Bob',
          readings: SensorReadings(
            latitude: 4.152,
            longitude: 9.282,
            pressure: 1012.0,
            noiseLevel: 50.0,
            lightIntensity: 400,
            timestamp: DateTime.utc(2026, 12, 19, 9),
          ),
        ),
        SensorData(
          userId: 'u1',
          submittedByName: 'Alice',
          readings: SensorReadings(
            latitude: 4.153,
            longitude: 9.283,
            pressure: 1014.0,
            noiseLevel: 60.0,
            lightIntensity: 600,
            timestamp: DateTime.utc(2026, 12, 20, 9),
          ),
        ),
      ];

      final result = AnalyticsApiService.computeLocalAnalytics(rows);

      expect(result.totalRecords, 3);
      expect(result.isLocalFallback, isTrue);
      expect(result.noise.average, closeTo(50.0, 0.01));
      expect(result.noise.min, 40.0);
      expect(result.noise.max, 60.0);
      expect(result.predictions.noiseTrend, 'Increasing');
      expect(result.predictions.nextNoise, closeTo(70.0, 0.01));
      expect(result.predictions.pressureTrend, 'Increasing');
      expect(result.timeSeries.length, 3);
      expect(result.locationInsights.length, 1);
      expect(result.locationInsights.first.recordCount, 3);
    });

    test('handles empty dataset without throwing', () {
      final result = AnalyticsApiService.computeLocalAnalytics(const []);
      expect(result.totalRecords, 0);
      expect(result.timeSeries, isEmpty);
      expect(result.locationInsights, isEmpty);
    });
  });

  group('Geospatial Haversine & Offline Queue Serialization', () {
    test('Haversine distance is 0 for identical coordinates and accurate across distance', () {
      expect(DataService.haversineDistanceKm(4.15, 9.28, 4.15, 9.28), closeTo(0.0, 1e-6));
      // Approx distance from Douala (4.0511, 9.7679) to Buea (4.1593, 9.2435) ~ 59 km
      final km = DataService.haversineDistanceKm(4.0511, 9.7679, 4.1593, 9.2435);
      expect(km, inInclusiveRange(55.0, 64.0));
    });

    test('offline queue item round-trips SensorReadings fields accurately', () {
      final reading = SensorReadings(
        latitude: 4.153,
        longitude: 9.279,
        pressure: 1013.2,
        noiseLevel: 48.5,
        lightIntensity: 350,
        sampleCount: 8,
        timestamp: DateTime.utc(2026, 12, 20, 12),
      );
      final map = SensorProvider.serializeQueueItem(reading, 'user-xyz');
      expect(map['userId'], 'user-xyz');
      expect(map['pressure'], 1013.2);
      expect(map['sampleCount'], 8);
    });
  });

  group('SensorThresholds classifications', () {
    test('grades pressure, noise, and light accurately', () {
      expect(SensorThresholds.pressureGrade(995), 'Low (Stormy)');
      expect(SensorThresholds.pressureGrade(1013), 'Normal');
      expect(SensorThresholds.pressureGrade(1028), 'High (Clear)');

      expect(SensorThresholds.noiseGrade(35), 'Quiet');
      expect(SensorThresholds.noiseGrade(55), 'Moderate');
      expect(SensorThresholds.noiseGrade(72), 'Loud');
      expect(SensorThresholds.noiseGrade(88), 'Hazardous');

      expect(SensorThresholds.lightGrade(20), 'Dark');
      expect(SensorThresholds.lightGrade(500), 'Well-Lit');
    });
  });

  group('Widget tests', () {
    testWidgets('OnboardingScreen advances through pages and invokes onCompleted', (tester) async {
      SharedPreferences.setMockInitialValues({});
      bool completed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: OnboardingScreen(onCompleted: () => completed = true),
        ),
      );

      expect(find.text('Welcome to EcoSense'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Real-Time Mobile Sensing'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Get Started'), findsOneWidget);
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(OnboardingScreen.seenKey), isTrue);
    });
  });
}
