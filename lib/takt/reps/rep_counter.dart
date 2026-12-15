// Feature 17: Reine Wiederholungs-Zustandsmaschine (Segmentierung, Rückrechnung,
// Geh-Abweisung, adaptiver Peak-Valley-Zyklusdetektor, Ruhe-Timeout, Raten-Gate).
//
// Frei von Flutter, BLE und Datenbank — komplett deterministisch testbar.

import 'dart:math' as math;

import 'exercise_motion_profile.dart';
import 'imu_sample.dart';
import 'rep_signal.dart';

/// Live-Phase des Zählers.
enum RepCounterPhase {
  /// Bereit, wartet auf einen rhythmischen Satz.
  idle,

  /// Bewegung erkannt, wartet auf Bestätigung durch ≥ 2 Zyklen.
  warming,

  /// Aktiver Satz läuft, Wiederholungen werden live gezählt.
  counting,

  /// Satz beendet (Ruhe-Timeout abgelaufen), Wiederholungszahl steht bereit.
  setReady,

  /// Gemessene IMU-Rate < 25 Hz — Zählen pausiert ehrlich (R4).
  lowRate,

  /// Satzversuch ohne verwertbares Bewegungssignal am Trageort.
  noSignal,
}

/// Abgeschlossener Satz inkl. aufgezeichneter 25-Hz-Signalkurve für Stufe 2
/// (lokale Übungs-Fingerabdrücke).
class CompletedRepSet {
  const CompletedRepSet({
    required this.reps,
    required this.durationMs,
    required this.wearLocation,
    required this.hasGyro,
    required this.signalSamples,
    required this.dynSamples,
    required this.tiltSamples,
    required this.vertSamples,
    required this.gyroSamples,
  });

  final int reps;
  final int durationMs;
  final RepWearLocation wearLocation;
  final bool hasGyro;

  /// 25-Hz-Signale des Satzes für die Extraktion eines normierten 32-Punkt-Zyklus.
  final List<double> signalSamples;
  final List<double> dynSamples;
  final List<double> tiltSamples;
  final List<double> vertSamples;
  final List<double> gyroSamples;
}

/// Zustandsschnappschuss nach jedem verarbeiteten Paket.
class RepCounterState {
  const RepCounterState({
    required this.phase,
    required this.reps,
    required this.activityLevel,
    this.completedSet,
    this.lastRepDurationMs,
  });

  final RepCounterPhase phase;
  final int reps;

  /// Normierte Live-Bewegungsanzeige [0..1] für das visuelle Signal-Feedback.
  final double activityLevel;

  /// Nur gesetzt beim Übergang auf [RepCounterPhase.setReady].
  final CompletedRepSet? completedSet;

  final int? lastRepDurationMs;
}

class _CycleEvent {
  const _CycleEvent({
    required this.sampleIndex,
    required this.durationSamples,
    required this.amplitude,
  });

  final int sampleIndex;
  final int durationSamples;
  final double amplitude;
}

/// Reiner Rep-Counter für 100-Hz-IMU-Blöcke (intern auf 25 Hz dezimiert).
class RepCounter {
  RepCounter({
    required MotionProfile profile,
    this.inputRateHz = 100.0,
    this.minValidRateHz = 25.0,
  })  : _profile = profile,
        _signal = RepSignalProcessor(profile: profile, internalRateHz: _kInternalHz);

  static const double _kInternalHz = 25.0;
  static const int _kRingCapacity = 250; // 10 s @ 25 Hz (R8)
  static const int _kMaxSetSamples = 25 * 180; // max 3 Min pro Satz

  final double inputRateHz;
  final double minValidRateHz;

  MotionProfile _profile;
  final RepSignalProcessor _signal;

  // Boxcar-Dezimierung 100 Hz → 25 Hz (4 Samples → 1 internes Sample)
  int _decimCount = 0;
  double _sumAx = 0, _sumAy = 0, _sumAz = 0;
  double _sumGx = 0, _sumGy = 0, _sumGz = 0;
  bool _decimHasGyro = false;

  // Ringpuffer (letzte 10 s @ 25 Hz)
  final List<ProcessedImuSample> _ring = [];
  int _totalSamples = 0;

  // Aktueller Satz-Zustand
  RepCounterPhase _phase = RepCounterPhase.idle;
  int _reps = 0;
  double _activityLevel = 0.0;
  int? _lastRepDurationMs;
  bool _setHadGyro = false;
  int _setStartSample = 0;
  int _quietSamples = 0;
  CompletedRepSet? _lastCompletedSet;

  // Aufzeichnung der laufenden Satz-Kurve (für Stufe 2 Fingerabdruck)
  final List<double> _setSig = [];
  final List<double> _setDyn = [];
  final List<double> _setTilt = [];
  final List<double> _setVert = [];
  final List<double> _setGyro = [];

  // Peak-Valley-Zustandsmaschine (online, polaritätssymmetrisch mit Hysterese)
  bool _seekingPeak = true;
  bool? _startsWithPeak; // bestimmt bei erstem Extremum -> 0° und 180° identisch
  double _extremeVal = 0.0;
  int _extremeIdx = 0;
  double _lastTroughVal = 0.0;
  int _lastTroughIdx = 0;
  double _lastPeakVal = 0.0;
  int _lastPeakIdx = 0;
  bool _hasPeak = false;
  bool _hasTrough = false;
  double _runningAmp = 0.0;
  final List<_CycleEvent> _recentCycles = [];

  MotionProfile get profile => _profile;
  RepCounterPhase get phase => _phase;
  int get reps => _reps;
  double get activityLevel => _activityLevel;
  CompletedRepSet? get lastCompletedSet => _lastCompletedSet;

  RepCounterState get state => RepCounterState(
        phase: _phase,
        reps: _reps,
        activityLevel: _activityLevel,
        completedSet: _lastCompletedSet,
        lastRepDurationMs: _lastRepDurationMs,
      );

  void updateProfile(MotionProfile profile, {bool resetBuffer = true}) {
    _profile = profile;
    _signal.updateProfile(profile);
    if (resetBuffer) reset();
  }

  /// Setzt den Zähler nach Satz-Übernahme, Übungswechsel oder Trageort-Wechsel
  /// sauber in den Ausgangszustand zurück.
  void reset() {
    _signal.reset();
    _decimCount = 0;
    _sumAx = _sumAy = _sumAz = 0;
    _sumGx = _sumGy = _sumGz = 0;
    _decimHasGyro = false;
    _ring.clear();
    _totalSamples = 0;
    _phase = RepCounterPhase.idle;
    _reps = 0;
    _activityLevel = 0.0;
    _lastRepDurationMs = null;
    _lastCompletedSet = null;
    _clearSetCapture();
    _resetCycleTracker();
  }

  /// Quittiert einen beendeten Satz (`setReady` → `idle`), ohne den
  /// Gravity-Filter komplett kalt zu starten.
  void acknowledgeSet() {
    _phase = RepCounterPhase.idle;
    _reps = 0;
    _lastCompletedSet = null;
    _lastRepDurationMs = null;
    _quietSamples = 0;
    _clearSetCapture();
    _resetCycleTracker();
  }

  void _clearSetCapture() {
    _setSig.clear();
    _setDyn.clear();
    _setTilt.clear();
    _setVert.clear();
    _setGyro.clear();
    _setHadGyro = false;
    _setStartSample = 0;
  }

  void _resetCycleTracker() {
    _seekingPeak = true;
    _startsWithPeak = null;
    _extremeVal = 0.0;
    _extremeIdx = _totalSamples;
    _lastTroughVal = 0.0;
    _lastTroughIdx = _totalSamples;
    _lastPeakVal = 0.0;
    _lastPeakIdx = _totalSamples;
    _hasPeak = false;
    _hasTrough = false;
    _runningAmp = 0.0;
    _recentCycles.clear();
    _quietSamples = 0;
  }

  /// Verarbeitet ein komplettes 6-Achsen-Paket (z. B. 100 Samples @ 100 Hz).
  /// [achievedHz] wird gegen [minValidRateHz] geprüft (R4).
  RepCounterState ingestFrame(
    TaktImu6Frame frame, {
    double? achievedHz,
  }) {
    if (achievedHz != null && achievedHz < minValidRateHz) {
      _phase = RepCounterPhase.lowRate;
      _activityLevel = 0.0;
      return state;
    }
    if (_phase == RepCounterPhase.lowRate) {
      _phase = RepCounterPhase.idle;
      _resetCycleTracker();
    }

    final n = frame.sampleCount;
    final hasGyro = frame.hasLiveGyro &&
        frame.gx != null &&
        frame.gy != null &&
        frame.gz != null &&
        frame.gx!.length >= n &&
        frame.gy!.length >= n &&
        frame.gz!.length >= n;

    final decimFactor = math.max(1, (inputRateHz / _kInternalHz).round());

    for (var i = 0; i < n; i++) {
      _sumAx += frame.ax[i];
      _sumAy += frame.ay[i];
      _sumAz += frame.az[i];
      if (hasGyro) {
        _sumGx += frame.gx![i];
        _sumGy += frame.gy![i];
        _sumGz += frame.gz![i];
        _decimHasGyro = true;
      }
      _decimCount++;
      if (_decimCount >= decimFactor) {
        final inv = 1.0 / _decimCount;
        final sample = _signal.step(
          ax: _sumAx * inv,
          ay: _sumAy * inv,
          az: _sumAz * inv,
          gx: _decimHasGyro ? _sumGx * inv : null,
          gy: _decimHasGyro ? _sumGy * inv : null,
          gz: _decimHasGyro ? _sumGz * inv : null,
        );
        _onInternalSample(sample, hasGyro: _decimHasGyro);
        _decimCount = 0;
        _sumAx = _sumAy = _sumAz = 0;
        _sumGx = _sumGy = _sumGz = 0;
        _decimHasGyro = false;
      }
    }

    return state;
  }

  void _onInternalSample(ProcessedImuSample s, {required bool hasGyro}) {
    _totalSamples++;
    _ring.add(s);
    if (_ring.length > _kRingCapacity) {
      _ring.removeAt(0);
    }

    // Aktuelle Aktivitätsanzeige [0..1] über die letzten 1 s (Standardabweichung
    // statt RMS, damit langsames Ausklingen des DC-Filters nicht als Bewegung zählt)
    final energy = _windowStd(25);
    _activityLevel = (energy / (_profile.minProminence * 1.2)).clamp(0.0, 1.0);

    // Nach abgeschlossenem Satz erst auf Bestätigung warten oder auf neuen
    // klaren Satz reagieren (neue Zyklen starten erst nach acknowledgeSet oder
    // wenn der Nutzer weitertrainiert? → Nach setReady bleibt der Stand stabil,
    // bis UI/Controller übernimmt oder quittiert).
    if (_phase == RepCounterPhase.setReady) {
      return;
    }

    // Laufenden Satz mitschneiden
    if (_phase == RepCounterPhase.counting && _setSig.length < _kMaxSetSamples) {
      _recordSetSample(s, hasGyro: hasGyro);
    }

    final activeEnergy = energy >= _profile.minEnergy;

    // 1. Online Peak-Valley-Verfolgung (polaritätssymmetrisch mit Hysterese)
    final hysteresis = _effectiveHysteresis();
    final minHalfSamples =
        math.max(4, (_profile.minRepMs * _kInternalHz / 2000.0).round());
    final minRepSamples =
        math.max(10, (_profile.minRepMs * _kInternalHz / 1000.0).round());
    final maxRepSamples =
        math.max(minRepSamples + 5, (_profile.maxRepMs * _kInternalHz / 1000.0).round());

    final v = s.value;
    // Polaritäts-Erkennung beim allerersten Ausschlag aus Ruhe heraus
    if (!_hasPeak && !_hasTrough && _startsWithPeak == null) {
      if (v > _extremeVal) {
        _extremeVal = v;
        _extremeIdx = _totalSamples;
      }
      if (v < _lastTroughVal) {
        _lastTroughVal = v;
        _lastTroughIdx = _totalSamples;
      }
      if (_extremeVal - v >= hysteresis) {
        _startsWithPeak = true;
        _lastPeakVal = _extremeVal;
        _lastPeakIdx = _extremeIdx;
        _hasPeak = true;
        _seekingPeak = false;
        _extremeVal = v;
        _extremeIdx = _totalSamples;
      } else if (v - _lastTroughVal >= hysteresis) {
        _startsWithPeak = false;
        _hasTrough = true;
        _seekingPeak = true;
        _extremeVal = v;
        _extremeIdx = _totalSamples;
      }
    } else if (_seekingPeak) {
      if (v > _extremeVal) {
        _extremeVal = v;
        _extremeIdx = _totalSamples;
      } else if (_extremeVal - v >= hysteresis &&
          (_totalSamples - _lastTroughIdx) >= minHalfSamples) {
        final prevPeakIdx = _lastPeakIdx;
        final prevHasPeak = _hasPeak;
        _lastPeakVal = _extremeVal;
        _lastPeakIdx = _extremeIdx;
        _hasPeak = true;
        _seekingPeak = false;
        _extremeVal = v;
        _extremeIdx = _totalSamples;
        if (_windowMeanMotion(10) >= 0.12) _quietSamples = 0;

        // Wenn der Satz nach unten startete, schließt jeder Peak einen Zyklus
        if (_startsWithPeak == false && _hasTrough) {
          final amp = (_lastPeakVal - _lastTroughVal).abs();
          final cycleSamples = prevHasPeak
              ? (_lastPeakIdx - prevPeakIdx)
              : ((_lastPeakIdx - _lastTroughIdx) * 2);
          if (amp >= _profile.minProminence &&
              cycleSamples >= minRepSamples &&
              cycleSamples <= maxRepSamples) {
            _onValidCycle(
              sampleIndex: _lastPeakIdx,
              durationSamples: cycleSamples,
              amplitude: amp,
              hasGyro: hasGyro,
            );
          }
        }
      }
    } else {
      if (v < _extremeVal) {
        _extremeVal = v;
        _extremeIdx = _totalSamples;
      } else if (v - _extremeVal >= hysteresis &&
          (_totalSamples - _lastPeakIdx) >= minHalfSamples) {
        final prevTroughIdx = _lastTroughIdx;
        final prevHasTrough = _hasTrough;
        _lastTroughVal = _extremeVal;
        _lastTroughIdx = _extremeIdx;
        _hasTrough = true;
        _seekingPeak = true;
        _extremeVal = v;
        _extremeIdx = _totalSamples;
        if (_windowMeanMotion(10) >= 0.12) _quietSamples = 0;

        // Wenn der Satz nach oben startete, schließt jedes Tal einen Zyklus
        if (_startsWithPeak != false && _hasPeak) {
          final amp = (_lastPeakVal - _lastTroughVal).abs();
          final cycleSamples = prevHasTrough
              ? (_lastTroughIdx - prevTroughIdx)
              : ((_lastTroughIdx - _lastPeakIdx) * 2);
          if (amp >= _profile.minProminence &&
              cycleSamples >= minRepSamples &&
              cycleSamples <= maxRepSamples) {
            _onValidCycle(
              sampleIndex: _lastTroughIdx,
              durationSamples: cycleSamples,
              amplitude: amp,
              hasGyro: hasGyro,
            );
          }
        }
      }
    }

    // 2. Ruhe- / Abkling-Logik: nutzt die unverzögerte Bewegungsrate (|Δa|/dt + |ω|)
    //    über 0,4 s, damit Satzende punktgenau nach restTimeoutMs (3,5 s) erkannt
    //    wird, ohne auf das Ausklingen langsamer DC-Filter zu warten.
    if (_phase == RepCounterPhase.counting) {
      final motion = _windowMeanMotion(10); // 0,4 s @ 25 Hz
      final sinceLastCycle = _recentCycles.isEmpty
          ? _quietSamples
          : (_totalSamples - _recentCycles.last.sampleIndex);
      if (motion < 0.12 || sinceLastCycle > maxRepSamples) {
        _quietSamples++;
      } else {
        _quietSamples = 0;
      }

      final restSamples = (_profile.restTimeoutMs * _kInternalHz / 1000.0).round();
      if (_quietSamples >= restSamples) {
        _finishSet();
      }
    } else {
      final cutoff = _totalSamples - (_kInternalHz * 8).round();
      _recentCycles.removeWhere((c) => c.sampleIndex < cutoff);
      if (!activeEnergy && _recentCycles.isEmpty) {
        _phase = RepCounterPhase.idle;
        _startsWithPeak = null;
        _hasPeak = false;
        _hasTrough = false;
        _extremeVal = v;
        _lastTroughVal = v;
      }
    }
  }

  void _onValidCycle({
    required int sampleIndex,
    required int durationSamples,
    required double amplitude,
    required bool hasGyro,
  }) {
    // Geh-Muster-Abweisung (W6): typisches Gehen erzeugt scharfe ~1,6–2,3 Hz
    // |a|-Stöße ohne klare Kipp-/Rep-Periode.
    if (_looksLikeWalking()) {
      _recentCycles.clear();
      if (_phase == RepCounterPhase.warming) _phase = RepCounterPhase.idle;
      return;
    }

    _quietSamples = 0;
    _runningAmp = _runningAmp == 0.0
        ? amplitude
        : (_runningAmp * 0.65 + amplitude * 0.35);

    final evt = _CycleEvent(
      sampleIndex: sampleIndex,
      durationSamples: durationSamples,
      amplitude: amplitude,
    );
    _recentCycles.add(evt);
    _lastRepDurationMs = (durationSamples * 1000 / _kInternalHz).round();

    if (_phase == RepCounterPhase.counting) {
      _reps++;
      return;
    }

    // Noch nicht im Satz: wir brauchen ≥ 2 konsistente Zyklen (R8) mit
    // ähnlicher Zyklusdauer & Amplitude, bevor der Satz startet.
    if (_recentCycles.length < 2) {
      _phase = RepCounterPhase.warming;
      return;
    }

    final c1 = _recentCycles[_recentCycles.length - 2];
    final c2 = _recentCycles[_recentCycles.length - 1];
    final gapSamples = c2.sampleIndex - c1.sampleIndex;
    final maxRepSamples = (_profile.maxRepMs * _kInternalHz / 1000.0).round();
    final minRepSamples = (_profile.minRepMs * _kInternalHz / 1000.0).round();
    final periodRatio = math.max(c1.durationSamples, c2.durationSamples) /
        math.max(1, math.min(c1.durationSamples, c2.durationSamples));

    // Periodizitäts-Bestätigung (Autokorrelation im Ringpuffer oder konsistentes
    // Zykluspaar innerhalb 1,9× Tempo-Verhältnis)
    final periodic = gapSamples >= minRepSamples &&
        gapSamples <= maxRepSamples &&
        periodRatio <= 1.9 &&
        _autocorrPeak(minRepSamples, maxRepSamples) >= 0.30;

    if (!periodic) {
      _phase = RepCounterPhase.warming;
      return;
    }

    // Satz bestätigt! Rückrechnung aus dem 10-s-Ringpuffer: Rep 1 & Rep 2
    // sofort mitzählen (R8) und die zurückliegenden Ringpuffer-Samples in die
    // Satz-Aufzeichnung kopieren. Erst leeren, dann _setStartSample setzen!
    _phase = RepCounterPhase.counting;
    _reps = 2;
    _clearSetCapture();
    _setStartSample = math.max(0, c1.sampleIndex - c1.durationSamples);
    _setHadGyro = hasGyro;
    final ringStartGlobal = _totalSamples - _ring.length;
    for (var i = 0; i < _ring.length; i++) {
      final globalIdx = ringStartGlobal + i;
      if (globalIdx >= _setStartSample) {
        _recordSetSample(_ring[i], hasGyro: hasGyro);
      }
    }
  }

  void _recordSetSample(ProcessedImuSample s, {required bool hasGyro}) {
    if (hasGyro) _setHadGyro = true;
    _setSig.add(s.value);
    _setDyn.add(s.dynMag);
    _setTilt.add(s.tiltMag);
    _setVert.add(s.vertAccel);
    _setGyro.add(s.gyroMag);
  }

  void _finishSet() {
    // Finale Rückkehr in die Ausgangsposition am Satzende:
    // Nach der letzten Wiederholung startet der Nutzer keine weitere Rep,
    // sodass das abschließende Extremum ohne Gegen-Hysterese stehen bleibt.
    // Wenn das letzte Gegen-Extremum bereits voll ausgeprägt vor Beginn der
    // Ruhe erreicht wurde, zählt diese letzte Wiederholung sauber mit.
    final minHalfSamples =
        math.max(4, (_profile.minRepMs * _kInternalHz / 2000.0).round());
    final closingExpected =
        (_startsWithPeak != false && !_seekingPeak && _hasPeak) ||
        (_startsWithPeak == false && _seekingPeak && _hasTrough);
    if (closingExpected) {
      final openVal = _startsWithPeak != false ? _lastPeakVal : _lastTroughVal;
      final openIdx = _startsWithPeak != false ? _lastPeakIdx : _lastTroughIdx;
      final amp = (openVal - _extremeVal).abs();
      final halfSamples = _extremeIdx - openIdx;
      final minAmp = math.max(_profile.minProminence * 0.75, _runningAmp * 0.45);
      if (amp >= minAmp && halfSamples >= minHalfSamples) {
        _reps++;
      }
    }

    final restSamples = (_profile.restTimeoutMs * _kInternalHz / 1000.0).round();
    final trimLen = math.max(0, _setSig.length - restSamples);
    final durationMs = ((_totalSamples - restSamples - _setStartSample) *
            1000 /
            _kInternalHz)
        .round()
        .clamp(500, 600000);
    _lastCompletedSet = CompletedRepSet(
      reps: _reps,
      durationMs: durationMs,
      wearLocation: _profile.wearLocation,
      hasGyro: _setHadGyro,
      signalSamples: _setSig.sublist(0, trimLen),
      dynSamples: _setDyn.sublist(0, trimLen),
      tiltSamples: _setTilt.sublist(0, trimLen),
      vertSamples: _setVert.sublist(0, trimLen),
      gyroSamples: _setGyro.sublist(0, trimLen),
    );
    _phase = RepCounterPhase.setReady;
    _quietSamples = 0;
  }

  double _effectiveHysteresis() {
    final floor = _profile.minProminence * 0.72;
    if (_phase == RepCounterPhase.counting && _runningAmp > 0) {
      return math.max(floor, _runningAmp * 0.38);
    }
    return floor;
  }

  double _windowMeanMotion(int count) {
    final n = math.min(count, _ring.length);
    if (n == 0) return 0.0;
    final start = _ring.length - n;
    var sum = 0.0;
    for (var i = start; i < _ring.length; i++) {
      sum += _ring[i].motionRate;
    }
    return sum / n;
  }

  double _windowStd(int count) {
    final n = math.min(count, _ring.length);
    if (n < 2) return 0.0;
    final start = _ring.length - n;
    var mean = 0.0;
    for (var i = start; i < _ring.length; i++) {
      mean += _ring[i].value;
    }
    mean /= n;
    var sumSq = 0.0;
    for (var i = start; i < _ring.length; i++) {
      final d = _ring[i].value - mean;
      sumSq += d * d;
    }
    return math.sqrt(sumSq / n);
  }

  /// Normalisierte Autokorrelation über die letzten 5 s im Ringpuffer für
  /// Lags [minLag..maxLag]. Liefert Spitzenwert in [-1..1].
  double _autocorrPeak(int minLag, int maxLag) {
    final n = math.min(150, _ring.length); // bis zu 6 s
    if (n < minLag + 6) return 0.0;
    final start = _ring.length - n;
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      mean += _ring[start + i].value;
    }
    mean /= n;

    var denom = 0.0;
    for (var i = 0; i < n; i++) {
      final d = _ring[start + i].value - mean;
      denom += d * d;
    }
    if (denom < 1e-6) return 0.0;

    final hiLag = math.min(maxLag, n - 6);
    var best = 0.0;
    for (var lag = minLag; lag <= hiLag; lag++) {
      var num = 0.0;
      for (var i = 0; i < n - lag; i++) {
        num += (_ring[start + i].value - mean) *
            (_ring[start + i + lag].value - mean);
      }
      final r = num / denom;
      if (r > best) best = r;
    }
    return best;
  }

  /// Erkennt Gehen (~95–145 Schritte/Min = 1,58–2,42 Hz auf |a|) anhand starker
  /// periodischer Schritt-Peaks in `rawMag` bei gleichzeitig geringer Kipp-Amplitude.
  bool _looksLikeWalking() {
    final n = math.min(100, _ring.length); // 4 s @ 25 Hz
    if (n < 50) return false;
    final start = _ring.length - n;

    // 1. Durchschnittliche Kipp-Streuung vs. |a|-Streuung
    var magMean = 0.0;
    var tiltMax = 0.0;
    for (var i = 0; i < n; i++) {
      final s = _ring[start + i];
      magMean += s.rawMag;
      if (s.tiltMag > tiltMax) tiltMax = s.tiltMag;
    }
    magMean /= n;

    var magVar = 0.0;
    for (var i = 0; i < n; i++) {
      final d = _ring[start + i].rawMag - magMean;
      magVar += d * d;
    }
    final magStd = math.sqrt(magVar / n);
    if (magStd < 0.14) return false;

    // 2. Autokorrelation von |a| im Geh-Kadenz-Band: 1,45–2,50 Hz → Lags 10..17 @ 25 Hz
    var bestWalkR = 0.0;
    for (var lag = 10; lag <= 17; lag++) {
      var num = 0.0;
      for (var i = 0; i < n - lag; i++) {
        num += (_ring[start + i].rawMag - magMean) *
            (_ring[start + i + lag].rawMag - magMean);
      }
      final r = num / math.max(1e-9, magVar);
      if (r > bestWalkR) bestWalkR = r;
    }

    // Starke Geh-Periodizität (~1,5–2,5 Hz) ohne große Arm-Kippung (< 0,35 rad ≈ 20°)
    // ist typisches Umhergehen im Gym, kein Kraftsatz.
    return bestWalkR >= 0.48 && tiltMax < 0.38;
  }
}
