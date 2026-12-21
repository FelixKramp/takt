import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/sleep/night_log.dart';
import 'package:openstrap_edge/takt/sleep/sleep_score.dart';
import 'package:openstrap_edge/takt/sleep/sleep_tab_data.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';

int ts(int y, int m, int d, int h, int min) =>
    DateTime(y, m, d, h, min).millisecondsSinceEpoch ~/ 1000;
int noon(String day) => DateTime.parse('$day 12:00:00').millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> chart(Map<String, num> byDay) => {
      'points': [
        for (final e in byDay.entries) {'t': noon(e.key), 'v': e.value},
      ],
    };

final night = <String, dynamic>{
  'has_sleep': true,
  'duration_min': 432,
  'in_bed_min': 485,
  'awake_min': 53,
  'efficiency': 0.89,
  'onset_ts': ts(2026, 11, 7, 23, 48),
  'wake_ts': ts(2026, 11, 8, 7, 6),
  'hypnogram': [
    {'t': ts(2026, 11, 7, 23, 48), 'stage': 'wake'},
    {'t': ts(2026, 11, 7, 23, 58), 'stage': 'light'},
    {'t': ts(2026, 11, 8, 3, 0), 'stage': 'wake'},
    {'t': ts(2026, 11, 8, 3, 10), 'stage': 'deep'},
    {'t': ts(2026, 11, 8, 7, 6), 'stage': 'light'},
  ],
};

final insights = <String, dynamic>{
  'sleep_coach': {
    'need': {'value': {'need_sec': 510 * 60}},
    'strain_bonus_min': 30,
    'nap_credit_min': 0,
    'bedtime': {'value': {'bedtime_min_of_day': 1395}},
    'wake': {'value': {'wake_min_of_day': 420}},
  },
  'regularity': {
    'value': {
      'sri': 74,
      'pairs': [
        {'date': '2026-11-08', 'sri': 76},
        {'date': '2026-11-07', 'sri': 70},
      ],
    },
  },
};

TaktSleepView build({Map<String, NightNote> log = const {}, Map<String, dynamic>? n}) =>
    buildSleepView(
      d: SleepData(day: '2026-11-08', night: n ?? night, awakenings: 9),
      insights: insights,
      sleepChart: chart({'2026-11-07': 400, '2026-11-06': 470, '2026-11-02': 300}),
      effChart: chart({'2026-11-07': 90, '2026-11-06': 85, '2026-11-02': 80}),
      windows: [
        {'date': '2026-11-07', 'onset_ts': ts(2026, 11, 6, 23, 30), 'wake_ts': ts(2026, 11, 7, 6, 50)},
      ],
      log: log,
    );

void main() {
  test('C1/C4: letzte Nacht mit Bedarf aus der Notiz vom Vortag', () {
    final v = build(log: {'2026-11-07': const NightNote(needMin: 480, debtMin: 18, strainMin: 12)});
    expect(v.sleptMin, 432);
    expect(v.needMin, 480);
    // 7 T. = (70+76)/2 = 73, 28 T. = 73 → Kombi 73 (nicht mehr allein Vortag 76).
    // 0,6·81 + 0,2·(89−80)/15·100 + 0,2·(73−50)/50·100 = 69,8 → 70
    expect(v.regularity, 73);
    expect(v.regularity7, 73);
    expect(v.regularity28, 73);
    expect(v.regularityPrevDay, 76);
    expect(v.score.score, 70, reason: '81 · 60 · 46');
    expect(v.score.band, ScoreBand.okay);
    expect(v.needParts?.baseMin, 450);
  });

  test('C1: ohne Notiz zählt der heutige Bedarf ohne die heutige Belastung', () {
    final v = build();
    expect(v.needMin, 480, reason: '510 − 30');
    expect(v.needParts, isNull);
  });

  test('C5: sieben Nächte, älteste zuerst, Lücken bleiben', () {
    final v = build();
    expect(v.nights.map((n) => n.day), [
      '2026-11-02', '2026-11-03', '2026-11-04', '2026-11-05', '2026-11-06', '2026-11-07', '2026-11-08',
    ]);
    expect(v.nights.last.score, v.score.score);
    expect(v.nights[3].score, isNull, reason: 'keine Daten am 5.11.');
    expect(v.nights[5].score, isNotNull);
  });

  test('C7: Regelmäßigkeit pro Nacht, Zeiten ab 20 Uhr, Empfehlung aus der Notiz', () {
    final v = build(log: {'2026-11-06': const NightNote(needMin: 480, bedRec: 1380, wakeRec: 420)});
    expect(v.regularity, 73);
    expect(v.regularityPrevDay, 76);
    expect(v.week, hasLength(6));
    final fri = v.week.firstWhere((w) => w.day == '2026-11-07');
    expect(fri.bed, 210, reason: '23:30 ist 3,5 Std nach 20 Uhr');
    expect(fri.wake, 650);
    expect(fri.bedRec, 180);
    expect(fri.wakeRec, 660);
    final sat = v.week.last;
    expect(sat.bed, 228);
    expect(sat.bedRec, isNull, reason: 'keine Notiz vom 7.11. mit Empfehlung');
    expect(v.bedRecTonight, 1395);
    expect(v.wakeRecTonight, 420);
  });

  test('C8: Effizienz, Wachphasen aus dem Hypnogramm, Aufwachereignisse', () {
    final v = build();
    expect(v.effPct, closeTo(89, 0.001));
    expect(v.awakenings, 9);
    expect(v.awake, hasLength(2));
    expect(v.awake.first.from, 0);
    expect(v.asleep, isNotEmpty);
    for (final r in [...v.asleep, ...v.awake]) {
      expect(r.from, inInclusiveRange(0, 1));
      expect(r.to, inInclusiveRange(0, 1));
    }
  });

  test('C10: korrigierte Nacht, der Score rechnet mit den neuen Werten', () {
    final before = build().score.score!;
    final after = build(n: {...night, 'duration_min': 300}).score.score!;
    expect(after, lessThan(before));
  });

  test('C2: ohne Nacht kein Score, aber die Empfehlung für heute', () {
    final v = buildSleepView(
      d: const SleepData(),
      insights: insights,
      sleepChart: null,
      effChart: null,
      windows: const [],
      log: const {},
    );
    expect(v.hasNight, isFalse);
    expect(v.score.score, isNull);
    expect(v.bedRecTonight, 1395);
  });

  test('C1/C7: 50/50 aus 7 und 28 Tagen, zwei späte Nächte ergeben nicht 98', () {
    // 2026-11-01..2026-11-10: ältere 10 Nächte alle bei 60
    // 2026-11-15..2026-11-21: letzte 7 Tage: 6 Nächte bei 80, letzte Nacht (So→Mo) 98
    final pairs = <Map<String, dynamic>>[
      for (var d = 1; d <= 10; d++)
        {'date': '2026-11-${d.toString().padLeft(2, '0')}', 'sri': 60, 'agreement': 1152, 'cases': 1440},
      for (var d = 15; d <= 20; d++)
        {'date': '2026-11-$d', 'sri': 80, 'agreement': 1296, 'cases': 1440},
      {'date': '2026-11-21', 'sri': 98, 'agreement': 1426, 'cases': 1440},
    ];
    final v = buildSleepView(
      d: SleepData(
        day: '2026-11-21',
        night: {...night, 'onset_ts': ts(2026, 11, 21, 1, 43), 'wake_ts': ts(2026, 11, 21, 9, 55)},
      ),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {'value': {'sri': 50, 'pairs': pairs}},
      },
      sleepChart: chart({'2026-11-20': 432}),
      effChart: chart({'2026-11-20': 89}),
      windows: const [],
      log: const {},
    );
    // 7 Tage (15..21): (6*1296 + 1426) / (7*1440) = 9202/10080 -> 200*p - 100 = 82,58 → 83
    // 28 Tage (25.10..21.11): (10*1152 + 9202) / (17*1440) = 20722/24480 -> 69,30 → 69
    // Kombi 50/50 = 75,94 → 76 (Vortag allein war 98!)
    expect(v.regularity7, 83);
    expect(v.regularity28, 69);
    expect(v.regularityPrevDay, 98);
    expect(v.regularity, 76);
    expect(v.score.regularity, closeTo((75.94 - 50) / 50 * 100, 0.5));
  });

  test('C1/C7: nach beobachteten Minuten gewichtet und ohne Zukunftsdaten je Nacht', () {
    final pairs = <Map<String, dynamic>>[
      {'date': '2026-11-06', 'sri': 50, 'agreement': 300, 'cases': 400},
      {'date': '2026-11-07', 'sri': 100, 'agreement': 1400, 'cases': 1400},
      // Zukunft für den 7.11. — darf den 7.11.-Balken nicht beeinflussen
      {'date': '2026-11-08', 'sri': 0, 'agreement': 720, 'cases': 1440},
    ];
    final v = buildSleepView(
      d: SleepData(day: '2026-11-08', night: {...night, 'duration_min': 480, 'efficiency': 0.95}),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {'value': {'sri': 99, 'pairs': pairs}},
      },
      sleepChart: chart({'2026-11-07': 480, '2026-11-08': 480}),
      effChart: chart({'2026-11-07': 95, '2026-11-08': 95}),
      windows: const [],
      log: const {},
    );
    // 7.11.: (300+1400)/(400+1400) = 1700/1800 -> SRI 88,89 -> Score-Teil 77,78
    // Dauer 100*0,6 + Eff 100*0,2 + Reg 77,78*0,2 = 95,56 → 96
    final sat = v.nights.firstWhere((n) => n.day == '2026-11-07');
    expect(sat.score, 96);
    // 8.11.: (300+1400+720)/(400+1400+1440) = 2420/3240 -> SRI 49,38 -> Score-Teil 0
    // Dauer 100*0,6 + Eff 100*0,2 + Reg 0*0,2 = 80
    expect(v.regularity, 49);
    expect(v.nights.last.score, 80);
  });

  test('C2/C7: Pause > 7 Tage nutzt 28-Tage-Wert; keine Paare in 28 Tagen bleibt null', () {
    final oldPair = buildSleepView(
      d: SleepData(day: '2026-11-20', night: night),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {
          'value': {
            'sri': 95,
            'pairs': [
              {'date': '2026-11-01', 'sri': 78, 'agreement': 1282, 'cases': 1440},
            ],
          },
        },
      },
      sleepChart: null,
      effChart: null,
      windows: const [],
      log: const {},
    );
    expect(oldPair.regularity7, isNull);
    expect(oldPair.regularity28, 78);
    expect(oldPair.regularityPrevDay, isNull);
    expect(oldPair.regularity, 78);

    final tooOld = buildSleepView(
      d: SleepData(day: '2026-11-20', night: night),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {
          'value': {
            'sri': 95,
            'pairs': [
              {'date': '2026-10-01', 'sri': 95, 'agreement': 1404, 'cases': 1440},
            ],
          },
        },
      },
      sleepChart: null,
      effChart: null,
      windows: const [],
      log: const {},
    );
    expect(tooOld.regularity7, isNull);
    expect(tooOld.regularity28, isNull);
    expect(tooOld.regularityPrevDay, isNull);
    expect(tooOld.regularity, isNull, reason: 'kein Rückfall auf älteren Gesamtwert');
    expect(tooOld.score.missing, contains(ScorePart.regularity));
  });

  test('C7: DST-Wechsel am 25.10. verschiebt das 28-Tage-Fenster nicht', () {
    final v = buildSleepView(
      d: SleepData(day: '2026-11-08', night: {...night, 'duration_min': 480, 'efficiency': 0.95}),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {
          'value': {
            'pairs': [
              // Genau 27 Tage vor 2026-11-08 → noch drin
              {'date': '2026-10-12', 'sri': 80},
              // 28 Tage vor 2026-11-08 → draußen
              {'date': '2026-10-11', 'sri': 20},
            ],
          },
        },
      },
      sleepChart: null,
      effChart: null,
      windows: const [],
      log: const {},
    );
    expect(v.regularity28, 80);
    expect(v.regularity7, isNull);
    expect(v.regularity, 80);
  });

  test('C1/C7: verwirft kaputte Daten/Zählfelder, dedupliziert je Tag und mischt sauber', () {
    final v = buildSleepView(
      d: SleepData(day: '2026-11-08', night: night),
      insights: {
        'sleep_coach': insights['sleep_coach'],
        'regularity': {
          'value': {
            'pairs': [
              // ungültige Datumsstrings
              {'date': '2026-11-7', 'sri': 99},
              {'date': '2026-11-08T00:00:00', 'sri': 99},
              {'date': '2026-02-30', 'sri': 99},
              // ungültige Zählfelder: agreement > cases, cases == 0, fehlendes Gegenstück
              {'date': '2026-11-05', 'sri': 90, 'agreement': 1500, 'cases': 1440},
              {'date': '2026-11-04', 'sri': 90, 'agreement': 100, 'cases': 0},
              {'date': '2026-11-03', 'sri': 90, 'agreement': 500},
              // doppelter Tag: letzter Eintrag gewinnt
              {'date': '2026-11-07', 'sri': 10, 'agreement': 792, 'cases': 1440},
              {'date': '2026-11-07', 'sri': 80, 'agreement': 1296, 'cases': 1440},
              // gültiges Paar ohne Zählfelder (gemischtes Fenster → Mittelwert von sri)
              {'date': '2026-11-08', 'sri': 60},
            ],
          },
        },
      },
      sleepChart: null,
      effChart: null,
      windows: const [],
      log: const {},
    );
    // Nur 2026-11-07 (80) und 2026-11-08 (60) sind gültig → Mittelwert 70.
    expect(v.regularityPrevDay, 60);
    expect(v.regularity7, 70);
    expect(v.regularity28, 70);
    expect(v.regularity, 70);
  });
}
