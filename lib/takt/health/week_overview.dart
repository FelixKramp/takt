// Feature 19: Wochenüberblick im Körperalter-Screen (Spec:
// docs/features/19-wochenueberblick/spec.md).
//
// Reine Rechnung ohne Oberfläche:
// - Radar-Prozentwerte (7 Tage vs. 30 Tage relativ zum Ziel, Kappe 150 %)
// - Vier ISO-Kalenderwochen (Mo–So), Durchschnitte nur über gemessene Tage
// - Basis-Modus-Wechsel-Erkennung aus den Daten
// - Wochensatz aus festen HRV- (±8 %) und Schritte-Regeln (±10 %)

import '../../data/db.dart';
import '../../data/local_repository.dart';
import '../../ui2/screens/home_screen.dart' show pointsOf;
import '../battery/battery.dart' show peakStrain;
import '../claude/claude_report.dart' show ReportDay, reportDate;
import '../today/wake_day.dart' show wakeDayStrainPeaks;
import 'body_age.dart';

/// Maximaler Radius im Radar (150 % vom Ziel).
const double kRadarMaxRatio = 1.5;

/// Eine Achse im Faktoren-Radar (WO1, WO2).
class RadarAxis {
  const RadarAxis({
    required this.key,
    required this.factor,
    required this.ratio30,
    this.ratio7,
  });

  final String key;
  final BodyAgeFactor factor;

  /// 30-Tage-Wert relativ zum Ziel (1.0 = 100 %, gekappt auf [kRadarMaxRatio]).
  final double ratio30;

  /// 7-Tage-Wert relativ zum Ziel, oder null wenn nicht gemessen (nie 0).
  final double? ratio7;

  int get percent30 => (ratio30 * 100).round();
  int? get percent7 => ratio7 == null ? null : (ratio7! * 100).round();

  String shortLabel(bool de) => switch (key) {
        'sleep_duration' => de ? 'Schlaf' : 'Sleep',
        'sleep_regularity' => de ? 'Rhythmus' : 'Regularity',
        'resting_hr' => de ? 'Ruhepuls' : 'Rest HR',
        'steps' => de ? 'Schritte' : 'Steps',
        'moderate_activity' => de ? 'Moderat' : 'Moderate',
        'intensive_activity' => de ? 'Intensiv' : 'Vigorous',
        'strength' => de ? 'Kraft' : 'Strength',
        _ => factor.label(de),
      };
}

/// Aufbereitete Daten für das Faktoren-Radar (WO1, WO2).
class RadarData {
  const RadarData({required this.axes});

  final List<RadarAxis> axes;

  /// Ob mindestens drei Achsen auch 7-Tage-Werte tragen (genug für ein Polygon).
  bool get hasRecent => axes.where((a) => a.ratio7 != null).length >= 3;

  /// Ob mindestens eine Achse einen 7-Tage-Wert trägt (Polygon oder Punkt).
  bool get hasAnyRecent => axes.any((a) => a.ratio7 != null);
}

/// Rechnet einen Faktor-Messwert in das Verhältnis zum Ziel um (1.0 = 100 %,
/// auf [0.0, kRadarMaxRatio] gekappt).
///
/// Regeln (Spec WO1):
/// - „ab N“: Wert / N
/// - „unter N“: N / Wert
/// - Bereich a–b: Wert / a
double? radarTargetRatio(String key, double? value) {
  if (value == null || !value.isFinite) return null;
  final double? raw = switch (key) {
    'sleep_duration' => value / 7.0, // Bereich 7,0–8,0 Std.
    'sleep_regularity' => value / 75.0, // ab 75 SRI
    'resting_hr' => value > 0 ? 58.0 / value : null, // unter 58 bpm
    'steps' => value / 8000.0, // ab 8000 / Tag
    'moderate_activity' => value / 150.0, // ab 150 Min./Wo.
    'intensive_activity' => value / 45.0, // ab 45 Min./Wo.
    'strength' => value / 30.0, // Bereich 30–60 Min./Wo.
    _ => null,
  };
  if (raw == null || !raw.isFinite) return null;
  return raw.clamp(0.0, kRadarMaxRatio).toDouble();
}

/// Berechnet die Radar-Achsen aus einem [BodyAgeSnapshot].
/// Liefert null, wenn das Körperalter nicht bereit ist oder weniger als drei
/// Faktoren vorliegen (WO1, WO2).
RadarData? computeRadar(BodyAgeSnapshot snapshot) {
  if (!snapshot.ready) return null;
  final byKey = {for (final f in snapshot.factors) f.key: f};
  final axes = <RadarAxis>[];
  for (final key in kBodyAgeFactorKeys) {
    final f = byKey[key];
    if (f == null || f.absent) continue;
    final r30 = radarTargetRatio(key, f.value);
    if (r30 == null) continue;
    final rec = snapshot.recent[key];
    final r7 = (rec != null && !rec.absent) ? radarTargetRatio(key, rec.value) : null;
    axes.add(RadarAxis(key: key, factor: f, ratio30: r30, ratio7: r7));
  }
  if (axes.length < 3) return null;
  return RadarData(axes: List.unmodifiable(axes));
}

/// ISO-8601-Kalenderwoche (1..53) mit sauberem Jahreswechsel (WO4).
int isoWeekNumber(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final thursday = day.add(Duration(days: DateTime.thursday - day.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  final dayOfYear = thursday.difference(jan1).inDays + 1;
  return ((dayOfYear - 1) ~/ 7) + 1;
}

/// Montag (00:00) der Kalenderwoche, in der [date] liegt.
DateTime mondayOfWeek(DateTime date) {
  final d = DateTime(date.year, date.month, date.day);
  return DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
}

/// Kalendertage zwischen [a] und [b] über UTC-Mitternacht, damit eine
/// Sommerzeit-Umstellung (23-Std.-Tag) die Woche nicht verschiebt.
int _calendarDayDiff(DateTime a, DateTime b) =>
    DateTime.utc(a.year, a.month, a.day)
        .difference(DateTime.utc(b.year, b.month, b.day))
        .inDays;

/// Eine einzelne Kalenderwoche in „Vier Wochen“ (WO4–WO6).
class WeekBucket {
  const WeekBucket({
    required this.monday,
    required this.isoWeek,
    required this.isCurrent,
    this.strain,
    this.sleepHours,
    this.rhr,
    this.rmssd,
    this.steps,
    this.hasBasisMode = false,
    this.hasFullMode = false,
    this.markedBasisMode = false,
  });

  final DateTime monday;
  final int isoWeek;
  final bool isCurrent;
  final double? strain;
  final double? sleepHours;
  final double? rhr;
  final double? rmssd;
  final double? steps;
  final bool hasBasisMode;
  final bool hasFullMode;

  /// True nur, wenn im 4-Wochen-Zeitraum ein Wechsel vorliegt und diese Woche
  /// Basis-Modus-Tage enthält (WO6).
  final bool markedBasisMode;

  String weekLabel(bool de) => de ? 'KW $isoWeek' : 'W$isoWeek';

  WeekBucket withMarkedBasisMode(bool marked) => WeekBucket(
        monday: monday,
        isoWeek: isoWeek,
        isCurrent: isCurrent,
        strain: strain,
        sleepHours: sleepHours,
        rhr: rhr,
        rmssd: rmssd,
        steps: steps,
        hasBasisMode: hasBasisMode,
        hasFullMode: hasFullMode,
        markedBasisMode: marked,
      );
}

/// Gesamtergebnis für die Karte „Vier Wochen“ (WO4–WO7).
class WeekOverview {
  const WeekOverview({
    required this.weeks,
    required this.hasModeTransition,
    this.sentenceDe,
    this.sentenceEn,
  });

  /// Chronologisch: älteste Vorwoche zuerst, laufende Woche zuletzt (immer 4).
  final List<WeekBucket> weeks;

  /// True, wenn im 4-Wochen-Zeitraum sowohl Voll- als auch Basis-Modus liegen.
  final bool hasModeTransition;

  final String? sentenceDe;
  final String? sentenceEn;

  String? sentence(bool de) => de ? sentenceDe : sentenceEn;

  bool get hasAnyValue => weeks.any(
        (w) =>
            w.strain != null ||
            w.sleepHours != null ||
            w.rhr != null ||
            w.rmssd != null,
      );
}

double? _mean(List<double> values) {
  if (values.isEmpty) return null;
  var sum = 0.0;
  for (final v in values) {
    sum += v;
  }
  return sum / values.length;
}

String _capitalize(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Baut den kurzen Wochensatz aus HRV- (±8 %) und Schritte-Vergleich (±10 %)
/// der aktuellen Woche gegen den Schnitt der Vorwochen (WO7).
String? buildWeekSentence({
  required double? currentHrv,
  required double? priorHrv,
  required double? currentSteps,
  required double? priorSteps,
  required bool de,
}) {
  String? hrvPart;
  if (currentHrv != null &&
      priorHrv != null &&
      currentHrv.isFinite &&
      priorHrv.isFinite &&
      priorHrv > 0) {
    final rel = (currentHrv - priorHrv) / priorHrv;
    if (rel > 0.08) {
      hrvPart = de ? 'Dein Herz ist ausgeruht' : 'Your heart is rested';
    } else if (rel < -0.08) {
      hrvPart = de ? 'Dein Herz braucht Ruhe' : 'Your heart needs rest';
    } else {
      hrvPart = de ? 'Dein Herz ist im Schnitt' : 'Your heart is at its average';
    }
  }

  String? stepsPart;
  if (currentSteps != null &&
      priorSteps != null &&
      currentSteps.isFinite &&
      priorSteps.isFinite &&
      priorSteps > 0) {
    final rel = (currentSteps - priorSteps) / priorSteps;
    if (rel < -0.10) {
      stepsPart = de ? 'deine Beine weniger beschäftigt' : 'your legs less busy';
    } else if (rel > 0.10) {
      stepsPart = de ? 'du warst viel unterwegs' : 'you were out and about a lot';
    } else {
      stepsPart = de ? 'Bewegung wie sonst' : 'activity as usual';
    }
  }

  if (hrvPart != null && stepsPart != null) return '$hrvPart, $stepsPart.';
  if (hrvPart != null) return '$hrvPart.';
  if (stepsPart != null) return '${_capitalize(stepsPart)}.';
  return null;
}

/// Gruppiert Tageswerte in vier ISO-Kalenderwochen (Mo–So), schließt den
/// laufenden Tag aus, erkennt einen Basis-Modus-Wechsel und baut den Wochensatz.
WeekOverview computeWeekOverview(
  List<ReportDay> days, {
  required DateTime now,
  String? runningDay,
  Set<String> basisModeDates = const {},
}) {
  final today = DateTime(now.year, now.month, now.day);
  final currentMon = mondayOfWeek(today);
  final effectiveRunning = runningDay ?? reportDate(today);
  final mondays = [
    for (var i = 3; i >= 0; i--)
      DateTime(currentMon.year, currentMon.month, currentMon.day - i * 7),
  ];

  final strainLists = List.generate(4, (_) => <double>[]);
  final sleepLists = List.generate(4, (_) => <double>[]);
  final rhrLists = List.generate(4, (_) => <double>[]);
  final hrvLists = List.generate(4, (_) => <double>[]);
  final stepsLists = List.generate(4, (_) => <double>[]);
  final hasBasis = List.filled(4, false);
  final hasFull = List.filled(4, false);

  final oldestMon = mondays.first;

  for (final day in days) {
    if (day.date == effectiveRunning) continue;
    final parsed = DateTime.tryParse(day.date);
    if (parsed == null) continue;
    final localDay = DateTime(parsed.year, parsed.month, parsed.day);
    if (localDay.isAfter(today)) continue;
    final diffDays = _calendarDayDiff(localDay, oldestMon);
    if (diffDays < 0 || diffDays >= 28) continue;
    final idx = diffDays ~/ 7;
    if (idx < 0 || idx >= 4) continue;

    final strain = day.values['strain'];
    final tstMin = day.values['tst_min'];
    final rhr = day.values['rhr'];
    final rmssd = day.values['rmssd'];
    final steps = day.values['steps'];

    var measured = false;
    if (strain != null && strain.isFinite) {
      strainLists[idx].add(strain);
      measured = true;
    }
    if (tstMin != null && tstMin.isFinite && tstMin > 0) {
      sleepLists[idx].add(tstMin / 60.0);
      measured = true;
    }
    if (rhr != null && rhr.isFinite && rhr > 0) {
      rhrLists[idx].add(rhr);
      measured = true;
    }
    if (rmssd != null && rmssd.isFinite && rmssd > 0) {
      hrvLists[idx].add(rmssd);
      measured = true;
    }
    if (steps != null && steps.isFinite && steps > 0) {
      stepsLists[idx].add(steps);
    }

    if (measured) {
      if (basisModeDates.contains(day.date)) {
        hasBasis[idx] = true;
      } else {
        hasFull[idx] = true;
      }
    }
  }

  final anyBasis = hasBasis.any((b) => b);
  final anyFull = hasFull.any((f) => f);
  final hasTransition = anyBasis && anyFull;

  final buckets = <WeekBucket>[
    for (var i = 0; i < 4; i++)
      WeekBucket(
        monday: mondays[i],
        isoWeek: isoWeekNumber(mondays[i]),
        isCurrent: i == 3,
        strain: _mean(strainLists[i]),
        sleepHours: _mean(sleepLists[i]),
        rhr: _mean(rhrLists[i]),
        rmssd: _mean(hrvLists[i]),
        steps: _mean(stepsLists[i]),
        hasBasisMode: hasBasis[i],
        hasFullMode: hasFull[i],
        markedBasisMode: hasTransition && hasBasis[i],
      ),
  ];

  final priorHrv = _mean([
    for (var i = 0; i < 3; i++)
      if (buckets[i].rmssd != null) buckets[i].rmssd!,
  ]);
  final priorSteps = _mean([
    for (var i = 0; i < 3; i++)
      if (buckets[i].steps != null) buckets[i].steps!,
  ]);

  final current = buckets.last;
  return WeekOverview(
    weeks: List.unmodifiable(buckets),
    hasModeTransition: hasTransition,
    sentenceDe: buildWeekSentence(
      currentHrv: current.rmssd,
      priorHrv: priorHrv,
      currentSteps: current.steps,
      priorSteps: priorSteps,
      de: true,
    ),
    sentenceEn: buildWeekSentence(
      currentHrv: current.rmssd,
      priorHrv: priorHrv,
      currentSteps: current.steps,
      priorSteps: priorSteps,
      de: false,
    ),
  );
}

const Map<String, String> _overviewCharts = {
  'strain': 'strain',
  'tst_min': 'sleep',
  'rhr': 'resting_hr',
  'rmssd': 'hrv',
  'steps': 'steps',
};

/// Lädt die Tageswerte der laufenden Woche plus drei Vorwochen aus [repo]
/// und berechnet die [WeekOverview] ohne den Screen zu blockieren.
Future<WeekOverview> loadWeekOverview(
  LocalRepository repo, {
  required DateTime now,
  Future<Set<String>> Function() importedDates = LocalDb.importedDates,
  Future<Set<String>> Function(int fromSec, int toSec) standardHrDates =
      LocalDb.standardHrDatesInRange,
}) async {
  final today = DateTime(now.year, now.month, now.day);
  final currentMon = mondayOfWeek(today);
  final oldestMon =
      DateTime(currentMon.year, currentMon.month, currentMon.day - 21);
  final totalDays = _calendarDayDiff(today, oldestMon) + 1;
  final dates = [
    for (var i = 0; i < totalDays; i++)
      reportDate(DateTime(oldestMon.year, oldestMon.month, oldestMon.day + i)),
  ];

  final values = {for (final d in dates) d: <String, double>{}};
  for (final e in _overviewCharts.entries) {
    for (final pt in pointsOf(await repo.getChart(e.value))) {
      final d = reportDate(DateTime.fromMillisecondsSinceEpoch(pt.t * 1000));
      values[d]?[e.key] = pt.v.toDouble();
    }
  }

  final imported = await importedDates();
  final peaks = await wakeDayStrainPeaks(
    repo,
    [for (final d in dates) if (!imported.contains(d)) d],
    activeDay: dates.last,
    now: now,
  );
  for (final d in dates) {
    final s = peakStrain(values[d]!['strain'], [peaks[d]]);
    if (s != null) values[d]!['strain'] = s;
  }

  final fromSec = oldestMon.millisecondsSinceEpoch ~/ 1000;
  final toSec =
      DateTime(today.year, today.month, today.day + 1).millisecondsSinceEpoch ~/
              1000 -
          1;
  final basisDates = await standardHrDates(fromSec, toSec);

  final days = [
    for (final d in dates)
      ReportDay(d, values: values[d]!, imported: imported.contains(d)),
  ];
  return computeWeekOverview(
    days,
    now: now,
    runningDay: reportDate(today),
    basisModeDates: basisDates,
  );
}
