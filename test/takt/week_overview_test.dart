// Tests für Feature 19 (Wochenüberblick im Körperalter-Screen):
// Reine Rechenlogik & Basis-Modus-Erkennung (WO1, WO2, WO4, WO5, WO6, WO7).

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_edge/takt/claude/claude_report.dart' show ReportDay;
import 'package:openstrap_edge/takt/health/body_age.dart';
import 'package:openstrap_edge/takt/health/week_overview.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

BodyAgeSnapshot _snapshot({
  bool ready = true,
  Map<String, double?> values30 = const {
    'sleep_duration': 7.7,
    'sleep_regularity': 75.0,
    'resting_hr': 58.0,
    'steps': 10000.0,
    'moderate_activity': 225.0,
    'intensive_activity': 90.0,
    'strength': 45.0,
  },
  Map<String, double?> values7 = const {
    'sleep_duration': 7.0,
    'sleep_regularity': 90.0,
    'resting_hr': 50.0,
    'steps': 6000.0,
    'moderate_activity': 150.0,
    'intensive_activity': 45.0,
    'strength': 30.0,
  },
}) {
  final s30 = BodyAgeCalculator.calculate(
    realAge: 25,
    dataDays: ready ? 28 : 5,
    avgSleepHours: values30['sleep_duration'],
    avgSri: values30['sleep_regularity'],
    avgRhr: values30['resting_hr'],
    avgSteps: values30['steps'],
    moderateMinPerWeek: values30['moderate_activity'],
    intensiveMinPerWeek: values30['intensive_activity'],
    strengthMinPerWeek: values30['strength'],
  );
  if (values7.isEmpty) return s30;
  final s7 = BodyAgeCalculator.calculate(
    realAge: 25,
    dataDays: 7,
    avgSleepHours: values7['sleep_duration'],
    avgSri: values7['sleep_regularity'],
    avgRhr: values7['resting_hr'],
    avgSteps: values7['steps'],
    moderateMinPerWeek: values7['moderate_activity'],
    intensiveMinPerWeek: values7['intensive_activity'],
    strengthMinPerWeek: values7['strength'],
  );
  return s30.withRecent(s7);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Radar (WO1, WO2)', () {
    test('WO1: berechnet Prozent vom Ziel für ab N, unter N und Bereich a-b inkl. Kappe 150 %', () {
      final snap = _snapshot(
        values30: const {
          'sleep_duration': 7.0, // Bereich 7-8 -> 7/7 = 1.00
          'sleep_regularity': 75.0, // ab 75 -> 75/75 = 1.00
          'resting_hr': 58.0, // unter 58 -> 58/58 = 1.00
          'steps': 12000.0, // ab 8000 -> 1.50
          'moderate_activity': 300.0, // ab 150 -> 2.00 -> gekappt 1.50
          'intensive_activity': 90.0, // ab 45 -> 2.00 -> gekappt 1.50
          'strength': 60.0, // Bereich 30-60 -> 60/30 = 2.00 -> gekappt 1.50
        },
        values7: const {
          'sleep_duration': 8.4, // 8.4/7 = 1.20
          'sleep_regularity': 60.0, // 60/75 = 0.80
          'resting_hr': 50.0, // 58/50 = 1.16
          'steps': 4000.0, // 4000/8000 = 0.50
          'moderate_activity': 75.0, // 75/150 = 0.50
          'intensive_activity': 22.5, // 22.5/45 = 0.50
          'strength': 15.0, // 15/30 = 0.50
        },
      );

      final radar = computeRadar(snap);
      expect(radar, isNotNull);
      expect(radar!.axes.length, 7);

      final byKey = {for (final a in radar.axes) a.key: a};
      expect(byKey['sleep_duration']!.ratio30, closeTo(1.0, 0.001));
      expect(byKey['sleep_duration']!.ratio7, closeTo(1.2, 0.001));
      expect(byKey['sleep_regularity']!.ratio30, closeTo(1.0, 0.001));
      expect(byKey['sleep_regularity']!.ratio7, closeTo(0.8, 0.001));
      expect(byKey['resting_hr']!.ratio30, closeTo(1.0, 0.001));
      expect(byKey['resting_hr']!.ratio7, closeTo(58.0 / 50.0, 0.001));
      expect(byKey['steps']!.ratio30, closeTo(1.5, 0.001));
      expect(byKey['steps']!.ratio7, closeTo(0.5, 0.001));
      expect(byKey['moderate_activity']!.ratio30, closeTo(1.5, 0.001));
      expect(byKey['intensive_activity']!.ratio30, closeTo(1.5, 0.001));
      expect(byKey['strength']!.ratio30, closeTo(1.5, 0.001));
      expect(radar.hasRecent, isTrue);
    });

    test('WO1: liefert null wenn Körperalter nicht bereit ist', () {
      final snap = _snapshot(ready: false);
      expect(computeRadar(snap), isNull);
    });

    test('WO2: fehlende Faktoren entfallen als Achse und erscheinen nie als 0', () {
      final snap = _snapshot(
        values30: const {
          'sleep_duration': 7.5,
          'sleep_regularity': null,
          'resting_hr': 55.0,
          'steps': 8000.0,
          'moderate_activity': null,
          'intensive_activity': null,
          'strength': null,
        },
        values7: const {
          'sleep_duration': 7.0,
          'resting_hr': null,
          'steps': 9000.0,
        },
      );

      final radar = computeRadar(snap);
      expect(radar, isNotNull);
      expect(
        radar!.axes.map((a) => a.key).toList(),
        ['sleep_duration', 'resting_hr', 'steps'],
      );
      final rhr = radar.axes.firstWhere((a) => a.key == 'resting_hr');
      expect(rhr.ratio7, isNull);
    });

    test('WO1/WO2: bei weniger als 3 Faktoren liefert Radar null', () {
      final snap = _snapshot(
        values30: const {
          'sleep_duration': 7.5,
          'resting_hr': 55.0,
        },
        values7: const {},
      );
      expect(computeRadar(snap), isNull);
    });
  });

  group('ISO-Kalenderwoche & Vier Wochen (WO4, WO5)', () {
    test('WO4: ISO-Kalenderwoche rechnet Jahreswechsel sauber (KW 52/53 -> KW 1)', () {
      // 2026 hat 53 ISO-Wochen (Donnerstag 31.12.2026 -> KW 53)
      expect(isoWeekNumber(DateTime(2026, 12, 28)), 53);
      expect(isoWeekNumber(DateTime(2026, 12, 31)), 53);
      expect(isoWeekNumber(DateTime(2027, 1, 1)), 53);
      expect(isoWeekNumber(DateTime(2027, 1, 3)), 53);
      expect(isoWeekNumber(DateTime(2027, 1, 4)), 1);

      // 30.12.2024 (Mo) gehört bereits zu KW 1 / 2025
      expect(isoWeekNumber(DateTime(2024, 12, 29)), 52);
      expect(isoWeekNumber(DateTime(2024, 12, 30)), 1);
      expect(isoWeekNumber(DateTime(2025, 1, 1)), 1);

      // 29.12.2025 (Mo) gehört zu KW 1 / 2026
      expect(isoWeekNumber(DateTime(2025, 12, 28)), 52);
      expect(isoWeekNumber(DateTime(2025, 12, 29)), 1);
    });

    test('WO4/WO5: bildet vier Mo-So-Wochen, schließt laufenden Tag aus und mittelt nur gemessene Tage', () {
      // Donnerstag 2026-12-17 -> KW 51 (Mo 14.12.), Vorwochen KW 48, 49, 50
      final now = DateTime(2026, 12, 17, 14, 0);
      final days = <ReportDay>[
        // KW 48 (23.11.–29.11.): nur 2 Tage gemessen -> Schnitt über 2, nicht 7
        const ReportDay('2026-11-23', values: {'strain': 10.0, 'tst_min': 420.0, 'rhr': 56.0, 'rmssd': 60.0, 'steps': 8000.0}),
        const ReportDay('2026-11-25', values: {'strain': 14.0, 'tst_min': 480.0, 'rhr': 54.0, 'rmssd': 70.0, 'steps': 10000.0}),
        // KW 49 (30.11.–06.12.): keine Werte -> bleibt null ("–")
        // KW 50 (07.12.–13.12.): 1 Tag gemessen
        const ReportDay('2026-12-09', values: {'strain': 12.0, 'tst_min': 450.0, 'rhr': 52.0, 'rmssd': 65.0, 'steps': 9000.0}),
        // KW 51 (14.12.–20.12.): Mo & Di gemessen, Do (17.12.) ist laufender Tag -> darf NICHT zählen
        const ReportDay('2026-12-14', values: {'strain': 8.0, 'tst_min': 480.0, 'rhr': 50.0, 'rmssd': 80.0, 'steps': 12000.0}),
        const ReportDay('2026-12-15', values: {'strain': 10.0, 'tst_min': 480.0, 'rhr': 52.0, 'rmssd': 80.0, 'steps': 12000.0}),
        const ReportDay('2026-12-17', values: {'strain': 20.0, 'tst_min': 300.0, 'rhr': 80.0, 'rmssd': 20.0, 'steps': 500.0}),
      ];

      final overview = computeWeekOverview(
        days,
        now: now,
        runningDay: '2026-12-17',
      );

      expect(overview.weeks.length, 4);
      expect(overview.weeks.map((w) => w.isoWeek).toList(), [48, 49, 50, 51]);
      expect(overview.weeks.last.isCurrent, isTrue);
      expect(overview.weeks.first.isCurrent, isFalse);

      // KW 48: Schnitt über 2 Tage
      expect(overview.weeks[0].strain, closeTo(12.0, 0.001));
      expect(overview.weeks[0].sleepHours, closeTo(7.5, 0.001));
      expect(overview.weeks[0].rhr, closeTo(55.0, 0.001));
      expect(overview.weeks[0].rmssd, closeTo(65.0, 0.001));

      // KW 49: leer -> null
      expect(overview.weeks[1].strain, isNull);
      expect(overview.weeks[1].sleepHours, isNull);
      expect(overview.weeks[1].rhr, isNull);
      expect(overview.weeks[1].rmssd, isNull);

      // KW 51: 17.12. (runningDay) ausgeschlossen -> nur 14.12. und 15.12.
      expect(overview.weeks[3].strain, closeTo(9.0, 0.001));
      expect(overview.weeks[3].sleepHours, closeTo(8.0, 0.001));
      expect(overview.weeks[3].rhr, closeTo(51.0, 0.001));
      expect(overview.weeks[3].rmssd, closeTo(80.0, 0.001));
    });

    test('WO4: Jahreswechsel-Fenster hält chronologische Reihenfolge', () {
      // Dienstag 2027-01-05 -> KW 1, davor KW 53, KW 52, KW 51
      final overview = computeWeekOverview(
        const [
          ReportDay('2026-12-15', values: {'strain': 10.0}),
          ReportDay('2027-01-04', values: {'strain': 12.0}),
        ],
        now: DateTime(2027, 1, 5, 12, 0),
        runningDay: '2027-01-05',
      );
      expect(overview.weeks.map((w) => w.isoWeek).toList(), [51, 52, 53, 1]);
      expect(overview.weeks[0].strain, closeTo(10.0, 0.001));
      expect(overview.weeks[3].strain, closeTo(12.0, 0.001));
    });

    test('WO4: Sommerzeit-Umstellung (23-Std.-Tag) verschiebt keinen Montag in die Vorwoche', () {
      // Sonntag 2026-03-29 ist Frühjahrsumstellung in Europe/Berlin (23 Std.).
      // Montag 2026-03-30 gehört zu KW 14, nicht zu KW 13.
      final overview = computeWeekOverview(
        const [
          ReportDay('2026-03-16', values: {'strain': 10.0}), // KW 12
          ReportDay('2026-03-23', values: {'strain': 11.0}), // KW 13
          ReportDay('2026-03-30', values: {'strain': 14.0}), // KW 14 (Mo nach DST)
          ReportDay('2026-04-06', values: {'strain': 16.0}), // KW 15 (laufende Woche)
        ],
        now: DateTime(2026, 4, 8, 12, 0),
        runningDay: '2026-04-08',
      );
      expect(overview.weeks.map((w) => w.isoWeek).toList(), [12, 13, 14, 15]);
      expect(overview.weeks[0].strain, closeTo(10.0, 0.001));
      expect(overview.weeks[1].strain, closeTo(11.0, 0.001));
      expect(overview.weeks[2].strain, closeTo(14.0, 0.001));
      expect(overview.weeks[3].strain, closeTo(16.0, 0.001));
    });
  });

  group('Basis-Modus-Erkennung (WO6)', () {
    test('WO6: Wechsel im Zeitraum markiert nur betroffene Wochen', () {
      final now = DateTime(2026, 12, 16, 12, 0);
      final days = const [
        ReportDay('2026-11-24', values: {'rhr': 55.0}), // KW 48 voll
        ReportDay('2026-12-02', values: {'rhr': 55.0}), // KW 49 voll
        ReportDay('2026-12-08', values: {'rhr': 55.0}), // KW 50 voll
        ReportDay('2026-12-11', values: {'rhr': 56.0}), // KW 50 basis
        ReportDay('2026-12-15', values: {'rhr': 56.0}), // KW 51 basis
      ];

      final overview = computeWeekOverview(
        days,
        now: now,
        runningDay: '2026-12-16',
        basisModeDates: const {'2026-12-11', '2026-12-15'},
      );

      expect(overview.hasModeTransition, isTrue);
      expect(overview.weeks[0].markedBasisMode, isFalse);
      expect(overview.weeks[1].markedBasisMode, isFalse);
      expect(overview.weeks[2].markedBasisMode, isTrue);
      expect(overview.weeks[3].markedBasisMode, isTrue);
    });

    test('WO6: alle Wochen im selben Modus (nur voll oder nur Basis) -> keine Markierung', () {
      final now = DateTime(2026, 12, 16, 12, 0);
      final days = const [
        ReportDay('2026-12-02', values: {'rhr': 55.0}),
        ReportDay('2026-12-15', values: {'rhr': 56.0}),
      ];

      final allFull = computeWeekOverview(
        days,
        now: now,
        runningDay: '2026-12-16',
        basisModeDates: const {},
      );
      expect(allFull.hasModeTransition, isFalse);
      expect(allFull.weeks.any((w) => w.markedBasisMode), isFalse);

      final allBasis = computeWeekOverview(
        days,
        now: now,
        runningDay: '2026-12-16',
        basisModeDates: const {'2026-12-02', '2026-12-15'},
      );
      expect(allBasis.hasModeTransition, isFalse);
      expect(allBasis.weeks.any((w) => w.markedBasisMode), isFalse);
    });
  });

  group('Wochensatz (WO7)', () {
    test('WO7: alle HRV- (+-8 %) und Schritte-Zweige (+-10 %) auf Deutsch und Englisch', () {
      // HRV +15 %, Schritte -20 %
      expect(
        buildWeekSentence(
          currentHrv: 69.0,
          priorHrv: 60.0,
          currentSteps: 8000.0,
          priorSteps: 10000.0,
          de: true,
        ),
        'Dein Herz ist ausgeruht, deine Beine weniger beschäftigt.',
      );
      expect(
        buildWeekSentence(
          currentHrv: 69.0,
          priorHrv: 60.0,
          currentSteps: 8000.0,
          priorSteps: 10000.0,
          de: false,
        ),
        'Your heart is rested, your legs less busy.',
      );

      // HRV -12 %, Schritte +15 %
      expect(
        buildWeekSentence(
          currentHrv: 52.8,
          priorHrv: 60.0,
          currentSteps: 11500.0,
          priorSteps: 10000.0,
          de: true,
        ),
        'Dein Herz braucht Ruhe, du warst viel unterwegs.',
      );

      // Beide im Schnitt
      expect(
        buildWeekSentence(
          currentHrv: 61.0,
          priorHrv: 60.0,
          currentSteps: 10500.0,
          priorSteps: 10000.0,
          de: true,
        ),
        'Dein Herz ist im Schnitt, Bewegung wie sonst.',
      );
    });

    test('WO7: fehlende Werte lassen nur den betroffenen Teil oder den ganzen Satz entfallen', () {
      // Nur HRV vorhanden
      expect(
        buildWeekSentence(
          currentHrv: 70.0,
          priorHrv: 60.0,
          currentSteps: null,
          priorSteps: 9000.0,
          de: true,
        ),
        'Dein Herz ist ausgeruht.',
      );

      // Nur Schritte vorhanden (Großschreibung am Satzanfang)
      expect(
        buildWeekSentence(
          currentHrv: null,
          priorHrv: 60.0,
          currentSteps: 12000.0,
          priorSteps: 10000.0,
          de: true,
        ),
        'Du warst viel unterwegs.',
      );

      // Beide fehlen -> null
      expect(
        buildWeekSentence(
          currentHrv: null,
          priorHrv: 60.0,
          currentSteps: 9000.0,
          priorSteps: null,
          de: true,
        ),
        isNull,
      );
    });
  });

  group('SQLite Basis-Modus-Abfrage (WO6)', () {
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'takt_week_overview_test.db';
    });

    setUp(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
      );
    });

    tearDownAll(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
      );
    });

    test('WO6: standardHrDatesInRange erkennt nur 0x2A37-Tage und ignoriert volle WHOOP- und Import-Tage', () async {
      final fullDay = DateTime(2026, 12, 8, 10, 0).millisecondsSinceEpoch ~/ 1000;
      final importDay = DateTime(2026, 12, 9, 10, 0).millisecondsSinceEpoch ~/ 1000;
      final basisDay = DateTime(2026, 12, 11, 10, 0).millisecondsSinceEpoch ~/ 1000;

      // Voller WHOOP-Tag (mit Beschleunigungssensor & counter > 0)
      await LocalDb.commitSyncBatch(
        const [],
        [
          Sample(
            tsEpoch: fullDay,
            counter: 42,
            hr: 65,
            ax: 0.1,
            ay: 0.2,
            az: 0.9,
          ),
        ],
        deviceFamily: 'gen5',
      );

      // Import-Zeile mit counter = 0, ax = null, aber source != null
      final db = await LocalDb.instance;
      await db.insert('decoded_onehz', {
        'device_id': LocalDb.kPrimaryDeviceId,
        'ts_ms': importDay * 1000,
        'counter': 0,
        'hr': 62,
        'source': 'whoop_import',
      });

      // Basis-Modus-Tag (0x2A37: counter = 0, ax = null, source = null)
      await LocalDb.commitStandardHrBatch(
        [
          Sample(
            tsEpoch: basisDay,
            counter: 0,
            hr: 68,
            rrIntervalsMs: const [880],
          ),
        ],
        deviceFamily: 'gen5',
      );

      final fromSec = DateTime(2026, 12, 1).millisecondsSinceEpoch ~/ 1000;
      final toSec = DateTime(2026, 12, 15).millisecondsSinceEpoch ~/ 1000;
      final dates = await LocalDb.standardHrDatesInRange(fromSec, toSec);

      expect(dates, contains('2026-12-11'));
      expect(dates, isNot(contains('2026-12-08')));
      expect(dates, isNot(contains('2026-12-09')));
    });
  });
}
