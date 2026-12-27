// Feature 21 – Reine IMU- & Barometer-Signalverarbeitung für Ski/Snowboard.
//
// Lageunabhängig in der Jackentasche:
//   - Gravitationsvektor `ĝ` (aus Android TYPE_GRAVITY oder Tiefpass auf Accel)
//   - Erd-vertikale Drehrate `ω_yaw = ω · ĝ` (Links = positiv, Rechts = negativ)
//   - Kurvenradius `R = v / |ω_eff|` (nur bei aktivem Abfahrts-Tempo ≥ 3,5 m/s)
//   - Schräglage `θ = atan(v · |ω_eff| / g)`
//   - Freifall-Sprungerkennung (`|a| < 0,35 g` für ≥ 0,25 s + Landung ≥ 1,8 g)
//   - Barometer-Höhendelta (ISA-Formel)

import 'dart:math' as math;

import 'ski_models.dart';

const double kGravityMps2 = 9.80665;

/// Ein rohes Sensor-Paket vom Handy (ca. 25 Hz).
class SkiImuFrame {
  final int tsMs;
  final double? ax, ay, az; // m/s² (mit Gravitation)
  final double? gx, gy, gz; // rad/s
  final double? gravX, gravY, gravZ; // m/s² (Android TYPE_GRAVITY, optional)
  final double? pressureHpa; // Barometer in hPa (optional)

  const SkiImuFrame({
    required this.tsMs,
    this.ax,
    this.ay,
    this.az,
    this.gx,
    this.gy,
    this.gz,
    this.gravX,
    this.gravY,
    this.gravZ,
    this.pressureHpa,
  });
}

/// Deterministischer Prozessor für Live-Betrieb und Unit-Tests.
class SkiImuProcessor {
  bool _hasAccel = false;
  bool _hasGyro = false;
  bool _hasBarometer = false;

  // Tiefpass-Gravitationsschätzung (Fallback, falls TYPE_GRAVITY fehlt).
  double? _estGx, _estGy, _estGz;

  // Tiefpass-gefilterte Werte
  double? _yawFilt;
  double? _gSmooth;
  int? _lastTsMs;

  // Aktiver Schwung
  bool _inTurn = false;
  SkiTurnDirection _turnDir = SkiTurnDirection.left;
  int _turnStartMs = 0;
  double _turnAngleRad = 0;
  double _turnPeakYaw = 0;
  double _turnPeakG = 0;
  final List<({double yaw, double? speed})> _turnSamples = [];

  // Sprung-Erkennung (Freifall → Landung)
  int? _freefallStartMs;
  int? _pendingLandingUntilMs;
  double _pendingAirtimeSec = 0;
  int _pendingJumpTsMs = 0;
  int _lastJumpTsMs = 0;

  // Barometer-Anker
  double? _baroAnchorHpa;
  double? _lastBaroDeltaM;

  // 1-Hz-Verdichtung
  int? _secBucket;
  double? _secPeakG;
  double? _secBaroDeltaM;

  // Gesammelte Ergebnisse
  final List<SkiTurn> _turns = [];
  final List<SkiJump> _jumps = [];
  final List<SkiSecondSample> _samples = [];
  double? _sessionMaxG;

  bool get hasAccel => _hasAccel;
  bool get hasGyro => _hasGyro;
  bool get hasBarometer => _hasBarometer;
  double? get lastBaroDeltaM => _lastBaroDeltaM;
  double? get sessionMaxG => _sessionMaxG;
  int get turnCount => _turns.length;
  int get jumpCount => _jumps.length;
  SkiTurn? get lastTurn => _turns.isEmpty ? null : _turns.last;

  /// Berechnet das relative Höhendelta in Metern aus Luftdruck [hpa] gegenüber
  /// Referenzdruck [anchorHpa] (Standardatmosphäre).
  static double baroDeltaMeters(double hpa, double anchorHpa) {
    if (hpa <= 0 || anchorHpa <= 0) return 0;
    return 44330.0 * (1.0 - math.pow(hpa / anchorHpa, 1.0 / 5.255));
  }

  /// Verarbeitet ein Sensor-Paket.
  /// [speedMps] und [isDownhill] kommen vom GPS-/Phasen-Tracker.
  void addFrame(
    SkiImuFrame f, {
    double? speedMps,
    bool isDownhill = false,
  }) {
    final dtSec = _lastTsMs == null
        ? 0.04
        : ((f.tsMs - _lastTsMs!) / 1000.0).clamp(0.005, 0.5);
    _lastTsMs = f.tsMs;

    // 1) Barometer
    final p = f.pressureHpa;
    if (p != null && p.isFinite && p >= 450 && p <= 1100) {
      _hasBarometer = true;
      _baroAnchorHpa ??= p;
      final delta = baroDeltaMeters(p, _baroAnchorHpa!);
      // Leicht glätten gegen Windböen in der Jacke.
      _lastBaroDeltaM = _lastBaroDeltaM == null
          ? delta
          : _lastBaroDeltaM! + 0.25 * (delta - _lastBaroDeltaM!);
      _secBaroDeltaM = _lastBaroDeltaM;
    }

    // 2) Beschleunigung + Gravitation
    double? rawG;
    if (f.ax != null && f.ay != null && f.az != null) {
      final ax = f.ax!, ay = f.ay!, az = f.az!;
      if (ax.isFinite && ay.isFinite && az.isFinite) {
        _hasAccel = true;
        final mag = math.sqrt(ax * ax + ay * ay + az * az);
        rawG = mag / kGravityMps2;
        // Tiefpass für Carving-Belastung (~2 Hz) — dämpft Pistenrattern.
        final gAlpha = (dtSec / (0.08 + dtSec)).clamp(0.05, 0.5);
        _gSmooth = _gSmooth == null
            ? rawG
            : _gSmooth! + gAlpha * (rawG - _gSmooth!);

        // Gravitations-Fallback über langsamen Tiefpass (~0,6 s).
        final gravAlpha = (dtSec / (0.6 + dtSec)).clamp(0.02, 0.25);
        if (_estGx == null) {
          _estGx = ax;
          _estGy = ay;
          _estGz = az;
        } else {
          _estGx = _estGx! + gravAlpha * (ax - _estGx!);
          _estGy = _estGy! + gravAlpha * (ay - _estGy!);
          _estGz = _estGz! + gravAlpha * (az - _estGz!);
        }

        if (isDownhill && _gSmooth != null) {
          final clampedG = _gSmooth!.clamp(0.0, 6.0);
          if (_sessionMaxG == null || clampedG > _sessionMaxG!) {
            _sessionMaxG = clampedG;
          }
          if (_secPeakG == null || clampedG > _secPeakG!) {
            _secPeakG = clampedG;
          }
        }
      }
    }

    // Einheits-Gravitationsvektor (bevorzugt Android TYPE_GRAVITY).
    double? ux, uy, uz;
    if (f.gravX != null && f.gravY != null && f.gravZ != null) {
      final gm = math.sqrt(
        f.gravX! * f.gravX! + f.gravY! * f.gravY! + f.gravZ! * f.gravZ!,
      );
      if (gm > 1.0) {
        ux = f.gravX! / gm;
        uy = f.gravY! / gm;
        uz = f.gravZ! / gm;
      }
    }
    if (ux == null && _estGx != null) {
      final gm = math.sqrt(
        _estGx! * _estGx! + _estGy! * _estGy! + _estGz! * _estGz!,
      );
      if (gm > 1.0) {
        ux = _estGx! / gm;
        uy = _estGy! / gm;
        uz = _estGz! / gm;
      }
    }

    // 3) Gyroskop → lageunabhängige Yaw-Drehrate um die Erd-Vertikale
    if (f.gx != null && f.gy != null && f.gz != null && ux != null) {
      final gx = f.gx!, gy = f.gy!, gz = f.gz!;
      if (gx.isFinite && gy.isFinite && gz.isFinite) {
        _hasGyro = true;
        final yaw = gx * ux + gy * uy! + gz * uz!;
        // Tiefpass ~1,2 Hz (τ ≈ 0,13 s): lässt Schwünge (0,2–1,5 Hz) durch,
        // filtert Jacken-Wackeln und Schläge weg.
        final yAlpha = (dtSec / (0.13 + dtSec)).clamp(0.05, 0.5);
        _yawFilt = _yawFilt == null
            ? yaw
            : _yawFilt! + yAlpha * (yaw - _yawFilt!);
        _processTurn(
          f.tsMs,
          dtSec,
          _yawFilt!,
          speedMps: speedMps,
          isDownhill: isDownhill,
        );
      }
    } else if (!isDownhill && _inTurn) {
      _closeTurn(f.tsMs);
    }

    // 4) Freifall- / Sprung-Erkennung
    if (rawG != null) {
      _processJump(
        f.tsMs,
        rawG,
        speedMps: speedMps,
        isDownhill: isDownhill,
      );
    }

    // 5) 1-Hz-Zusammenfassung flushen
    final sec = f.tsMs ~/ 1000;
    if (_secBucket == null) {
      _secBucket = sec;
    } else if (sec > _secBucket!) {
      _flushSecond(_secBucket!);
      _secBucket = sec;
    }
  }

  void _processTurn(
    int tsMs,
    double dtSec,
    double yaw, {
    required double? speedMps,
    required bool isDownhill,
  }) {
    final movingFastEnough =
        isDownhill && speedMps != null && speedMps >= 3.5;
    if (!movingFastEnough) {
      if (_inTurn) _closeTurn(tsMs);
      return;
    }

    const enterThreshold = 0.30; // rad/s (~17°/s)
    const exitThreshold = 0.14; // rad/s (~8°/s)
    final absYaw = yaw.abs();
    final dir = yaw >= 0 ? SkiTurnDirection.left : SkiTurnDirection.right;

    if (!_inTurn) {
      if (absYaw >= enterThreshold) {
        _inTurn = true;
        _turnDir = dir;
        _turnStartMs = tsMs;
        _turnAngleRad = absYaw * dtSec;
        _turnPeakYaw = absYaw;
        _turnPeakG = _gSmooth ?? 0;
        _turnSamples
          ..clear()
          ..add((yaw: absYaw, speed: speedMps));
      }
      return;
    }

    final sameDir = dir == _turnDir;
    final elapsedSec = (tsMs - _turnStartMs) / 1000.0;
    if (!sameDir || absYaw < exitThreshold || elapsedSec > 8.0) {
      _closeTurn(tsMs);
      // Direkter Umkant-Wechsel in die Gegenkurve
      if (!sameDir && absYaw >= enterThreshold) {
        _inTurn = true;
        _turnDir = dir;
        _turnStartMs = tsMs;
        _turnAngleRad = absYaw * dtSec;
        _turnPeakYaw = absYaw;
        _turnPeakG = _gSmooth ?? 0;
        _turnSamples
          ..clear()
          ..add((yaw: absYaw, speed: speedMps));
      }
      return;
    }

    _turnAngleRad += absYaw * dtSec;
    if (absYaw > _turnPeakYaw) _turnPeakYaw = absYaw;
    if (_gSmooth != null && _gSmooth! > _turnPeakG) _turnPeakG = _gSmooth!;
    _turnSamples.add((yaw: absYaw, speed: speedMps));
  }

  void _closeTurn(int endTsMs) {
    _inTurn = false;
    final durSec = (endTsMs - _turnStartMs) / 1000.0;
    // Mindestens 0,45 s, Peak ≥ 0,35 rad/s, mindestens ~22° Drehwinkel.
    if (durSec < 0.45 ||
        durSec > 8.0 ||
        _turnPeakYaw < 0.35 ||
        _turnAngleRad < 0.38) {
      _turnSamples.clear();
      return;
    }

    // Scheitelpunkt-Samples (≥ 50 % der Spitzendrehrate): ergibt für einen
    // konstanten Bogen exakt ω und für einen Sinus-Schwung den Scheitelradius.
    final cutoff = _turnPeakYaw * 0.5;
    var yawSum = 0.0;
    var yawN = 0;
    var vSum = 0.0;
    var vN = 0;
    for (final s in _turnSamples) {
      if (s.yaw < cutoff) continue;
      yawSum += s.yaw;
      yawN++;
      if (s.speed != null && s.speed! >= 3.5) {
        vSum += s.speed!;
        vN++;
      }
    }
    _turnSamples.clear();

    final omegaEff = yawN > 0 ? yawSum / yawN : _turnPeakYaw * 0.75;
    final vApex = vN > 0 ? vSum / vN : null;

    double? radiusM;
    double? leanDeg;
    if (vApex != null && omegaEff > 0.25) {
      final r = vApex / omegaEff;
      if (r.isFinite && r >= 3.0 && r <= 80.0) {
        radiusM = r;
      }
      final lean = math.atan((vApex * omegaEff) / kGravityMps2) * 180.0 / math.pi;
      if (lean.isFinite && lean >= 5.0 && lean <= 72.0) {
        leanDeg = lean;
      }
    }

    _turns.add(SkiTurn(
      tsMs: _turnStartMs + ((endTsMs - _turnStartMs) ~/ 2),
      direction: _turnDir,
      durationSec: durSec,
      peakYawRadS: _turnPeakYaw,
      speedMps: vApex,
      radiusM: radiusM,
      leanDeg: leanDeg,
      peakG: _turnPeakG > 0.5 ? _turnPeakG.clamp(0.5, 6.0) : null,
    ));
  }

  void _processJump(
    int tsMs,
    double rawG, {
    required double? speedMps,
    required bool isDownhill,
  }) {
    final active = isDownhill && speedMps != null && speedMps >= 4.0;
    if (!active) {
      _freefallStartMs = null;
      _pendingLandingUntilMs = null;
      return;
    }

    // Erst Freifall-Status aktualisieren, damit eine scharfe 1-Frame-Landung
    // direkt im ersten Frame nach dem Freifall sofort erkannt wird (P2-2).
    if (rawG < 0.35) {
      _freefallStartMs ??= tsMs;
    } else if (_freefallStartMs != null) {
      final airSec = (tsMs - _freefallStartMs!) / 1000.0;
      if (airSec >= 0.25 && airSec <= 3.0) {
        _pendingAirtimeSec = airSec;
        _pendingJumpTsMs = _freefallStartMs!;
        _pendingLandingUntilMs = tsMs + 450;
      }
      _freefallStartMs = null;
    }

    // Warten auf Landungs-Peak nach erkanntem Freifall
    if (_pendingLandingUntilMs != null) {
      if (tsMs > _pendingLandingUntilMs!) {
        _pendingLandingUntilMs = null;
      } else if (rawG >= 1.8) {
        if (tsMs - _lastJumpTsMs >= 1500) {
          _jumps.add(SkiJump(
            tsMs: _pendingJumpTsMs,
            airtimeSec: _pendingAirtimeSec,
            landingG: rawG.clamp(1.8, 8.0),
          ));
          _lastJumpTsMs = tsMs;
        }
        _pendingLandingUntilMs = null;
      }
    }
  }

  void _flushSecond(int sec) {
    if (_secBaroDeltaM == null && _secPeakG == null) return;
    _samples.add(SkiSecondSample(
      tsMs: sec * 1000,
      baroDeltaM: _secBaroDeltaM,
      peakG: _secPeakG,
    ));
    _secPeakG = null;
    _secBaroDeltaM = null;
  }

  /// Schließt offene Fenster und liefert das kompakte Persistenz-Paket.
  SkiTelemetryData finish() {
    if (_inTurn && _lastTsMs != null) {
      _closeTurn(_lastTsMs!);
    }
    if (_secBucket != null) {
      _flushSecond(_secBucket!);
      _secBucket = null;
    }
    return SkiTelemetryData(
      hasAccel: _hasAccel,
      hasGyro: _hasGyro,
      hasBarometer: _hasBarometer,
      turns: List<SkiTurn>.unmodifiable(_turns),
      jumps: List<SkiJump>.unmodifiable(_jumps),
      samples: List<SkiSecondSample>.unmodifiable(_samples),
    );
  }
}
