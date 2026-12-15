// Feature 16: Mit Claude auswerten.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/takt/claude/claude_report.dart';
import 'package:openstrap_edge/takt/claude/claude_share.dart';
import 'package:openstrap_edge/takt/health/body_age.dart';

const day = ReportDay('2026-11-10', values: {
  'readiness': 61.6,
  'strain': 10.04,
  'tst_min': 425,
  'rhr': 55.4,
  'rmssd': 70.2,
});

String build(ReportData d, {String q = 'Frage?', bool de = true}) =>
    buildClaudeReport(data: d, question: q, de: de);

/// Ein Tag mit Kurve bis 8 und Endstand 2, davor ein importierter mit 6.
class _Repo extends LocalRepository {
  int _at(int day, int h) => DateTime(2026, 11, day, h).millisecondsSinceEpoch ~/ 1000;

  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      {
        'points': [
          if (metric == 'strain') ...[
            {'t': _at(9, 12), 'v': 6.0},
            {'t': _at(10, 12), 'v': 2.0},
          ],
          if (metric == 'resting_hr') {'t': _at(10, 12), 'v': 54.0},
        ],
      };

  @override
  Future<Map<String, dynamic>> getDayStrain(String date) async => date != '2026-11-10'
      ? const {}
      : {
          'strain': 2.0,
          'curve': [
            for (final (h, v) in const [(8, 0.0), (14, 8.0), (19, 2.0)]) {'t': _at(10, h), 'v': v},
          ],
        };

  @override
  Future<List<Map<String, dynamic>>> getSessions(
          {int? from, int? to, bool includeDetected = true}) async =>
      const [];
}

void main() {
  test('CL1: eine Zeile je Tag, nur Spalten mit Werten, Fehlendes als Strich', () {
    const thin = ReportDay('2026-11-09', values: {'strain': 4});
    final t = build(const ReportData(days: [thin, day], workouts: []));
    expect(t, startsWith('Frage?\n'));
    expect(t, contains('Tag | Erholung % | Strain | Schlaf h | Ruhepuls | HRV ms\n'));
    expect(t, contains('Mo 9.11. | – | 4,0 | – | – | –'));
    expect(t, contains('Di 10.11. | 62 | 10,0 | 7:05 | 55 | 70'));
    expect(t, isNot(contains('Schritte')));
    expect(t, isNot(contains('Trainings:')));
  });

  test('CL2: Tage ohne Werte stehen nicht da', () {
    final t = build(const ReportData(days: [ReportDay('2026-11-09'), day], workouts: []));
    expect(t, isNot(contains('9.11.')));
    expect(const ReportData(days: [ReportDay('2026-11-09')], workouts: []).isEmpty, isTrue);
  });

  test('CL3: importierte Tage tragen einen Stern und einen Hinweis', () {
    const imp = ReportDay('2026-11-09', values: {'strain': 8}, imported: true);
    final t = build(const ReportData(days: [imp, day], workouts: []));
    expect(t, contains('Mo 9.11.* | '));
    expect(t, contains('* = importiert'));
    expect(build(const ReportData(days: [day], workouts: [])), isNot(contains('* = importiert')));
  });

  test('CL4: der laufende Tag ist markiert', () {
    final t = build(const ReportData(days: [day], workouts: [], runningDay: '2026-11-10'));
    expect(t, contains('Di 10.11. (läuft) | '));
  });

  test('CL16: Vorgabe für die Antwort, Grafiken nur für Werte mit mehreren Tagen', () {
    const other = ReportDay('2026-11-09', values: {'strain': 4, 'rhr': 56});
    final t = build(const ReportData(days: [other, day], workouts: []));
    expect(t, contains('Grafik je Wert: Strain, Ruhepuls.'));
    expect(t, contains('genau ein kleines Ziel'));
    expect(t, contains('Höchstens 120 Wörter'));
    expect(build(const ReportData(days: [day], workouts: [])), isNot(contains('Grafik')));
  });

  test('CL17: Wochendatei nur mit Werten, Name mit dem letzten Tag', () {
    const other = ReportDay('2026-11-09', values: {'strain': 4});
    const d = ReportData(days: [other, day], workouts: []);
    final t = buildWeekFile(d, de: true);
    expect(t, startsWith('Takt-Woche\n2026-11-09\n2026-11-10\n'));
    expect(t, contains('Di 10.11. | 62 | 10,0 | 7:05 | 55 | 70'));
    expect(t, isNot(contains('Antworte so')));
    expect(weekFileName(d), 'Takt-Woche 2026-11-10.txt');
  });

  test('Körperalter (30T vs 7T) & Schwächen-Marker erscheinen im Claude-Bericht und Wochenbericht',
      () {
    final base = BodyAgeCalculator.calculate(
      realAge: 19,
      dataDays: 28,
      avgSleepHours: 7.5,
      avgSri: 80,
      avgRhr: 54,
      avgSteps: 9000,
      moderateMinPerWeek: 180,
      intensiveMinPerWeek: 50,
      strengthMinPerWeek: 60,
    );
    final week = BodyAgeCalculator.calculate(
      realAge: 19,
      dataDays: 7,
      avgSleepHours: 7.5,
      avgSri: 80,
      avgRhr: 61, // deutlich höher als 30T (54) -> diese Woche schwächer
      avgSteps: 5200, // deutlich weniger als 30T (9000) -> diese Woche schwächer
      moderateMinPerWeek: 180,
      intensiveMinPerWeek: 50,
      strengthMinPerWeek: 60,
    );
    final snap = base.withRecent(week);
    final report = build(ReportData(days: const [day], workouts: const [], bodyAge: snap));
    expect(report, contains('Körperalter (30 Tage)'));
    expect(report, contains('letzte 7 Tage'));
    expect(report, contains('[diese Woche schwächer]'));
    expect(report, contains('2–3 konkrete Alltagstipps'));

    final weekFile = buildWeekFile(
      ReportData(days: const [day], workouts: const [], bodyAge: snap),
      de: true,
    );
    expect(weekFile, contains('Körperalter (30 Tage)'));
    expect(weekFile, contains('[diese Woche schwächer]'));
  });

  test('CL5: private und laufende Trainings bleiben draußen, ältestes zuerst', () {
    Map<String, dynamic> row(int ts, String type, {int private = 0, String status = 'done'}) => {
          'start_ts': ts,
          'type': type,
          'status': status,
          'private': private,
          'strain': 6.26,
          'duration_min': 30,
          'avg_hr': 140,
          'max_hr': 0,
        };
    final w = reportWorkouts([
      row(3000, 'c'),
      row(2000, 'geheim', private: 1),
      row(2500, 'live', status: 'live'),
      {...row(2600, 'geheim2'), 'private': true},
      {...row(2700, 'geheim3'), 'private': 'ja'},
      row(1000, 'a'),
    ], (t) => t.toUpperCase());
    expect([for (final x in w) x.name], ['A', 'C']);
    expect(w.first.maxHr, isNull, reason: '0 ist kein Puls');
    final t = build(ReportData(days: const [], workouts: w));
    expect(t, contains('A: 30 min, Strain 6,3, Ø 140'));
    expect(t, isNot(contains('max ')));
  });

  test('CL6: Tage zählen bis heute, vor 5 Uhr bis gestern', () {
    expect(reportDates(DateTime(2026, 11, 10, 12), 3), ['2026-11-08', '2026-11-09', '2026-11-10']);
    expect(reportDates(DateTime(2026, 11, 10, 2), 2), ['2026-11-08', '2026-11-09']);
    expect(reportDates(DateTime(2026, 3, 1, 12), 2), ['2026-02-28', '2026-03-01']);
  });

  test('CL7: Englisch', () {
    final t = build(const ReportData(days: [day], workouts: []), de: false);
    expect(t, contains('Tue 2026-11-10 | 62 | 10.0 | 7:05 | 55 | 70'));
  });

  test('CL14: Strain ist der höchste Stand des Wachtags, nicht der Endstand', () async {
    final d = await loadReport(_Repo(),
        now: DateTime(2026, 11, 10, 20),
        count: 2,
        nameOf: (t) => t,
        importedDates: () async => {'2026-11-09'});
    expect(d.days.last.values['strain'], closeTo(8, 0.01));
    expect(d.days.last.values['rhr'], 54);
    expect(d.days.first.values['strain'], 6, reason: 'importiert: gespeicherter Wert');
    expect(d.days.first.imported, isTrue);
    expect(d.runningDay, '2026-11-10');
  });

  group('CL8: Teilen', () {
    final opener = claudeOpener;
    final fallback = claudeFallback;
    tearDown(() {
      claudeOpener = opener;
      claudeFallback = fallback;
    });

    test('mit Claude-App kein Teilen-Menü', () async {
      final got = <String>[];
      claudeOpener = (t) async {
        got.add('claude:$t');
        return true;
      };
      claudeFallback = (t, _) async => got.add('menu:$t');
      await shareWithClaude('x');
      expect(got, ['claude:x']);
    });

    test('ohne Claude-App oder bei einem Fehler das Teilen-Menü', () async {
      final got = <String>[];
      claudeFallback = (t, _) async => got.add('menu:$t');
      claudeOpener = (t) async => false;
      await shareWithClaude('x');
      claudeOpener = (t) async => throw StateError('weg');
      await shareWithClaude('y');
      expect(got, ['menu:x', 'menu:y']);
    });
  });
}
