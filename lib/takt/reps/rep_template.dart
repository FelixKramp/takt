// Feature 17 (Stufe 2 / R14, W13): Kompakter, rein lokaler Bewegungs-Fingerabdruck
// aus einem bestätigten Satz (≥ 4 Reps) — getrennt nach Trageort (`wrist` / `bicep`).

import 'dart:convert';
import 'dart:math' as math;

import 'exercise_motion_profile.dart';
import 'rep_counter.dart';

/// Mindestanzahl Wiederholungen für das Ablegen eines Lern-Fingerabdrucks (R14).
const int kMinRepsForTemplate = 4;

/// Maximale Anzahl gespeicherter Vorlagen je `(exercise_key, wear_location)` (R14).
const int kMaxTemplatesPerExercise = 10;

/// Länge des normierten Referenz-Zyklus (32 Punkte).
const int kTemplateCycleLength = 32;

/// Ein gespeicherter lokaler Bewegungs-Fingerabdruck in `takt_rep_template`.
class RepMotionTemplate {
  const RepMotionTemplate({
    this.id,
    required this.exerciseKey,
    required this.wearLocation,
    required this.profileKind,
    required this.hasGyro,
    required this.reps,
    required this.cycle,
    required this.features,
    required this.createdAtMs,
  });

  final int? id;
  final String exerciseKey;
  final RepWearLocation wearLocation;
  final MotionProfileKind profileKind;
  final bool hasGyro;
  final int reps;

  /// Normierter 32-Punkt-Durchschnittszyklus (Mittelwert 0, Std 1).
  final List<double> cycle;

  /// 8 kompakte, z-normierbare Satz-Merkmale:
  /// `[0]` meanRepSec, `[1]` dynRms, `[2]` tiltRms, `[3]` vertRms,
  /// `[4]` gyroRms, `[5]` tiltToDynRatio, `[6]` vertToDynRatio, `[7]` sigPeakToPeak.
  final List<double> features;

  final int createdAtMs;

  Map<String, Object?> toDbRow() => {
        'exercise_key': exerciseKey,
        'wear_location': wearLocation.storageKey,
        'profile': profileKind.name,
        'has_gyro': hasGyro ? 1 : 0,
        'cycle_json': jsonEncode([for (final v in cycle) _r4(v)]),
        'features_json': jsonEncode([for (final v in features) _r4(v)]),
        'reps': reps,
        'created_at': createdAtMs,
      };

  static RepMotionTemplate? fromDbRow(Map<String, Object?> row) {
    final ex = row['exercise_key'];
    final wear = RepWearLocation.tryParse(row['wear_location']?.toString());
    if (ex is! String || ex.isEmpty || wear == null) return null;
    final profileName = row['profile']?.toString() ?? 'strongMove';
    final profileKind = MotionProfileKind.values.firstWhere(
      (e) => e.name == profileName,
      orElse: () => MotionProfileKind.strongMove,
    );
    List<double> decodeList(Object? raw) {
      if (raw is! String || raw.isEmpty) return const [];
      try {
        final d = jsonDecode(raw);
        if (d is! List) return const [];
        return [
          for (final x in d)
            if (x is num && x.isFinite) x.toDouble(),
        ];
      } catch (_) {
        return const [];
      }
    }

    final cycle = decodeList(row['cycle_json']);
    final features = decodeList(row['features_json']);
    if (cycle.length != kTemplateCycleLength || features.length != 8) {
      return null;
    }
    return RepMotionTemplate(
      id: (row['id'] as num?)?.toInt(),
      exerciseKey: ex,
      wearLocation: wear,
      profileKind: profileKind,
      hasGyro: ((row['has_gyro'] as num?)?.toInt() ?? 0) != 0,
      reps: (row['reps'] as num?)?.toInt() ?? 0,
      cycle: cycle,
      features: features,
      createdAtMs: (row['created_at'] as num?)?.toInt() ?? 0,
    );
  }

  static double _r4(double v) => (v * 10000).round() / 10000.0;
}

/// Extrahiert aus einem abgeschlossenen Satz (≥ 4 Reps) einen kompakten
/// Fingerabdruck. Gibt `null` zurück, wenn der Satz zu kurz oder zu schwach ist.
RepMotionTemplate? extractRepTemplate(
  CompletedRepSet set, {
  required String exerciseKey,
  required MotionProfileKind profileKind,
  int? nowMs,
}) {
  if (set.reps < kMinRepsForTemplate) return null;
  final sig = set.signalSamples;
  if (sig.length < 40) return null; // mind. 1,6 s @ 25 Hz

  final cycle = _extractAverageCycle(sig, set.reps);
  if (cycle == null) return null;

  final meanRepSec = (set.durationMs / 1000.0) / math.max(1, set.reps);
  final dynRms = _rms(set.dynSamples);
  final tiltRms = _rms(set.tiltSamples);
  final vertRms = _rms(set.vertSamples);
  final gyroRms = set.hasGyro ? _rms(set.gyroSamples) : 0.0;
  final tiltToDyn = tiltRms / math.max(0.03, dynRms);
  final vertToDyn = vertRms / math.max(0.03, dynRms);
  final peakToPeak = _peakToPeak(sig);

  if (peakToPeak < 0.05) return null;

  return RepMotionTemplate(
    exerciseKey: exerciseKey,
    wearLocation: set.wearLocation,
    profileKind: profileKind,
    hasGyro: set.hasGyro,
    reps: set.reps,
    cycle: cycle,
    features: [
      meanRepSec,
      dynRms,
      tiltRms,
      vertRms,
      gyroRms,
      tiltToDyn,
      vertToDyn,
      peakToPeak,
    ],
    createdAtMs: nowMs ?? DateTime.now().millisecondsSinceEpoch,
  );
}

List<double>? _extractAverageCycle(List<double> sig, int reps) {
  final n = sig.length;
  final segCount = reps.clamp(2, 12);
  final segLen = n / segCount;
  if (segLen < 8) return null;

  final accum = List<double>.filled(kTemplateCycleLength, 0.0);
  for (var s = 0; s < segCount; s++) {
    final start = (s * segLen).floor();
    final end = math.min(n, ((s + 1) * segLen).ceil());
    if (end - start < 4) continue;
    final resampled = _resample(sig, start, end, kTemplateCycleLength);
    final normed = _zNormalize(resampled);
    for (var i = 0; i < kTemplateCycleLength; i++) {
      accum[i] += normed[i];
    }
  }
  return _zNormalize(accum);
}

List<double> _resample(List<double> src, int start, int end, int outLen) {
  final span = end - start;
  final out = List<double>.filled(outLen, 0.0);
  if (span <= 1) return out;
  for (var i = 0; i < outLen; i++) {
    final pos = start + (i / (outLen - 1)) * (span - 1);
    final lo = pos.floor().clamp(start, end - 1);
    final hi = math.min(end - 1, lo + 1);
    final t = pos - lo;
    out[i] = src[lo] * (1.0 - t) + src[hi] * t;
  }
  return out;
}

List<double> _zNormalize(List<double> v) {
  if (v.isEmpty) return const [];
  var mean = 0.0;
  for (final x in v) {
    mean += x;
  }
  mean /= v.length;
  var varSum = 0.0;
  for (final x in v) {
    final d = x - mean;
    varSum += d * d;
  }
  final std = math.sqrt(varSum / v.length);
  if (std < 1e-6) return List<double>.filled(v.length, 0.0);
  return [for (final x in v) (x - mean) / std];
}

double _rms(List<double> v) {
  if (v.isEmpty) return 0.0;
  var sum = 0.0;
  for (final x in v) {
    sum += x * x;
  }
  return math.sqrt(sum / v.length);
}

double _peakToPeak(List<double> v) {
  if (v.isEmpty) return 0.0;
  var lo = v.first;
  var hi = v.first;
  for (final x in v) {
    if (x < lo) lo = x;
    if (x > hi) hi = x;
  }
  return hi - lo;
}
