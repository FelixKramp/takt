// Feature 17 (Stufe 2 / R15, W14): Lokaler Übungs-Klassifikator (DTW + k-NN)
// über gespeicherte Bewegungs-Fingerabdrücke — strikt getrennt nach Trageort
// (`bicep` vs. `wrist`) und mit ehrlichem Konfidenz-Gate (kein Raten).

import 'dart:math' as math;

import 'rep_template.dart';

/// Mindestanzahl gelernter Sätze je Übung, bevor Vorschläge aktiv werden (R15).
const int kMinTemplatesPerExercise = 3;

/// Mindestanzahl unterschiedlicher gelernter Übungen am selben Trageort (R15).
const int kMinLearnedExercises = 2;

/// Ergebnis eines lokalen Übungs-Vorschlags.
class ExerciseMatchResult {
  const ExerciseMatchResult({
    required this.exerciseKey,
    required this.confidence,
    required this.bestDistance,
    required this.secondDistance,
  });

  final String exerciseKey;

  /// Konfidenz in [0..1] aus absolutem Abstand und Abstand zum zweitbesten Treffer.
  final double confidence;
  final double bestDistance;
  final double secondDistance;
}

/// Vergleicht einen neuen Fingerabdruck [query] gegen alle gespeicherten
/// Vorlagen [templates] desselben Trageorts (`query.wearLocation`).
///
/// Gibt `null` zurück, wenn:
/// - weniger als [kMinLearnedExercises] Übungen mit je ≥ [kMinTemplatesPerExercise]
///   Vorlagen am selben Trageort vorliegen,
/// - der beste Abstand zu groß ist (unbekannte Übung), oder
/// - der Abstand zum zweitbesten Treffer nicht eindeutig genug ist (R15).
ExerciseMatchResult? matchLearnedExercise({
  required RepMotionTemplate query,
  required List<RepMotionTemplate> templates,
  double maxAcceptedDistance = 1.15,
  double minMarginRatio = 1.22,
}) {
  // 1. Strikte Trennung nach Trageort (W14)
  final byExercise = <String, List<RepMotionTemplate>>{};
  for (final t in templates) {
    if (t.wearLocation != query.wearLocation) continue;
    byExercise.putIfAbsent(t.exerciseKey, () => []).add(t);
  }

  final eligible = <String, List<RepMotionTemplate>>{
    for (final e in byExercise.entries)
      if (e.value.length >= kMinTemplatesPerExercise) e.key: e.value,
  };
  if (eligible.length < kMinLearnedExercises) return null;

  // 2. Je Übung mittlerer Abstand der 3 nächsten Nachbarn (robust gegen Ausreißer)
  final scored = <({String key, double dist})>[];
  for (final e in eligible.entries) {
    final dists = [
      for (final tpl in e.value) _templateDistance(query, tpl),
    ]..sort();
    final k = math.min(3, dists.length);
    var avg = 0.0;
    for (var i = 0; i < k; i++) {
      avg += dists[i];
    }
    scored.add((key: e.key, dist: avg / k));
  }
  scored.sort((a, b) => a.dist.compareTo(b.dist));

  final best = scored.first;
  final second = scored[1];

  // 3. Ehrliches Konfidenz-Gate (unbekannte oder mehrdeutige Übung -> null)
  if (best.dist > maxAcceptedDistance) return null;
  final margin = second.dist / math.max(1e-6, best.dist);
  if (margin < minMarginRatio) return null;

  final closeness = (1.0 - (best.dist / maxAcceptedDistance)).clamp(0.0, 1.0);
  final separation = ((margin - 1.0) / 0.8).clamp(0.0, 1.0);
  final confidence = (0.55 * closeness + 0.45 * separation).clamp(0.0, 1.0);

  return ExerciseMatchResult(
    exerciseKey: best.key,
    confidence: confidence,
    bestDistance: best.dist,
    secondDistance: second.dist,
  );
}

/// Kombinierte Distanz: gewichteter Merkmals-Abstand + zirkulär-invariantes
/// 1D-DTW auf dem normierten 32-Punkt-Zyklus (erlaubt Phasenversatz).
double _templateDistance(RepMotionTemplate a, RepMotionTemplate b) {
  // Feature-Skalen (plausible Spannen für normale Kraftsätze)
  // [meanRepSec, dynRms, tiltRms, vertRms, gyroRms, tilt/dyn, vert/dyn, peakToPeak]
  const scales = <double>[1.4, 0.25, 0.30, 0.25, 0.45, 1.8, 1.4, 0.65];
  const weights = <double>[0.55, 1.0, 1.35, 1.35, 0.80, 1.30, 1.30, 0.70];

  final bothGyro = a.hasGyro && b.hasGyro;
  var featSum = 0.0;
  var wSum = 0.0;
  for (var i = 0; i < 8; i++) {
    if (i == 4 && !bothGyro) continue; // Gyro-Feature nur wenn beide Gyro haben
    final diff = (a.features[i] - b.features[i]) / scales[i];
    featSum += weights[i] * diff * diff;
    wSum += weights[i];
  }
  final featDist = math.sqrt(featSum / math.max(1e-6, wSum));

  // Zyklus-DTW mit kleinem Sakoe-Chiba-Band (±4 Punkte) + 4 Phasen-Shifts
  final cycleDist = _circularDtwDistance(a.cycle, b.cycle);

  return 0.68 * featDist + 0.32 * cycleDist;
}

double _circularDtwDistance(List<double> a, List<double> b) {
  final n = a.length;
  if (n == 0 || b.length != n) return 2.0;
  var best = double.infinity;
  // 4 Phasen-Shifts (0, n/4, n/2, 3n/4) fangen beliebigen Startpunkt im Zyklus ab
  for (var shift = 0; shift < n; shift += math.max(1, n ~/ 4)) {
    final d = _bandedDtw(a, b, shift, band: 4);
    if (d < best) best = d;
  }
  return best;
}

double _bandedDtw(List<double> a, List<double> b, int shift, {required int band}) {
  final n = a.length;
  const inf = 1e12;
  var prev = List<double>.filled(n + 1, inf);
  var curr = List<double>.filled(n + 1, inf);
  prev[0] = 0.0;

  for (var i = 1; i <= n; i++) {
    curr.fillRange(0, n + 1, inf);
    final jLo = math.max(1, i - band);
    final jHi = math.min(n, i + band);
    final ai = a[i - 1];
    for (var j = jLo; j <= jHi; j++) {
      final bj = b[(j - 1 + shift) % n];
      final cost = (ai - bj).abs();
      final bestPrev = math.min(prev[j - 1], math.min(prev[j], curr[j - 1]));
      curr[j] = cost + bestPrev;
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[n] / n;
}
