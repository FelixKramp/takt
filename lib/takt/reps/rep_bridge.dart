// Feature 17: Schmale Schnittstelle zwischen AppState (TaktRepController) und
// LiveStrength (`lib/ui2/activity/live.dart`), damit `live.dart` frei von
// AppState- und LocalDb-Imports bleibt.

import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import 'exercise_motion_profile.dart';
import 'rep_matcher.dart';

/// Eindeutiger, ehrlicher Live-Status für die UI-Karte (R4, W9).
enum RepLiveStatus {
  disabled,
  bluetoothOff,
  disconnected,
  radioFallback,
  lowRate,
  paused,
  resting,
  ready,
  warming,
  counting,
  setReady,
  noSignal,
}

/// Unveränderlicher Schnappschuss für `TaktRepLiveCard` (liest über
/// `ValueListenable<LiveRepSnapshot>`).
class LiveRepSnapshot {
  const LiveRepSnapshot({
    required this.enabled,
    required this.autoLog,
    required this.status,
    required this.wearLocation,
    required this.motionProfile,
    required this.reps,
    required this.activityLevel,
    required this.setRevision,
    this.bandBuzz = false,
    this.learnedTemplateCount = 0,
    this.achievedHz,
    this.hasGyro = false,
    this.autoLogSecondsLeft,
    this.suggestedExercise,
    this.recording = false,
    this.hasRecording = false,
    this.recordedFrames = 0,
  });

  final bool enabled;
  final bool autoLog;
  final bool bandBuzz;
  final int learnedTemplateCount;
  final RepLiveStatus status;
  final RepWearLocation wearLocation;
  final MotionProfile motionProfile;
  final int reps;
  final double activityLevel;

  /// Zählt bei jedem neu abgeschlossenen Satz (`setReady`) hoch, damit
  /// `LiveStrength` exakt einmal in den `REPS`-Stepper übernimmt.
  final int setRevision;

  final double? achievedHz;
  final bool hasGyro;

  /// Restsekunden (5..1) des abbrechbaren Auto-Log-Countdowns, sonst null.
  final int? autoLogSecondsLeft;

  /// Lokaler Übungsvorschlag aus Stufe 2, falls Konfidenz-Gate erfüllt.
  final ExerciseMatchResult? suggestedExercise;

  /// Stufe-0-Diagnose-Mitschnitt (standardmäßig aus).
  final bool recording;
  final bool hasRecording;
  final int recordedFrames;

  static final LiveRepSnapshot off = LiveRepSnapshot(
    enabled: false,
    autoLog: false,
    status: RepLiveStatus.disabled,
    wearLocation: RepWearLocation.wrist,
    motionProfile: motionProfileFor(null, RepWearLocation.wrist),
    reps: 0,
    activityLevel: 0,
    setRevision: 0,
  );
}

/// Schmale Bridge, die `ActivityHost` an `LiveStrength` weiterreicht.
abstract class LiveRepBridge {
  ValueListenable<LiveRepSnapshot> get listenable;

  void setEnabled(bool on);
  void setAutoLog(bool on);
  void setBandBuzz(bool on);
  void setWearLocation(RepWearLocation loc);
  void setExercise(String? key, {String? label, bool preservePendingSet = false});
  void setPaused(bool paused);
  void setResting(bool resting);
  Future<void> clearLearnedTemplates();

  /// Bindet den Auto-Log-Callback der aktuell geöffneten `LiveStrength`-Ansicht
  /// (null beim `dispose`, damit ein Minimieren sauber ohne Leck aufräumt).
  void attachAutoLogHandler(VoidCallback? onAutoLog);

  /// Bricht einen laufenden Auto-Log-Countdown ab (z. B. bei `±1`-Korrektur).
  void cancelAutoLog();

  /// Wird von `LiveStrength.logSet` gerufen: quittiert den Satz und legt
  /// (falls ≥ 4 Reps & stabiles Signal) in Stufe 2 einen lokalen Fingerabdruck ab.
  void onSetConfirmed({required String exerciseKey, required int reps});

  void dismissSuggestion();

  // Stufe-0-Diagnose (standardmäßig verborgen / aus)
  void startRecording();
  void stopRecording({int? trueReps});
  Future<bool> shareRecording({int? trueReps, Rect? origin});
  void clearRecording();
}
