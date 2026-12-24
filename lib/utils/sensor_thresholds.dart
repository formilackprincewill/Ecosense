// lib/utils/sensor_thresholds.dart
import 'package:flutter/material.dart';

/// Shared environmental classification thresholds, labels, and contrast-safe colors
/// standardized on Air Pressure (hPa), Noise Level (dB SPL), and Light Intensity (lux).
class SensorThresholds {
  static Color adaptForBrightness(Color lightColor, Brightness brightness) {
    if (brightness == Brightness.light) return lightColor;
    final hsl = HSLColor.fromColor(lightColor);
    // Boost lightness in Dark Mode so tinted pills maintain WCAG AA contrast
    final boostedLightness = hsl.lightness < 0.68 ? 0.72 : hsl.lightness;
    return hsl.withLightness(boostedLightness).toColor();
  }

  // --- Air Pressure (hPa) ---
  static String pressureGrade(double? pressure) {
    if (pressure == null) return 'Unavailable';
    if (pressure < 1000) return 'Low (Stormy)';
    if (pressure <= 1020) return 'Normal';
    return 'High (Clear)';
  }

  static Color pressureColor(
    double? pressure, {
    Brightness brightness = Brightness.light,
  }) {
    if (pressure == null) {
      return brightness == Brightness.dark ? Colors.grey.shade400 : Colors.grey;
    }
    final Color base;
    if (pressure < 1000) {
      base = const Color(0xFF1565C0); // Deep Blue
    } else if (pressure <= 1020) {
      base = const Color(0xFF2E7D32); // Eco Green
    } else {
      base = const Color(0xFFEF6C00); // Warm Amber/Orange
    }
    return adaptForBrightness(base, brightness);
  }

  // --- Noise Level (dB SPL) ---
  static String noiseGrade(double? noise) {
    if (noise == null) return 'Unavailable';
    if (noise < 45) return 'Quiet';
    if (noise < 65) return 'Moderate';
    if (noise < 80) return 'Loud';
    return 'Hazardous';
  }

  static Color noiseColor(
    double? noise, {
    Brightness brightness = Brightness.light,
  }) {
    if (noise == null) {
      return brightness == Brightness.dark ? Colors.grey.shade400 : Colors.grey;
    }
    final Color base;
    if (noise < 45) {
      base = const Color(0xFF2E7D32); // Green
    } else if (noise < 65) {
      base = const Color(0xFFF9A825); // Amber
    } else if (noise < 80) {
      base = const Color(0xFFEF6C00); // Orange
    } else {
      base = const Color(0xFFC62828); // Red
    }
    return adaptForBrightness(base, brightness);
  }

  // --- Light Intensity (lux) ---
  static String lightGrade(int? lux) {
    if (lux == null) return 'Unavailable';
    if (lux < 50) return 'Dark';
    if (lux < 250) return 'Dim Indoor';
    if (lux < 1000) return 'Well-Lit';
    if (lux < 10000) return 'Bright';
    return 'Direct Sun';
  }

  static Color lightColor(
    int? lux, {
    Brightness brightness = Brightness.light,
  }) {
    if (lux == null) {
      return brightness == Brightness.dark ? Colors.grey.shade400 : Colors.grey;
    }
    final Color base;
    if (lux < 50) {
      base = const Color(0xFF546E7A); // Blue-Grey
    } else if (lux < 250) {
      base = const Color(0xFF0288D1); // Light Blue
    } else if (lux < 1000) {
      base = const Color(0xFF2E7D32); // Green
    } else if (lux < 10000) {
      base = const Color(0xFFF9A825); // Amber
    } else {
      base = const Color(0xFFEF6C00); // Orange
    }
    return adaptForBrightness(base, brightness);
  }

  /// Context-aware trend color with Dark Mode contrast adaptation.
  static Color trendColor(
    String metric,
    String trend, {
    Brightness brightness = Brightness.light,
  }) {
    if (trend == 'Stable') {
      return brightness == Brightness.dark
          ? Colors.blueGrey.shade200
          : Colors.blueGrey;
    }
    final Color base;
    if (metric == 'noise') {
      base = trend == 'Increasing'
          ? const Color(0xFFC62828)
          : const Color(0xFF2E7D32);
    } else {
      base = trend == 'Increasing'
          ? const Color(0xFF0277BD)
          : const Color(0xFF6A1B9A);
    }
    return adaptForBrightness(base, brightness);
  }

  static String trendArrow(String trend) {
    switch (trend) {
      case 'Increasing':
        return '↑ ';
      case 'Decreasing':
        return '↓ ';
      default:
        return '→ ';
    }
  }
}
