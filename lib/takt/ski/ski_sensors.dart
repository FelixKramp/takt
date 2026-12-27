// Feature 21 – Plattform-Bridge zu den nativen Handy-Sensoren (TaktSkiSensors.kt).
// 0 % Stromverbrauch außerhalb laufender Ski-/Snowboard-Workouts.

import 'package:flutter/services.dart';

import 'ski_imu.dart';

class SkiSensorCapabilities {
  final bool hasAccel;
  final bool hasGyro;
  final bool hasBarometer;

  const SkiSensorCapabilities({
    this.hasAccel = false,
    this.hasGyro = false,
    this.hasBarometer = false,
  });

  bool get any => hasAccel || hasGyro || hasBarometer;
}

class TaktSkiSensors {
  static const _events = EventChannel('takt/ski_sensors');
  static const _info = MethodChannel('takt/ski_sensors_info');

  /// Fragt die verfügbaren Sensoren ab. Auf Plattformen ohne Kanal (Tests, iOS)
  /// ehrlich alles `false`.
  static Future<SkiSensorCapabilities> capabilities() async {
    try {
      final res = await _info.invokeMapMethod<String, dynamic>('capabilities');
      if (res == null) return const SkiSensorCapabilities();
      return SkiSensorCapabilities(
        hasAccel: res['accel'] == true,
        hasGyro: res['gyro'] == true,
        hasBarometer: res['barometer'] == true,
      );
    } catch (_) {
      return const SkiSensorCapabilities();
    }
  }

  /// Streamt kombinierte Sensor-Pakete (~25 Hz Accel/Gyro/Gravity, ~2 Hz Baro).
  static Stream<SkiImuFrame> stream() {
    return _events.receiveBroadcastStream().map(_decode).where((e) => e != null).cast<SkiImuFrame>();
  }

  static SkiImuFrame? _decode(dynamic raw) {
    if (raw is! List || raw.length < 11) return null;
    double? d(int i) => (raw[i] as num?)?.toDouble();
    final ts = (raw[0] as num?)?.toInt();
    if (ts == null) return null;
    return SkiImuFrame(
      tsMs: ts,
      ax: d(1),
      ay: d(2),
      az: d(3),
      gx: d(4),
      gy: d(5),
      gz: d(6),
      gravX: d(7),
      gravY: d(8),
      gravZ: d(9),
      pressureHpa: d(10),
    );
  }
}
