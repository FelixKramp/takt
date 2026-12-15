// Feature 16: Werte der letzten Tage als Text für Claude. Reine Funktionen und
// das Lesen aus der Datenbank, ohne Oberfläche.
//
// Regeln: Was nicht gemessen wurde, ist ein Strich (nie 0). Importierte Tage
// sind markiert, weil ein anderer Anbieter sie gerechnet hat. Journal-Einträge
// und privat markierte Trainings kommen nie hinein.

import '../../data/db.dart';
import '../../data/local_repository.dart';
import '../../ui2/screens/home_screen.dart' show pointsOf;
import '../battery/battery.dart' show peakStrain;
import '../health/body_age.dart' show BodyAgeSnapshot, loadBodyAge;
import '../today/wake_day.dart' show kWakeDayCutoffHour, wakeDayStrainPeaks;

/// Ein Tag im Bericht. Die Nacht gehört zu dem Tag, an dem sie endet.
class ReportDay {
  const ReportDay(this.date, {this.values = const {}, this.imported = false});

  /// yyyy-MM-dd
  final String date;

  /// Schlüssel aus [kReportKeys].
  final Map<String, double> values;
  final bool imported;
}

class ReportWorkout {
  const ReportWorkout({
    required this.startTs,
    required this.name,
    this.durationMin,
    this.strain,
    this.avgHr,
    this.maxHr,
  });

  final int startTs;
  final String name;
  final int? durationMin, avgHr, maxHr;
  final double? strain;
}

class ReportData {
  const ReportData({
    required this.days,
    required this.workouts,
    this.runningDay,
    this.bodyAge,
  });
  final List<ReportDay> days;
  final List<ReportWorkout> workouts;

  /// Der Tag, der noch läuft, yyyy-MM-dd.
  final String? runningDay;

  /// Optionaler Körperalter-Stand (30 Tage + letzte 7 Tage) für Empfehlungen.
  final BodyAgeSnapshot? bodyAge;

  bool get isEmpty => workouts.isEmpty && days.every((d) => d.values.isEmpty);
}

const List<String> kReportKeys = [
  'readiness',
  'strain',
  'tst_min',
  'efficiency',
  'rhr',
  'rmssd',
  'resp_rate',
  'steps',
];

String _two(int n) => n.toString().padLeft(2, '0');

String reportDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// Die Tage des Berichts, ältester zuerst. Bis [kWakeDayCutoffHour] Uhr endet
/// er gestern: Die laufende Nacht schreibt dann schon Teilwerte.
List<String> reportDates(DateTime now, int count) {
  final back = now.hour < kWakeDayCutoffHour ? 1 : 0;
  return [
    for (var i = count - 1; i >= 0; i--)
      reportDate(DateTime(now.year, now.month, now.day - back - i)),
  ];
}

String _num(double v, int digits, bool de) {
  final s = v.toStringAsFixed(digits);
  return de ? s.replaceAll('.', ',') : s;
}

String _dayLabel(DateTime d, bool de) {
  const wdDe = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  const wdEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return de
      ? '${wdDe[d.weekday - 1]} ${d.day}.${d.month}.'
      : '${wdEn[d.weekday - 1]} ${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String _hm(double min) {
  final m = min.round();
  return '${m ~/ 60}:${_two(m % 60)}';
}

String _column(String key, bool de) => switch (key) {
      'readiness' => de ? 'Erholung %' : 'Recovery %',
      'strain' => 'Strain',
      'tst_min' => de ? 'Schlaf h' : 'Sleep h',
      'efficiency' => de ? 'Effizienz %' : 'Efficiency %',
      'rhr' => de ? 'Ruhepuls' : 'Resting HR',
      'rmssd' => 'HRV ms',
      'resp_rate' => de ? 'Atem/min' : 'Breaths/min',
      'steps' => de ? 'Schritte' : 'Steps',
      _ => key,
    };

/// Ein Strich steht für „nicht gemessen“.
String _cell(String key, double? v, bool de) {
  if (v == null || !v.isFinite) return '–';
  return switch (key) {
    'strain' || 'resp_rate' => _num(v, 1, de),
    'tst_min' => _hm(v),
    _ => '${v.round()}',
  };
}

/// Der ganze Text, so wie er geteilt wird.
String buildClaudeReport({
  required ReportData data,
  required String question,
  required bool de,
}) {
  final out = <String>[];
  final q = question.trim();
  if (q.isNotEmpty) out.addAll([q, '']);
  final keys = _usedKeys(data);
  // Zeichnen kann Claude nur, was mindestens zwei Punkte hat.
  final charts = [
    for (final k in const ['strain', 'tst_min', 'rhr', 'rmssd'])
      if (data.days.where((d) => d.values[k] != null).length > 1) _column(k, de),
  ];
  out.add(de ? 'Antworte so:' : 'Answer like this:');
  out.addAll([
    de
        ? '- Zuerst ein Satz mit dem Wichtigsten.'
        : '- First one sentence with the main point.',
    if (charts.isNotEmpty)
      de
          ? '- Dann eine Übersicht mit einer kleinen Grafik je Wert: ${charts.join(', ')}.'
          : '- Then an overview with one small chart per value: ${charts.join(', ')}.',
    de
        ? '- Dann höchstens drei Beobachtungen, je ein Satz mit Zahl.'
        : '- Then at most three observations, one sentence each with a number.',
    de
        ? '- Zum Schluss genau ein kleines Ziel für die nächsten 7 Tage, das ich mit diesen Werten prüfen kann.'
        : '- Finally exactly one small goal for the next 7 days that I can check with these values.',
    if (data.bodyAge != null && data.bodyAge!.ready)
      de
          ? '- Nenne dazu 2–3 konkrete Alltagstipps für die schwächsten oder diese Woche abgefallenen Körperalter-Faktoren (z. B. Ruhepuls senken, Schritte im Alltag unterbringen, Schlaf).'
          : '- Also give 2–3 concrete everyday tips for the weakest or recently worsened body-age factors (e.g. lowering resting HR, fitting in daily steps, sleep).',
    de
        ? '- Höchstens 120 Wörter. Keine Diagnose. Sag, was unsicher ist.'
        : '- At most 120 words. No diagnosis. Say what is uncertain.',
    '',
    ..._valueLines(data, keys, de),
  ]);
  return out.join('\n');
}

/// Die Woche als Datei für den Wochenrückblick: nur Werte, keine Frage.
String buildWeekFile(ReportData data, {required bool de}) => [
      de ? 'Takt-Woche' : 'Takt week',
      for (final d in [data.days.firstOrNull, data.days.lastOrNull])
        if (d != null) d.date,
      '',
      ..._valueLines(data, _usedKeys(data), de),
    ].join('\n');

/// Dateiname der Woche, die mit [data] endet. Den Anfang sucht der Rückblick.
String weekFileName(ReportData data) =>
    'Takt-Woche ${data.days.isEmpty ? '' : data.days.last.date}.txt';

List<String> _usedKeys(ReportData data) => [
      for (final k in kReportKeys)
        if (data.days.any((d) => d.values[k] != null)) k,
    ];

List<String> _valueLines(ReportData data, List<String> keys, bool de) {
  final out = <String>[
    de
        ? 'Werte aus Takt (Band am Handgelenk). – heißt nicht gemessen. Die Nacht zählt zum Tag des Aufwachens. '
            'Strain 0 bis 21, logarithmisch: Arbeit des Herzens, höchster Stand des Wachtags.'
        : 'Values from Takt (wrist band). – means not measured. A night belongs to the day of waking up. '
            'Strain 0 to 21, log scale: cardiac work, highest level of the waking day.',
  ];
  if (data.days.any((d) => d.imported && d.values.isNotEmpty)) {
    out.add(de
        ? '* = importiert und anders gerechnet, nicht direkt vergleichen.'
        : '* = imported and calculated differently, do not compare directly.');
  }
  if (keys.isNotEmpty) {
    out.addAll([
      '',
      [de ? 'Tag' : 'Day', for (final k in keys) _column(k, de)].join(' | '),
    ]);
  }
  for (final d in data.days) {
    if (d.values.isEmpty) continue;
    final running = d.date == data.runningDay ? (de ? ' (läuft)' : ' (running)') : '';
    out.add([
      '${_dayLabel(DateTime.parse(d.date), de)}${d.imported ? '*' : ''}$running',
      for (final k in keys) _cell(k, d.values[k], de),
    ].join(' | '));
  }
  if (data.workouts.isNotEmpty) {
    out.addAll(['', de ? 'Trainings:' : 'Workouts:']);
    for (final w in data.workouts) {
      final s = DateTime.fromMillisecondsSinceEpoch(w.startTs * 1000);
      final parts = <String>[
        if (w.durationMin != null) '${w.durationMin} min',
        if (w.strain != null) 'Strain ${_num(w.strain!, 1, de)}',
        if (w.avgHr != null) 'Ø ${w.avgHr}',
        if (w.maxHr != null) 'max ${w.maxHr}',
      ];
      out.add('${_dayLabel(s, de)} ${_two(s.hour)}:${_two(s.minute)} ${w.name}'
          '${parts.isEmpty ? '' : ': ${parts.join(', ')}'}');
    }
  }
  final ba = data.bodyAge;
  if (ba != null && ba.ready) {
    out.addAll(['', ..._bodyAgeLines(ba, de)]);
  }
  return out;
}

String _signedYears(double y, bool de) {
  final abs = y.abs();
  if (abs < 0.05) return de ? '±0,0 J.' : '±0.0 y';
  final sign = y < 0 ? '−' : '+';
  return '$sign${_num(abs, 1, de)} ${de ? 'J.' : 'y'}';
}

List<String> _bodyAgeLines(BodyAgeSnapshot ba, bool de) {
  final out = <String>[];
  final recentAge = ba.chronologicalAge != null && ba.recentDiffYears != null
      ? ba.chronologicalAge! + ba.recentDiffYears!
      : null;
  final headParts = <String>[
    '${de ? 'Körperalter (30 Tage)' : 'Body age (30 days)'}: ${_num(ba.bodyAge!, 1, de)} '
        '(${_signedYears(ba.diffYears, de)})',
    if (recentAge != null)
      '${de ? 'letzte 7 Tage' : 'last 7 days'}: ${_num(recentAge, 1, de)}',
    if (ba.prevWeekDelta != null)
      '${de ? 'zur Vorwoche' : 'vs last week'}: ${_signedYears(ba.prevWeekDelta!, de)}',
  ];
  out.add(headParts.join(' · '));
  for (final f in ba.factors) {
    if (f.absent) continue;
    final rec = ba.recent[f.key];
    final slipped = rec != null && (rec.yearsShift - f.yearsShift) > 0.12;
    final recStr = rec == null
        ? ''
        : (de ? ', 7T: ${rec.formattedValue(true)}' : ', 7d: ${rec.formattedValue(false)}');
    final slipStr = slipped
        ? (de ? ' [diese Woche schwächer]' : ' [weaker this week]')
        : '';
    out.add(
      '- ${f.label(de)}: ${de ? '30T' : '30d'} ${f.formattedValue(de)}$recStr '
      '(${_signedYears(f.yearsShift, de)}, ${de ? 'Ziel' : 'target'}: ${f.target(de)})$slipStr',
    );
  }
  return out;
}

/// In der Tabelle 0/1, im Repository ein bool. Unbekanntes gilt als privat.
bool _isPrivate(Object? v) => switch (v) {
      null => false,
      final bool b => b,
      final num n => n != 0,
      _ => true,
    };

/// Zeilen aus `sessions` für den Bericht: ohne private und ohne laufende,
/// ältestes zuerst.
List<ReportWorkout> reportWorkouts(
  Iterable<Map<String, dynamic>> rows,
  String Function(String type) nameOf,
) {
  int? i(Object? v) => v is num && v > 0 ? v.round() : null;
  final out = <ReportWorkout>[
    for (final r in rows)
      if (!_isPrivate(r['private']) && r['status'] == 'done' && r['start_ts'] is num)
        ReportWorkout(
          startTs: (r['start_ts'] as num).toInt(),
          name: nameOf((r['type'] as String?) ?? 'other'),
          durationMin: i(r['duration_min']),
          strain: (r['strain'] as num?)?.toDouble(),
          avgHr: i(r['avg_hr']),
          maxHr: i(r['max_hr']),
        ),
  ];
  out.sort((a, b) => a.startTs.compareTo(b.startTs));
  return out;
}

/// Schlüssel des Berichts → Verlauf in `getChart`. Dieselbe Quelle wie die
/// Karten und Verläufe der App, damit der Bericht nichts anderes sagt.
const Map<String, String> _charts = {
  'readiness': 'recovery',
  'strain': 'strain',
  'tst_min': 'sleep',
  'efficiency': 'efficiency',
  'rhr': 'resting_hr',
  'rmssd': 'hrv',
  'resp_rate': 'resp_rate',
  'steps': 'steps',
};

/// Liest [count] Tage bis [now]. Strain ist wie auf Heute der höchste Stand des
/// Wachtags, nicht der Endstand: Ein ruhiger Abend senkt den gespeicherten Wert.
Future<ReportData> loadReport(
  LocalRepository repo, {
  required DateTime now,
  required int count,
  required String Function(String type) nameOf,
  Future<Set<String>> Function() importedDates = LocalDb.importedDates,
}) async {
  final dates = reportDates(now, count);
  final values = {for (final d in dates) d: <String, double>{}};
  for (final e in _charts.entries) {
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
  final first = DateTime.parse(dates.first);
  final last = DateTime.parse(dates.last);
  final end = DateTime(last.year, last.month, last.day + 1);
  final rows = await repo.getSessions(
    from: first.millisecondsSinceEpoch ~/ 1000,
    to: end.millisecondsSinceEpoch ~/ 1000 - 1,
  );
  BodyAgeSnapshot? bodyAge;
  try {
    final loaded = await loadBodyAge(repo, now: now);
    if (loaded.ready) bodyAge = loaded;
  } catch (_) {}
  final today = reportDate(now);
  return ReportData(
    days: [
      for (final d in dates)
        ReportDay(d, values: values[d]!, imported: imported.contains(d)),
    ],
    workouts: reportWorkouts(rows, nameOf),
    runningDay: dates.last == today ? today : null,
    bodyAge: bodyAge,
  );
}
