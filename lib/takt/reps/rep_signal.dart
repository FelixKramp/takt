// Feature 17: Reine Signalverarbeitung für 3-/6-Achsen-IMU-Wiederholungszählung.
//
// Orientierungsunabhängig (R6): funktioniert an linkem/rechtem Handgelenk und
// Oberarm sowie bei beliebiger Band-Rotation durch:
// 1. Gravity-Separation (EMA ~0,60 Hz) → dynamische Linearbeschleunigung + gVec
// 2. Kippwinkel-Vektor (gHat − gRef) → erfasst selbst langsame Liegestütze/Curls
//    ohne starke lineare Beschleunigungsspitzen
// 3. Vertikal-Komponente entlang gHat (für Kniebeugen / Kreuzheben)
// 4. Separate 3×3-PCA für Accel/Tilt und (optional) driftfrei integrierte
//    3D-Gyro-Rotation — niemals orthogonale Koordinatenräume in einem Vektor
//    mischen; Gyro wird phasen-/vorzeichengleich zum Accel-Kanal gemischt (R3).

import 'dart:math' as math;

import 'exercise_motion_profile.dart';

/// Ein verarbeitetes Sample im internen 25-Hz-Raster.
class ProcessedImuSample {
  const ProcessedImuSample({
    required this.value,
    required this.dynMag,
    required this.tiltMag,
    required this.vertAccel,
    required this.gyroMag,
    required this.rawMag,
    required this.motionRate,
  });

  /// Kombiniertes, bandpass-geglättetes 1D-Rep-Signal (orientierungsunabhängig).
  final double value;

  /// Betrag der dynamischen Linearbeschleunigung (g).
  final double dynMag;

  /// Betrag der Gravitations-Kippung (rad-Näherung, ~0..2).
  final double tiltMag;

  /// Vertikale Linearbeschleunigung entlang der Schwerkraftachse (g).
  final double vertAccel;

  /// Normierter Gyro-Rotations-Betrag (rad, 0 ohne aktiven Gyro).
  final double gyroMag;

  /// Rohe Beschleunigungs-Magnitude |a| (g) für Geh-Erkennung.
  final double rawMag;

  /// Momentane Bewegungsrate aus `|Δa|/dt` + `|ω|` (fällt bei Stillstand
  /// sofort auf 0 ab, unabhängig von langsamen DC-/Referenzfiltern).
  final double motionRate;
}

/// Gleitende, vorzeichenstetige 3D-Hauptachsen-Projektion (Power-Iteration).
class _SlidingPca3 {
  _SlidingPca3({this.windowSize = 90});

  final int windowSize;
  final List<double> _x = [];
  final List<double> _y = [];
  final List<double> _z = [];
  double _pcX = 1, _pcY = 0, _pcZ = 0;
  bool _initialized = false;
  int _tick = 0;

  double pushAndProject(double x, double y, double z) {
    _x.add(x);
    _y.add(y);
    _z.add(z);
    if (_x.length > windowSize) {
      _x.removeAt(0);
      _y.removeAt(0);
      _z.removeAt(0);
    }
    _tick++;
    // Früh und häufig updaten, sobald erste Bewegung anläuft, danach alle 5 Samples.
    if ((!_initialized && _x.length >= 6) || (_tick % 5 == 0 && _x.length >= 12)) {
      _updateAxis();
    }
    if (!_initialized) {
      // Bis genügend Varianz vorliegt: Betrag mit Vorzeichen der größten Komponente
      return x * _pcX + y * _pcY + z * _pcZ;
    }
    return x * _pcX + y * _pcY + z * _pcZ;
  }

  void _updateAxis() {
    final n = _x.length;
    var mx = 0.0, my = 0.0, mz = 0.0;
    for (var i = 0; i < n; i++) {
      mx += _x[i];
      my += _y[i];
      mz += _z[i];
    }
    mx /= n;
    my /= n;
    mz /= n;

    var cxx = 0.0, cxy = 0.0, cxz = 0.0;
    var cyy = 0.0, cyz = 0.0, czz = 0.0;
    for (var i = 0; i < n; i++) {
      final dx = _x[i] - mx;
      final dy = _y[i] - my;
      final dz = _z[i] - mz;
      cxx += dx * dx;
      cxy += dx * dy;
      cxz += dx * dz;
      cyy += dy * dy;
      cyz += dy * dz;
      czz += dz * dz;
    }
    final trace = cxx + cyy + czz;
    if (trace < 1e-5) return;

    // Startvektor aus der Achse mit größter Varianz wählen, damit Power-Iteration
    // nie orthogonal zum dominanten Eigenvektor beginnt.
    double ux, uy, uz;
    if (!_initialized) {
      if (cxx >= cyy && cxx >= czz) {
        ux = 1;
        uy = 0.1;
        uz = 0.1;
      } else if (cyy >= czz) {
        ux = 0.1;
        uy = 1;
        uz = 0.1;
      } else {
        ux = 0.1;
        uy = 0.1;
        uz = 1;
      }
    } else {
      ux = _pcX;
      uy = _pcY;
      uz = _pcZ;
    }

    for (var k = 0; k < 8; k++) {
      final nx = cxx * ux + cxy * uy + cxz * uz;
      final ny = cxy * ux + cyy * uy + cyz * uz;
      final nz = cxz * ux + cyz * uy + czz * uz;
      final norm = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (norm < 1e-9) break;
      ux = nx / norm;
      uy = ny / norm;
      uz = nz / norm;
    }

    if (!_initialized) {
      _pcX = ux;
      _pcY = uy;
      _pcZ = uz;
      _initialized = true;
      return;
    }

    // Vorzeichen-Kontinuität gegen 180°-Sprünge
    if (ux * _pcX + uy * _pcY + uz * _pcZ < 0) {
      ux = -ux;
      uy = -uy;
      uz = -uz;
    }
    const blend = 0.35;
    final bx = _pcX * (1 - blend) + ux * blend;
    final by = _pcY * (1 - blend) + uy * blend;
    final bz = _pcZ * (1 - blend) + uz * blend;
    final bNorm = math.sqrt(bx * bx + by * by + bz * bz);
    if (bNorm > 1e-6) {
      _pcX = bx / bNorm;
      _pcY = by / bNorm;
      _pcZ = bz / bNorm;
    }
  }

  void reset() {
    _x.clear();
    _y.clear();
    _z.clear();
    _pcX = 1;
    _pcY = 0;
    _pcZ = 0;
    _initialized = false;
    _tick = 0;
  }
}

class RepSignalProcessor {
  RepSignalProcessor({
    required MotionProfile profile,
    this.internalRateHz = 25.0,
  }) : _profile = profile;

  final double internalRateHz;
  MotionProfile _profile;

  MotionProfile get profile => _profile;

  void updateProfile(MotionProfile profile) {
    _profile = profile;
  }

  bool _seeded = false;
  double _prevAx = 0, _prevAy = 0, _prevAz = 1;
  double _gravX = 0, _gravY = 0, _gravZ = 1;
  double _refGX = 0, _refGY = 0, _refGZ = 1;

  double _rotX = 0, _rotY = 0, _rotZ = 0;

  double _lpDynX = 0, _lpDynY = 0, _lpDynZ = 0;
  double _lpTiltX = 0, _lpTiltY = 0, _lpTiltZ = 0;
  double _lpRotX = 0, _lpRotY = 0, _lpRotZ = 0;
  double _lpVert = 0;
  double _hpVert = 0;

  final _SlidingPca3 _accelPca = _SlidingPca3(windowSize: 90);
  final _SlidingPca3 _gyroPca = _SlidingPca3(windowSize: 90);
  double _gyroSignCorr = 0.0;

  double _outLp = 0;
  double _outDc = 0;

  double _alphaForCutoff(double cutoffHz) {
    final dt = 1.0 / internalRateHz;
    final rc = 1.0 / (2.0 * math.pi * cutoffHz);
    return dt / (rc + dt);
  }

  /// Verarbeitet ein 25-Hz-Sample `(ax, ay, az)` in `g` und optional
  /// `(gx, gy, gz)` in `deg/s`.
  ProcessedImuSample step({
    required double ax,
    required double ay,
    required double az,
    double? gx,
    double? gy,
    double? gz,
  }) {
    final rawMag = math.sqrt(ax * ax + ay * ay + az * az);
    if (!_seeded) {
      _seeded = true;
      _prevAx = ax;
      _prevAy = ay;
      _prevAz = az;
      _gravX = ax;
      _gravY = ay;
      _gravZ = az;
      final n = math.max(1e-6, rawMag);
      _refGX = ax / n;
      _refGY = ay / n;
      _refGZ = az / n;
    }

    final dAx = ax - _prevAx;
    final dAy = ay - _prevAy;
    final dAz = az - _prevAz;
    _prevAx = ax;
    _prevAy = ay;
    _prevAz = az;
    final accelJerk = math.sqrt(dAx * dAx + dAy * dAy + dAz * dAz) * internalRateHz;

    // 1. Gravity-Separation (~0.60 Hz): trennt dynamische Beschleunigung sauber
    //    von Schwerkraft-Kippung
    final aGrav = _alphaForCutoff(0.60);
    _gravX += aGrav * (ax - _gravX);
    _gravY += aGrav * (ay - _gravY);
    _gravZ += aGrav * (az - _gravZ);

    final gNorm =
        math.max(1e-6, math.sqrt(_gravX * _gravX + _gravY * _gravY + _gravZ * _gravZ));
    final gHatX = _gravX / gNorm;
    final gHatY = _gravY / gNorm;
    final gHatZ = _gravZ / gNorm;

    // 2. Langsamer Orientierungs-Anker (~0.05 Hz) → periodische Kippung um 0
    final aRef = _alphaForCutoff(0.05);
    _refGX += aRef * (gHatX - _refGX);
    _refGY += aRef * (gHatY - _refGY);
    _refGZ += aRef * (gHatZ - _refGZ);
    final refNorm =
        math.max(1e-6, math.sqrt(_refGX * _refGX + _refGY * _refGY + _refGZ * _refGZ));
    final tiltX = gHatX - _refGX / refNorm;
    final tiltY = gHatY - _refGY / refNorm;
    final tiltZ = gHatZ - _refGZ / refNorm;

    // 3. Dynamische Linearbeschleunigung (g) & Vertikal-Anteil
    final dynX = ax - _gravX;
    final dynY = ay - _gravY;
    final dynZ = az - _gravZ;
    final vertRaw = dynX * gHatX + dynY * gHatY + dynZ * gHatZ;

    // 4. Optional: driftfrei integrierte 3D-Gyro-Rotation (rad)
    final hasGyro = gx != null && gy != null && gz != null;
    if (hasGyro) {
      final dt = 1.0 / internalRateHz;
      const degToRad = math.pi / 180.0;
      final leak = 1.0 - _alphaForCutoff(0.10);
      _rotX = (_rotX * leak) + gx * degToRad * dt;
      _rotY = (_rotY * leak) + gy * degToRad * dt;
      _rotZ = (_rotZ * leak) + gz * degToRad * dt;
    } else {
      _rotX *= 0.90;
      _rotY *= 0.90;
      _rotZ *= 0.90;
    }

    // 5. Low-Pass (~2.2 Hz) entfernt hochfrequentes Zittern
    final aLp = _alphaForCutoff(2.2);
    _lpDynX += aLp * (dynX - _lpDynX);
    _lpDynY += aLp * (dynY - _lpDynY);
    _lpDynZ += aLp * (dynZ - _lpDynZ);

    _lpTiltX += aLp * (tiltX - _lpTiltX);
    _lpTiltY += aLp * (tiltY - _lpTiltY);
    _lpTiltZ += aLp * (tiltZ - _lpTiltZ);

    _lpRotX += aLp * (_rotX - _lpRotX);
    _lpRotY += aLp * (_rotY - _lpRotY);
    _lpRotZ += aLp * (_rotZ - _lpRotZ);

    _lpVert += aLp * (vertRaw - _lpVert);
    _hpVert += _alphaForCutoff(0.10) * (_lpVert - _hpVert);
    final vertClean = _lpVert - _hpVert;

    // 6. Getrennte PCA für Accel/Tilt vs. Gyro (R3, R6)
    final noGyroBoost = hasGyro ? 1.0 : 1.25;
    final axVecX = (_profile.wDyn * _lpDynX + _profile.wTilt * _lpTiltX) * noGyroBoost;
    final axVecY = (_profile.wDyn * _lpDynY + _profile.wTilt * _lpTiltY) * noGyroBoost;
    final axVecZ = (_profile.wDyn * _lpDynZ + _profile.wTilt * _lpTiltZ) * noGyroBoost;
    final accelProj = _accelPca.pushAndProject(axVecX, axVecY, axVecZ);

    var gyroContrib = 0.0;
    if (hasGyro) {
      final rawGyroProj = _gyroPca.pushAndProject(_lpRotX, _lpRotY, _lpRotZ);
      // Laufende Kreuzkorrelation richtet das Gyro-Vorzeichen an accelProj aus,
      // sodass beide Kanäle konstruktiv addieren statt sich aufzuheben.
      _gyroSignCorr = _gyroSignCorr * 0.95 + accelProj * rawGyroProj;
      final sign = _gyroSignCorr >= 0 ? 1.0 : -1.0;
      gyroContrib = sign * _profile.wGyro * rawGyroProj;
    }

    final combined = accelProj + gyroContrib + _profile.wVert * vertClean;

    // Sanfter Ausgangs-Bandpass (0,08–2,4 Hz — lässt selbst langsame 5-s-Reps
    // ungedämpft durch)
    _outLp += _alphaForCutoff(2.4) * (combined - _outLp);
    _outDc += _alphaForCutoff(0.08) * (_outLp - _outDc);
    final outVal = _outLp - _outDc;

    final dynMag = math.sqrt(_lpDynX * _lpDynX + _lpDynY * _lpDynY + _lpDynZ * _lpDynZ);
    final tiltMag =
        math.sqrt(_lpTiltX * _lpTiltX + _lpTiltY * _lpTiltY + _lpTiltZ * _lpTiltZ);
    final gyroMag = hasGyro
        ? math.sqrt(_lpRotX * _lpRotX + _lpRotY * _lpRotY + _lpRotZ * _lpRotZ)
        : 0.0;

    final gyroSpeedRad = hasGyro
        ? math.sqrt(gx * gx + gy * gy + gz * gz) * (math.pi / 180.0)
        : 0.0;
    final motionRate = accelJerk + gyroSpeedRad * 0.5;

    return ProcessedImuSample(
      value: outVal,
      dynMag: dynMag,
      tiltMag: tiltMag,
      vertAccel: vertClean,
      gyroMag: gyroMag,
      rawMag: rawMag,
      motionRate: motionRate,
    );
  }

  void reset() {
    _seeded = false;
    _gravX = 0;
    _gravY = 0;
    _gravZ = 1;
    _refGX = 0;
    _refGY = 0;
    _refGZ = 1;
    _rotX = 0;
    _rotY = 0;
    _rotZ = 0;
    _lpDynX = 0;
    _lpDynY = 0;
    _lpDynZ = 0;
    _lpTiltX = 0;
    _lpTiltY = 0;
    _lpTiltZ = 0;
    _lpRotX = 0;
    _lpRotY = 0;
    _lpRotZ = 0;
    _lpVert = 0;
    _hpVert = 0;
    _accelPca.reset();
    _gyroPca.reset();
    _gyroSignCorr = 0.0;
    _outLp = 0;
    _outDc = 0;
  }
}
