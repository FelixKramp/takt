// Feature 17: TaktRepController — gehört AppState, gekoppelt an den
// Workout-Lebenszyklus (`startWorkout` / `stopWorkout` / `deleteWorkout`).
//
// Überlebt Minimieren und Wiederöffnen von `LiveStrength` (über
// `_LiveSessionBar._resume()` / `LiveDraft`), synchronisiert den 100-Hz-IMU-
// Stream über `LiveStreamOwners.strengthRepTracking`, liest Verbindungs-,
// Bluetooth- und Funkstatus direkt aus AppState und verwaltet Auto-Log,
// Trageort (`Handgelenk` | `Oberarm`), Stufe-0-Mitschnitt und Stufe-2-Lernen.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../state/prefs.dart';
import 'exercise_motion_profile.dart';
import 'imu_sample.dart';
import 'rep_bridge.dart';
import 'rep_counter.dart';
import 'rep_matcher.dart';
import 'rep_recorder.dart';
import 'rep_template.dart';

/// Sportarten aus `catalogue.dart` mit `Track.sets` (`Arch.strength`).
const Set<String> kStrengthRepWorkoutTypes = <String>{
  'weight_training',
  'powerlifting',
  'bodyweight',
  'calisthenics',
  'functional',
};

bool isStrengthRepWorkoutType(String? type) =>
    type != null && kStrengthRepWorkoutTypes.contains(type.toLowerCase());

const String _kPrefEnabled = 'takt.reps.enabled.v1';
const String _kPrefAutoLog = 'takt.reps.auto_log.v1';
const String _kPrefWear = 'takt.reps.wear_location.v1';
const String _kPrefBandBuzz = 'takt.reps.band_buzz.v1';

class TaktRepController implements LiveRepBridge {
  TaktRepController({
    required bool Function() isConnected,
    required bool Function() isBluetoothOff,
    required bool Function() isRadioFallback,
    required void Function(bool active) onStreamDesiredChanged,
    Future<int?> Function()? readDeviceWearing,
    Future<List<RepMotionTemplate>> Function(RepWearLocation wear)? loadTemplates,
    Future<void> Function(RepMotionTemplate tpl)? saveTemplate,
    Future<void> Function()? deleteTemplates,
    VoidCallback? onBandBuzz,
    VoidCallback? onPhoneHaptic,
  })  : _isConnected = isConnected,
        _isBluetoothOff = isBluetoothOff,
        _isRadioFallback = isRadioFallback,
        _onStreamDesiredChanged = onStreamDesiredChanged,
        _readDeviceWearing = readDeviceWearing,
        _loadTemplates = loadTemplates,
        _saveTemplate = saveTemplate,
        _deleteTemplates = deleteTemplates,
        _onBandBuzz = onBandBuzz,
        _onPhoneHaptic = onPhoneHaptic {
    _enabled = Prefs.getBool(_kPrefEnabled, true);
    _autoLog = Prefs.getBool(_kPrefAutoLog, false);
    _bandBuzz = Prefs.getBool(_kPrefBandBuzz, false);
    final savedWear = RepWearLocation.tryParse(Prefs.getString(_kPrefWear, ''));
    _wearLocation = savedWear ?? RepWearLocation.wrist;
    _profile = motionProfileFor(null, _wearLocation);
    _counter = RepCounter(profile: _profile);
    _notifier = ValueNotifier<LiveRepSnapshot>(_buildSnapshot());
  }

  final bool Function() _isConnected;
  final bool Function() _isBluetoothOff;
  final bool Function() _isRadioFallback;
  final void Function(bool active) _onStreamDesiredChanged;
  final Future<int?> Function()? _readDeviceWearing;
  final Future<List<RepMotionTemplate>> Function(RepWearLocation wear)?
      _loadTemplates;
  final Future<void> Function(RepMotionTemplate tpl)? _saveTemplate;
  final Future<void> Function()? _deleteTemplates;
  final VoidCallback? _onBandBuzz;
  final VoidCallback? _onPhoneHaptic;

  late final ValueNotifier<LiveRepSnapshot> _notifier;
  final TaktImuStreamDecoder _decoder = TaktImuStreamDecoder();
  final TaktRepRecorder _recorder = TaktRepRecorder();
  late RepCounter _counter;

  bool _workoutActive = false;
  bool _enabled = true;
  bool _autoLog = false;
  bool _bandBuzz = false;
  bool _paused = false;
  bool _resting = false;
  bool _disposed = false;

  RepWearLocation _wearLocation = RepWearLocation.wrist;
  String? _exerciseKey;
  String? _exerciseLabel;
  late MotionProfile _profile;

  int _setRevision = 0;
  CompletedRepSet? _pendingSet;
  ExerciseMatchResult? _suggestion;
  List<RepMotionTemplate> _templates = const [];

  Timer? _autoLogTimer;
  int? _autoLogLeft;
  VoidCallback? _onAutoLog;

  @override
  ValueListenable<LiveRepSnapshot> get listenable => _notifier;

  /// True, wenn Roh-IMU-Frames aus `AppState._onLiveFrame` hierher geroutet
  /// werden sollen.
  bool get isListening => _workoutActive && _enabled && !_disposed;

  bool get streamDesired => _workoutActive && _enabled;

  /// Beim Start eines Krafttrainings aufrufen (koppelt Stream-Besitz & lädt
  /// Trageort-Vorbelegung + lokale Lern-Vorlagen).
  void onWorkoutStarted(String? workoutType) {
    final strength = isStrengthRepWorkoutType(workoutType);
    _workoutActive = strength;
    _paused = false;
    _resting = false;
    _pendingSet = null;
    _suggestion = null;
    _cancelAutoLogTimer();
    _decoder.reset();
    _counter.reset();
    _syncStreamOwner();
    _emit();

    if (strength) {
      unawaited(_seedWearAndTemplates());
    }
  }

  /// Beim Beenden/Abbrechen eines Workouts: Stream sofort abgeben und aufräumen.
  void onWorkoutStopped() {
    _workoutActive = false;
    _paused = false;
    _resting = false;
    _pendingSet = null;
    _suggestion = null;
    _cancelAutoLogTimer();
    _recorder.stop();
    _decoder.reset();
    _counter.reset();
    _syncStreamOwner();
    _emit();
  }

  /// Verbindungs- oder Bluetooth-Änderung aus AppState melden, damit die Karte
  /// sofort ehrlich aktualisiert — aber nur bei echtem Statuswechsel (kein 1-Hz-Spam).
  void notifyLinkChanged() {
    if (_disposed || !_workoutActive) return;
    if (_resolveStatus() == _notifier.value.status) return;
    _emit();
  }

  /// Nach einem Komplett-Reset (wipeAll) auch den Template-Speicher im RAM leeren.
  void clearForReset() {
    onWorkoutStopped();
    _templates = const [];
    _emit();
  }

  Future<void> _seedWearAndTemplates() async {
    // Vorbelegung aus Takts Geräte-Trageort (`device.wearing`), falls der
    // Nutzer noch keine eigene Rep-Counter-Wahl gespeichert hat (W10).
    final hasOverride =
        RepWearLocation.tryParse(Prefs.getString(_kPrefWear, '')) != null;
    if (!hasOverride && _readDeviceWearing != null) {
      try {
        final code = await _readDeviceWearing();
        if (_disposed || !_workoutActive) return;
        final seeded = RepWearLocation.fromWearingCode(code);
        if (seeded != _wearLocation) {
          _wearLocation = seeded;
          _rebuildProfile(resetBuffer: true);
        }
      } catch (_) {}
    }
    await _reloadTemplates();
    if (!_disposed) _emit();
  }

  Future<void> _reloadTemplates() async {
    if (_loadTemplates == null) return;
    try {
      final list = await _loadTemplates(_wearLocation);
      if (!_disposed) _templates = list;
    } catch (_) {}
  }

  void _syncStreamOwner() {
    _onStreamDesiredChanged(streamDesired);
  }

  void _rebuildProfile({required bool resetBuffer}) {
    _profile = motionProfileFor(
      _exerciseKey,
      _wearLocation,
      exerciseLabel: _exerciseLabel,
    );
    _counter.updateProfile(_profile, resetBuffer: resetBuffer);
  }

  /// Roh-IMU-Frame aus `AppState._onLiveFrame` verarbeiten.
  void onRawFrame(int pt, String hex, int arrivedMs) {
    if (!isListening) return;
    final res = _decoder.ingest(pt, hex, arrivedMs);
    if (_recorder.isRecording) {
      _recorder.tap(res, arrivedMs);
    }
    final frame = res.frame;
    if (frame == null) {
      if (_recorder.isRecording) _emit();
      return;
    }

    // Während Satzpause, Workout-Pause oder Funk-Fallback nicht mitzählen (W6, W9).
    if (_paused || _resting || _isRadioFallback() || _isBluetoothOff() || !_isConnected()) {
      _emit();
      return;
    }

    final prevPhase = _counter.phase;
    final next = _counter.ingestFrame(
      frame,
      achievedHz: _decoder.achievedHz,
    );

    if (prevPhase != RepCounterPhase.setReady &&
        next.phase == RepCounterPhase.setReady &&
        next.reps > 0) {
      _onSetFinished(next.completedSet);
    }
    _emit();
  }

  void _onSetFinished(CompletedRepSet? set) {
    _setRevision++;
    _pendingSet = set;
    // Lokale Handy-Haptik bei Satzende (R12); Band-Buzz nur optional
    (_onPhoneHaptic ?? HapticFeedback.mediumImpact).call();
    if (_bandBuzz) _onBandBuzz?.call();

    // Stufe 2: Lokalen Übungsvorschlag prüfen (nur wenn ≥ 2 Übungen × 3 Sätze
    // am selben Trageort gelernt sind und Konfidenz-Gate greift, R15).
    _suggestion = null;
    if (set != null && _templates.isNotEmpty) {
      final query = extractRepTemplate(
        set,
        exerciseKey: _exerciseKey ?? 'unknown',
        profileKind: _profile.kind,
      );
      if (query != null) {
        final match = matchLearnedExercise(query: query, templates: _templates);
        if (match != null && match.exerciseKey != _exerciseKey) {
          _suggestion = match;
        }
      }
    }

    if (_autoLog && _onAutoLog != null) {
      _startAutoLogCountdown();
    }
  }

  void _startAutoLogCountdown() {
    _cancelAutoLogTimer();
    _autoLogLeft = 5;
    _autoLogTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_disposed) {
        t.cancel();
        return;
      }
      final left = (_autoLogLeft ?? 1) - 1;
      if (left <= 0) {
        t.cancel();
        _autoLogTimer = null;
        _autoLogLeft = null;
        _emit();
        _onAutoLog?.call();
      } else {
        _autoLogLeft = left;
        _emit();
      }
    });
  }

  void _cancelAutoLogTimer() {
    _autoLogTimer?.cancel();
    _autoLogTimer = null;
    _autoLogLeft = null;
  }

  @override
  void setEnabled(bool on) {
    if (_enabled == on) return;
    _enabled = on;
    Prefs.setBool(_kPrefEnabled, on);
    if (!on) {
      _cancelAutoLogTimer();
      _counter.reset();
    }
    _syncStreamOwner();
    _emit();
  }

  @override
  void setAutoLog(bool on) {
    if (_autoLog == on) return;
    _autoLog = on;
    Prefs.setBool(_kPrefAutoLog, on);
    if (!on) _cancelAutoLogTimer();
    _emit();
  }

  @override
  void setBandBuzz(bool on) {
    if (_bandBuzz == on) return;
    _bandBuzz = on;
    Prefs.setBool(_kPrefBandBuzz, on);
    _emit();
  }

  @override
  Future<void> clearLearnedTemplates() async {
    try {
      await _deleteTemplates?.call();
    } catch (_) {}
    _templates = const [];
    _suggestion = null;
    _emit();
  }

  @override
  void setWearLocation(RepWearLocation loc) {
    if (_wearLocation == loc) return;
    _wearLocation = loc;
    Prefs.setString(_kPrefWear, loc.storageKey);
    _cancelAutoLogTimer();
    _pendingSet = null;
    _suggestion = null;
    // Puffer beim Trageort-Wechsel sauber leeren (R7, W10)
    _rebuildProfile(resetBuffer: true);
    unawaited(_reloadTemplates());
    _emit();
  }

  @override
  void setExercise(
    String? key, {
    String? label,
    bool preservePendingSet = false,
  }) {
    if (_exerciseKey == key && _exerciseLabel == label) return;
    _exerciseKey = key;
    _exerciseLabel = label;
    _suggestion = null;
    if (preservePendingSet) {
      _rebuildProfile(resetBuffer: false);
    } else {
      _cancelAutoLogTimer();
      _pendingSet = null;
      _rebuildProfile(resetBuffer: true);
    }
    _emit();
  }

  @override
  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (paused) {
      _cancelAutoLogTimer();
      _counter.acknowledgeSet();
    }
    _emit();
  }

  @override
  void setResting(bool resting) {
    if (_resting == resting) return;
    _resting = resting;
    if (resting) {
      _cancelAutoLogTimer();
      _counter.acknowledgeSet();
    }
    _emit();
  }

  @override
  void attachAutoLogHandler(VoidCallback? onAutoLog) {
    _onAutoLog = onAutoLog;
    if (onAutoLog == null) {
      _cancelAutoLogTimer();
    }
  }

  @override
  void cancelAutoLog() {
    if (_autoLogTimer == null && _autoLogLeft == null) return;
    _cancelAutoLogTimer();
    _emit();
  }

  @override
  void onSetConfirmed({required String exerciseKey, required int reps}) {
    _cancelAutoLogTimer();
    final set = _pendingSet;
    _pendingSet = null;
    _suggestion = null;
    _counter.acknowledgeSet();

    // Stufe 2: Fingerabdruck für bestätigte Sätze ≥ 4 Reps ablegen (R14)
    if (set != null && reps >= kMinRepsForTemplate && _saveTemplate != null) {
      final adjusted = CompletedRepSet(
        reps: reps,
        durationMs: set.durationMs,
        wearLocation: set.wearLocation,
        hasGyro: set.hasGyro,
        signalSamples: set.signalSamples,
        dynSamples: set.dynSamples,
        tiltSamples: set.tiltSamples,
        vertSamples: set.vertSamples,
        gyroSamples: set.gyroSamples,
      );
      final tpl = extractRepTemplate(
        adjusted,
        exerciseKey: exerciseKey,
        profileKind: _profile.kind,
      );
      if (tpl != null) {
        unawaited(_persistTemplate(tpl));
      }
    }
    _emit();
  }

  Future<void> _persistTemplate(RepMotionTemplate tpl) async {
    try {
      await _saveTemplate?.call(tpl);
      await _reloadTemplates();
    } catch (_) {}
  }

  @override
  void dismissSuggestion() {
    if (_suggestion == null) return;
    _suggestion = null;
    _emit();
  }

  @override
  void startRecording() {
    _recorder.start(
      wearLocation: _wearLocation,
      exerciseKey: _exerciseKey ?? 'free',
    );
    _emit();
  }

  @override
  void stopRecording({int? trueReps}) {
    _recorder.stop(trueReps: trueReps);
    _emit();
  }

  @override
  Future<bool> shareRecording({int? trueReps, Rect? origin}) async {
    final ok = await _recorder.share(trueReps: trueReps, origin: origin);
    _emit();
    return ok;
  }

  @override
  void clearRecording() {
    _recorder.clear();
    _emit();
  }

  RepLiveStatus _resolveStatus() {
    if (!_enabled) return RepLiveStatus.disabled;
    if (_isBluetoothOff()) return RepLiveStatus.bluetoothOff;
    if (!_isConnected()) return RepLiveStatus.disconnected;
    if (_isRadioFallback()) return RepLiveStatus.radioFallback;
    if (_paused) return RepLiveStatus.paused;
    if (_resting) return RepLiveStatus.resting;
    return switch (_counter.phase) {
      RepCounterPhase.idle => RepLiveStatus.ready,
      RepCounterPhase.warming => RepLiveStatus.warming,
      RepCounterPhase.counting => RepLiveStatus.counting,
      RepCounterPhase.setReady => RepLiveStatus.setReady,
      RepCounterPhase.lowRate => RepLiveStatus.lowRate,
      RepCounterPhase.noSignal => RepLiveStatus.noSignal,
    };
  }

  LiveRepSnapshot _buildSnapshot() => LiveRepSnapshot(
        enabled: _enabled,
        autoLog: _autoLog,
        bandBuzz: _bandBuzz,
        learnedTemplateCount: _templates.length,
        status: _resolveStatus(),
        wearLocation: _wearLocation,
        motionProfile: _profile,
        reps: _counter.reps,
        activityLevel: _counter.activityLevel,
        setRevision: _setRevision,
        achievedHz: _decoder.achievedHz,
        hasGyro: _decoder.gyroSeen,
        autoLogSecondsLeft: _autoLogLeft,
        suggestedExercise: _suggestion,
        recording: _recorder.isRecording,
        hasRecording: _recorder.hasRecording,
        recordedFrames: _recorder.recordedFrames,
      );

  void _emit() {
    if (_disposed) return;
    _notifier.value = _buildSnapshot();
  }

  void dispose() {
    _disposed = true;
    _cancelAutoLogTimer();
    _notifier.dispose();
  }
}
