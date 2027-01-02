// Feature 21 – Live-Koordinator für Ski- & Snowboard-Workouts.
// Verbindet RouteTracker (GPS) + TaktSkiSensors (IMU + Barometer) zu einem
// stabilen `LiveSkiBridge` (`ValueListenable<LiveSkiSnapshot>`), der bereits
// vor `startWorkout` existiert und Pausen, 20-s-Ziehwege, gedrosselte
// UI-Updates und Live-Routen-Phasen sauber handhabt.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../gps/route_math.dart' as rmath;
import '../../gps/route_models.dart';
import 'ski_analyzer.dart' show HeldPeak, skiTilt;
import 'ski_imu.dart';
import 'ski_models.dart';
import 'ski_sensors.dart';

/// Schmale Bridge, die `ActivityHost` an das Live-Ski-Cockpit weiterreicht
/// (wie `LiveRepBridge` in Feature 17 — hält `live.dart` frei von AppState/DB).
abstract class LiveSkiBridge {
  ValueListenable<LiveSkiSnapshot> get listenable;
  void setPaused(bool paused);
}

/// Persistente Hülle in `WorkoutController` (P0-1): existiert bereits, bevor
/// `startWorkout` aufgerufen wird, sodass `ActivityHost(ski: app.liveSkiBridge)`
/// bei jedem frisch gestarteten Ski-/Snowboard-Workout sofort Live-Updates sieht.
class PersistentSkiBridge implements LiveSkiBridge {
  final ValueNotifier<LiveSkiSnapshot> _notifier =
      ValueNotifier<LiveSkiSnapshot>(LiveSkiSnapshot.empty);

  TaktSkiController? _active;
  VoidCallback? _forwarder;

  @override
  ValueListenable<LiveSkiSnapshot> get listenable => _notifier;

  void attach(TaktSkiController controller) {
    detach();
    _active = controller;
    void forward() {
      _notifier.value = controller.listenable.value;
    }
    _forwarder = forward;
    controller.listenable.addListener(forward);
    _notifier.value = controller.listenable.value;
  }

  void detach() {
    final prev = _active;
    final fwd = _forwarder;
    if (prev != null && fwd != null) {
      prev.listenable.removeListener(fwd);
    }
    _active = null;
    _forwarder = null;
    _notifier.value = LiveSkiSnapshot.empty;
  }

  @override
  void setPaused(bool paused) => _active?.setPaused(paused);

  void dispose() {
    detach();
    _notifier.dispose();
  }
}

class TaktSkiController implements LiveSkiBridge {
  TaktSkiController({
    Stream<SkiImuFrame> Function()? sensorStreamFactory,
  }) : _sensorStreamFactory = sensorStreamFactory ?? TaktSkiSensors.stream;

  final Stream<SkiImuFrame> Function() _sensorStreamFactory;

  final ValueNotifier<LiveSkiSnapshot> _snapshot =
      ValueNotifier<LiveSkiSnapshot>(LiveSkiSnapshot.empty);

  @override
  ValueListenable<LiveSkiSnapshot> get listenable => _snapshot;

  final SkiImuProcessor _imu = SkiImuProcessor();
  StreamSubscription<SkiImuFrame>? _sensorSub;
  bool _running = false;
  bool _paused = false;
  bool _disposed = false;

  // Pausen des Nutzers, für die Pistenzeiten im Sammelheft (Feature 22).
  final List<(int, int)> _pauses = [];
  int? _pausedSinceMs;

  // Live-GPS-Verlauf für Phasen- und Run-Erkennung (~12 s)
  final List<({int tsMs, double lat, double lng, double? alt, double? speed})>
      _window = [];
  // Kompakte Live-Strecke (max. 400 Punkte) für farbcodierte Live-Route (A5)
  final List<
          ({double lat, double lng, SkiSegmentKind kind, double? speed, bool gap})>
      _rawPath = [];

  // Höhen-Tracking (mit Plausibilitätsprüfung für Barometer)
  double? _baroAnchorGpsAlt;
  double? _baroMinDelta;
  double? _baroMaxDelta;
  final List<double> _recentGpsAlts = [];

  double? _lastAltM;
  double? _currentSpeedMps;
  // Höchsttempo nach derselben Regel wie die Auswertung (Feature 25, A1).
  final HeldPeak _dayPeak = HeldPeak();
  HeldPeak _runPeak = HeldPeak();
  SkiSegmentKind _phase = SkiSegmentKind.pause;

  // Laufende Abfahrt
  bool _inRun = false;
  double _runDropM = 0;
  double _runDistM = 0;
  int _runStartMs = 0;
  int? _nonDownhillSinceMs;

  // Bestätigte Tages-Summen (abgeschlossene Abfahrten ≥ 25 hm)
  double _bankedVertDropM = 0;
  double _bankedDownhillDistM = 0;
  int _runCount = 0;
  double? _lastRunVertM;
  double? _lastRunMaxSpeed;
  bool _sensorsActive = false;

  // Drosselung für IMU-UI-Updates (P1-4: max. ~2 Hz statt 25 Hz)
  int _lastImuEmitMs = 0;
  String _lastEmitSig = '';

  void start() {
    if (_running || _disposed) return;
    _running = true;
    try {
      _sensorSub = _sensorStreamFactory().listen(
        (frame) {
          if (!_running || _disposed || _paused) return;
          _sensorsActive = true;
          _imu.addFrame(
            frame,
            speedMps: _currentSpeedMps,
            isDownhill: _phase == SkiSegmentKind.downhill,
          );
          final b = _imu.lastBaroDeltaM;
          if (b != null) {
            _baroMinDelta =
                _baroMinDelta == null ? b : math.min(_baroMinDelta!, b);
            _baroMaxDelta =
                _baroMaxDelta == null ? b : math.max(_baroMaxDelta!, b);
          }
          // P1-4: IMU-Seite gedrosselt (≤ 2 Hz) und nur bei sichtbarer Änderung emittieren.
          if (frame.tsMs - _lastImuEmitMs >= 500) {
            _lastImuEmitMs = frame.tsMs;
            _emitIfChanged();
          }
        },
        onError: (_) {
          // Kein Sensor / Plattform ohne Kanal: rein mit GPS weiterlaufen.
        },
        cancelOnError: false,
      );
    } catch (_) {
      // Plattform ohne EventChannel (z. B. Tests)
    }
  }

  @override
  void setPaused(bool paused) {
    if (_paused == paused || _disposed) return;
    _paused = paused;
    if (paused) {
      _pausedSinceMs = DateTime.now().millisecondsSinceEpoch;
    } else {
      _closePause();
    }
    if (paused) {
      _phase = SkiSegmentKind.pause;
      _currentSpeedMps = null;
      _runPeak.cut();
      _dayPeak.cut();
    }
    _emitIfChanged(force: true);
  }

  void _closePause() {
    final from = _pausedSinceMs;
    if (from == null) return;
    _pausedSinceMs = null;
    final to = DateTime.now().millisecondsSinceEpoch;
    _pauses.add((from, to < from ? from : to));
  }

  /// Punkte aus der Zeit vor einem Abbruch (Feature 25): zählen mit, als wären
  /// sie gerade gefahren worden.
  void replay(List<RoutePoint> earlier) {
    _replaying = true;
    earlier.forEach(onRoutePoint);
    _replaying = false;
    _emitIfChanged(force: true);
  }

  bool _replaying = false;

  /// Wird von `WorkoutController` bei jedem akzeptierten GPS-Punkt aufgerufen.
  void onRoutePoint(RoutePoint p) {
    if (!_running || _disposed || _paused) return;

    // 1) Zuerst GPS-Lücke erkennen (M3), BEVOR Höhenglättung oder Barometer-
    // Anker die Vor-Lücken-Höhe einrechnen.
    var stepDist = 0.0;
    var gap = false;
    double? derivedSpeed;
    if (_window.isNotEmpty) {
      final prev = _window.last;
      final dtMs = p.tsMs - prev.tsMs;
      final d = rmath.haversineMeters(prev.lat, prev.lng, p.lat, p.lng);
      final implausible = rmath.isImplausibleSegment(d, dtMs,
          maxSpeedMps: kSkiMaxPlausibleSpeedMps);
      // Feature 25 (M3): Nach App-Abbruch oder langer GPS-Lücke weder Strecke
      // noch Höhe über die Lücke zählen und die Linie offen lassen.
      gap = (implausible && d > 15) || (dtMs > 10000 && d > 60);
      if (gap) {
        if (_inRun && dtMs > 20000) _finishCurrentRun(prev.tsMs);
        _runPeak.cut();
        _dayPeak.cut();
        _window.clear();
        _recentGpsAlts.clear();
        _baroAnchorGpsAlt = null;
        _lastAltM = null;
      } else if (!implausible) {
        stepDist = d;
        if (dtMs > 200 && dtMs <= 15000) {
          derivedSpeed = d / (dtMs / 1000.0);
        }
      }
    }

    // 2) GPS-Höhe sanft glätten (3-Punkt-Schnitt) — nach einer Lücke frisch.
    double? gpsSmoothAlt;
    if (p.alt != null && p.alt!.isFinite) {
      _recentGpsAlts.add(p.alt!);
      if (_recentGpsAlts.length > 3) _recentGpsAlts.removeAt(0);
      gpsSmoothAlt =
          _recentGpsAlts.reduce((a, b) => a + b) / _recentGpsAlts.length;

      if (_imu.hasBarometer && _imu.lastBaroDeltaM != null) {
        _baroAnchorGpsAlt ??= gpsSmoothAlt - _imu.lastBaroDeltaM!;
      }
    }

    // Barometer nur bevorzugen, wenn es sich wirklich bewegt (≥ 2 m Spanne),
    // sonst GPS-Höhe nutzen (fängt eingefrorene / virtuelle Barometer ab).
    final baroSpan = (_baroMinDelta != null && _baroMaxDelta != null)
        ? _baroMaxDelta! - _baroMinDelta!
        : 0.0;
    final useBaro = _baroAnchorGpsAlt != null &&
        _imu.lastBaroDeltaM != null &&
        baroSpan >= 2.0;

    final altNow = useBaro
        ? _baroAnchorGpsAlt! + _imu.lastBaroDeltaM!
        : (gpsSmoothAlt ?? _lastAltM);

    // Manche Android-Geräte & der Emulator liefern speed == 0.0 trotz Bewegung.
    final usablePlatformSpeed = p.speed != null &&
        p.speed!.isFinite &&
        p.speed! >= 0 &&
        p.speed! <= kSkiMaxPlausibleSpeedMps &&
        !(p.speed! < 0.2 && derivedSpeed != null && derivedSpeed >= 1.5);
    final flat = usablePlatformSpeed
        ? p.speed
        : (derivedSpeed != null && derivedSpeed <= kSkiMaxPlausibleSpeedMps
            ? derivedSpeed
            : null);
    final tilt = _tilt(p, altNow, stepDist);
    final speed = flat == null ? null : flat * tilt;
    _currentSpeedMps = speed;

    _window.add((
      tsMs: p.tsMs,
      lat: p.lat,
      lng: p.lng,
      alt: altNow,
      speed: flat,
    ));
    while (_window.length > 3 && p.tsMs - _window.first.tsMs > 15000) {
      _window.removeAt(0);
    }

    // Aktuelle Phase bestimmen
    final newPhase = _detectPhase();
    _phase = newPhase;

    // Live-Pfad mitschreiben (für farbcodierte Live-Route in A5)
    _rawPath.add(
        (lat: p.lat, lng: p.lng, kind: newPhase, speed: speed, gap: gap));
    if (_rawPath.length > 400) {
      // Jeden zweiten Punkt behalten; Lücken von übersprungenen Punkten auf den
      // nächsten behaltenen Punkt übernehmen, damit keine Lücke zugeht.
      final thinned = <({
        double lat,
        double lng,
        SkiSegmentKind kind,
        double? speed,
        bool gap,
      })>[];
      var carryGap = false;
      for (var i = 0; i < _rawPath.length; i++) {
        final cur = _rawPath[i];
        if (i.isEven || i == _rawPath.length - 1) {
          thinned.add((
            lat: cur.lat,
            lng: cur.lng,
            kind: cur.kind,
            speed: cur.speed,
            gap: cur.gap || carryGap,
          ));
          carryGap = false;
        } else {
          carryGap = carryGap || cur.gap;
        }
      }
      _rawPath
        ..clear()
        ..addAll(thinned);
    }

    // Abfahrts-Zustandsmaschine (P1-1: echte 20-s-Ziehweg-/Stopp-Toleranz!)
    if (newPhase == SkiSegmentKind.downhill) {
      _nonDownhillSinceMs = null;
      if (!_inRun) {
        _inRun = true;
        _runDropM = 0;
        _runDistM = 0;
        _runPeak = HeldPeak();
        _dayPeak.cut();
        _runStartMs = p.tsMs;
      }
      if (altNow != null && _lastAltM != null) {
        final dAlt = _lastAltM! - altNow;
        if (dAlt > 0.3 && dAlt < 60) {
          _runDropM += dAlt;
        }
      }
      _runDistM += stepDist * tilt;
      if (speed != null) {
        _runPeak.add(p.tsMs, speed);
        _dayPeak.add(p.tsMs, speed);
      } else {
        _runPeak.cut();
        _dayPeak.cut();
      }
    } else {
      // Feature 25 (M2): außerhalb von Abfahrt nie über eine Pause oder einen
      // Lift zwei Einzelspitzen zu einem gehaltenen Höchsttempo verbinden.
      _runPeak.cut();
      _dayPeak.cut();
      if (_inRun) {
        if (newPhase == SkiSegmentKind.lift) {
          _finishCurrentRun(p.tsMs);
        } else {
          _nonDownhillSinceMs ??= p.tsMs;
          if (p.tsMs - _nonDownhillSinceMs! > 20000) {
            _finishCurrentRun(_nonDownhillSinceMs!);
          }
        }
      }
    }

    _lastAltM = altNow;
    _emitIfChanged(force: true);
  }

  /// Hangfaktor über die letzten rund acht Sekunden (Feature 25, A2).
  double _tilt(RoutePoint p, double? altNow, double stepDist) {
    if (altNow == null) return 1;
    var dist = stepDist;
    ({int tsMs, double lat, double lng, double? alt, double? speed})? from;
    for (var i = _window.length - 1; i >= 0; i--) {
      final w = _window[i];
      if (w.alt == null || p.tsMs - w.tsMs > 8000) break;
      if (from != null) {
        dist += rmath.haversineMeters(w.lat, w.lng, from.lat, from.lng);
      }
      from = w;
    }
    if (from == null || dist < 8) return 1;
    return skiTilt((altNow - from.alt!) / dist);
  }

  SkiSegmentKind _detectPhase() {
    if (_window.length < 2) return SkiSegmentKind.pause;
    final first = _window.first;
    final last = _window.last;
    final dtSec = (last.tsMs - first.tsMs) / 1000.0;
    if (dtSec < 1.0) return _phase;

    // P1-2: Ohne Höhensignal niemals „Abfahrt“ behaupten (Lift ≠ Abfahrt!).
    if (first.alt == null || last.alt == null) {
      return SkiSegmentKind.pause;
    }

    var dist = 0.0;
    for (var i = 1; i < _window.length; i++) {
      dist += rmath.haversineMeters(
        _window[i - 1].lat,
        _window[i - 1].lng,
        _window[i].lat,
        _window[i].lng,
      );
    }
    final vh = math.max(dist / dtSec, last.speed ?? 0.0);
    final vz = (last.alt! - first.alt!) / dtSec;
    if (last.speed != null && last.speed! < 0.8 && dist / dtSec < 1.2) {
      return SkiSegmentKind.pause;
    }
    if (vh < 1.2 && vz.abs() < 0.35) return SkiSegmentKind.pause;
    if (vz < -0.35 && vh >= 2.0) return SkiSegmentKind.downhill;
    if (vz > 0.30 && vh >= 0.7 && vh <= 11.5) return SkiSegmentKind.lift;
    if (vh >= 4.0 && vz <= 0.15) return SkiSegmentKind.downhill;
    return _phase;
  }

  void _finishCurrentRun(int endMs) {
    _inRun = false;
    _nonDownhillSinceMs = null;
    final durSec = (endMs - _runStartMs) / 1000.0;
    if (_runDropM >= 25.0 && (_runDistM >= 100.0 || durSec >= 15)) {
      _runCount++;
      _bankedVertDropM += _runDropM;
      _bankedDownhillDistM += _runDistM;
      _lastRunVertM = _runDropM;
      _lastRunMaxSpeed = _runPeak.best;
    }
    _runDropM = 0;
    _runDistM = 0;
  }

  List<LiveSkiRoutePoint> _normalisedLiveRoute() {
    if (_rawPath.length < 2) return const [];
    var loLat = _rawPath.first.lat, hiLat = loLat;
    var loLng = _rawPath.first.lng, hiLng = loLng;
    for (final p in _rawPath) {
      if (p.lat < loLat) loLat = p.lat;
      if (p.lat > hiLat) hiLat = p.lat;
      if (p.lng < loLng) loLng = p.lng;
      if (p.lng > hiLng) hiLng = p.lng;
    }
    final k =
        math.cos((loLat + hiLat) / 2 * math.pi / 180).abs().clamp(0.01, 1.0);
    final w = (hiLng - loLng) * k;
    final h = hiLat - loLat;
    final span = math.max(w, h);
    if (span <= 0) return const [];
    final dx = (1 - w / span) / 2;
    final dy = (1 - h / span) / 2;
    return [
      for (final p in _rawPath)
        LiveSkiRoutePoint(
          dx + (p.lng - loLng) * k / span,
          dy + (hiLat - p.lat) / span,
          p.kind,
          p.speed,
          gap: p.gap,
        ),
    ];
  }

  void _emitIfChanged({bool force = false}) {
    if (_disposed || _replaying) return;
    final activeRuns = _runCount + (_inRun && _runDropM >= 25.0 ? 1 : 0);
    final liveVert = _bankedVertDropM + (_inRun ? _runDropM : 0);
    final liveDist = _bankedDownhillDistM + (_inRun ? _runDistM : 0);

    final activeBaro = _imu.hasBarometer &&
        _baroMinDelta != null &&
        _baroMaxDelta != null &&
        (_baroMaxDelta! - _baroMinDelta!) >= 2.0;

    final sig = '${_phase.index}|${_window.isNotEmpty}|$_paused|'
        '${_currentSpeedMps?.round()}|${_dayPeak.best?.round()}|'
        '${_lastAltM?.round()}|${liveVert.round()}|${(liveDist / 50).round()}|'
        '$activeRuns|${_imu.turnCount}|${_imu.sessionMaxG?.toStringAsFixed(1)}|'
        '${_imu.lastTurn?.radiusM?.round()}|${_imu.jumpCount}|'
        '$_sensorsActive|$activeBaro|${_lastRunVertM?.round()}';
    if (!force && sig == _lastEmitSig) return;
    _lastEmitSig = sig;

    _snapshot.value = LiveSkiSnapshot(
      phase: _paused ? SkiSegmentKind.pause : _phase,
      hasGpsFix: _window.isNotEmpty,
      currentSpeedMps: _currentSpeedMps,
      maxSpeedMps: _dayPeak.best,
      currentAltM: _lastAltM,
      verticalDropM: liveVert,
      downhillDistanceM: liveDist,
      runCount: activeRuns,
      turnCount: _imu.turnCount,
      maxG: (_imu.sessionMaxG != null && _imu.sessionMaxG! >= 1.15)
          ? _imu.sessionMaxG
          : null,
      lastTurnRadiusM: _imu.lastTurn?.radiusM,
      jumpCount: _imu.jumpCount,
      sensorsActive: _sensorsActive,
      hasBarometer: activeBaro,
      paused: _paused,
      lastRunVertM: _lastRunVertM,
      lastRunMaxSpeedMps: _lastRunMaxSpeed,
      liveRoute: force ? _normalisedLiveRoute() : _snapshot.value.liveRoute,
    );
  }

  /// Beendet die Aufzeichnung und liefert die kompakte Sensor-Telemetrie.
  Future<SkiTelemetryData> stop() async {
    _running = false;
    await _sensorSub?.cancel();
    _sensorSub = null;
    if (_inRun && _window.isNotEmpty) {
      _finishCurrentRun(_window.last.tsMs);
    }
    _closePause();
    final data = _imu.finish();
    return _pauses.isEmpty ? data : data.withPauses(List.of(_pauses));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _running = false;
    unawaited(_sensorSub?.cancel());
    _sensorSub = null;
    _snapshot.dispose();
  }
}
