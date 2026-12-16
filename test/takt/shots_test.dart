// Bildschirmfotos zum Ansehen beim Gestalten: TAKT_SHOTS=1 flutter test test/takt/shots_test.dart
// Ohne die Variable laufen die Screens nur durch (kein Überlauf, kein Fehler).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/battery/battery.dart';
import 'package:openstrap_edge/takt/battery/battery_detail.dart';
import 'package:openstrap_edge/takt/battery/battery_week.dart';
import 'package:openstrap_edge/takt/claude/claude_report.dart' show ReportDay;
import 'package:openstrap_edge/takt/health/body_age.dart';
import 'package:openstrap_edge/takt/health/body_age_view.dart';
import 'package:openstrap_edge/takt/health/week_overview.dart';
import 'package:openstrap_edge/takt/journal/journal_config.dart';
import 'package:openstrap_edge/takt/journal/journal_tab.dart';
import 'package:openstrap_edge/takt/journal/morning_sheet.dart';
import 'package:openstrap_edge/takt/sleep/sleep_head.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:openstrap_edge/takt/sleep/sleep_score.dart';
import 'package:openstrap_edge/takt/today/activity_items.dart';
import 'package:openstrap_edge/takt/today/pulse_display.dart';
import 'package:openstrap_edge/takt/today/pulse_state.dart';
import 'package:openstrap_edge/takt/today/takt_today_screen.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/ui2/activity/picker.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart' show HomeData;
import 'package:openstrap_edge/ui2/screens/log_workout.dart';
import 'package:openstrap_edge/ui2/screens/driver_breakdown.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'sleep_head_test.dart' show view;
import 'support/night_fixture.dart';
import 'support/shot.dart';
import 'support/workout_fixture.dart';

Widget app(Widget home) => MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: RepaintBoundary(child: home),
    );

void main() {
  setUpAll(loadRealFonts);

  testWidgets('Schlaf-Tab ganz', (t) async {
    t.view.physicalSize = const Size(390, 4600);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
    await t.pumpWidget(app(Scaffold(
      body: TaktLook(child: SleepDetail(
        embedded: true,
        data: sleepData(),
        head: (_) => TaktSleepHead(view: view),
      )),
    )));
    await t.pumpAndSettle();
    await shot(t, find.byType(SleepDetail), 'schlaf_tab');
  });

  Future<void> detail(WidgetTester t, Widget w, String name) async {
    t.view.physicalSize = const Size(390, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(TaktLook(child: w)));
    await t.pumpAndSettle();
    await shot(t, find.byType(Scaffold).first, name);
  }

  testWidgets('Detailscreens', (t) async {
    final now = DateTime.now();
    List<({int t, double v})> pts(int n, double base) => [
          for (var i = 0; i < n; i++)
            (
              t: DateTime(now.year, now.month, now.day - (n - 1 - i), 12).millisecondsSinceEpoch ~/ 1000,
              v: base + (i % 5) * 2.0,
            ),
        ];
    await detail(t, MetricDetail('hrv', data: MetricData(series: pts(30, 60), daysAvailable: 30)), 'hrv');
    final day = DateTime(now.year, now.month, now.day);
    final start = day.add(const Duration(hours: 17)).millisecondsSinceEpoch ~/ 1000;
    await detail(
        t,
        DayStrainDetail(
          data: DayStrainData(
              day: day,
              curve: [for (var i = 0; i < 96; i++) i < 68 ? i * .1 : 6.8 + (i - 68) * .2],
              strain: 12.4,
              zoneMin: const [120, 60, 25, 10, 2],
              peakHr: 171,
              wornMin: 900),
          acts: [(start, start + 84 * 60)],
        ),
        'strain');
    final breakdown = [
      {'label': 'hrv', 'used': true, 'weight': .4, 'weighted_contribution': -6.2, 'past_mdc': true},
      {'label': 'rhr', 'used': true, 'weight': .3, 'weighted_contribution': 3.1, 'past_mdc': false},
      {'label': 'resp', 'used': false, 'weight': .15, 'note': 'need_baseline:have=2,need=7'},
    ];
    await detail(
        t,
        ReadinessDetail(
          data: ReadinessData(
            readiness: Metric.parse({'value': 62, 'unit': '%'}),
            breakdown: breakdown,
            inputsUsed: 2,
            series: [for (var i = 0; i < 20; i++) 40.0 + (i * 7) % 50],
          ),
          facts: driverFacts(breakdown: breakdown, baselines: const {
            'hrv': {'value': 41.2, 'baseline': 58.4, 'spread': 6.1, 'delta': -17.2},
            'resting_hr': {'value': 54.0, 'baseline': 53.0, 'spread': 2.0, 'delta': 1.0},
          }),
        ),
        'erholung');
  });

  testWidgets('Training und Nachtragen (Feature 08)', (t) async {
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
    await detail(t, ActivitySummary(handball(), weightKg: 75), 'training');
    await detail(t, LogWorkout(spans: const [], now: DateTime(2026, 11, 8, 18, 30)), 'nachtragen');
  });

  testWidgets('Feinschliff Training (Feature 09)', (t) async {
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
    await detail(t, ActivityPicker(weightKg: 75, onPick: (_, _) {}), 'sportart');
    // Training mit abgelesener Minute.
    await detail(t, ActivitySummary(handball(), weightKg: 75), 'training_ablesen');
    final box = t.getRect(find.byKey(const ValueKey('takt-hr-scrub')));
    await t.tapAt(Offset(box.left + box.width * .3, box.center.dy));
    await t.pump();
    await shot(t, find.byType(Scaffold).first, 'training_ablesen');
    // Nachtragen mit Puls: 18:05 bis 18:55 hoch, gewählt 18:00 bis 19:00.
    int sec(int h, int m) => DateTime(2026, 11, 8, h, m).millisecondsSinceEpoch ~/ 1000;
    await detail(
        t,
        LogWorkout(
          spans: const [],
          now: DateTime(2026, 11, 8, 20),
          start: DateTime(2026, 11, 8, 18),
          end: DateTime(2026, 11, 8, 19),
          hrSamples: (a, b) async => [
            for (var s = a; s <= b; s += 20)
              (s, s >= sec(18, 5) && s < sec(18, 55) ? 140 + (s ~/ 60 % 9) * 6 : 88 + (s ~/ 60 % 5) * 3),
          ],
        ),
        'nachtragen_puls');
    final box2 = t.getRect(find.byKey(const ValueKey('takt-hr-scrub')));
    await t.tapAt(Offset(box2.left + box2.width * 35 / 119, box2.center.dy));
    await t.pump();
    await shot(t, find.byType(Scaffold).first, 'nachtragen_puls');
  });

  testWidgets('Batterie (Feature 04)', (t) async {
    await detail(
        t,
        BatteryDetail(
          data: BatteryDetailData(
            morning: 78,
            strain: 11.4,
            strainCurve: [
              for (var i = 0; i < 1440; i++)
                i < 7 * 60 ? null : (i > 18 * 60 ? null : (i < 17 * 60 ? (i - 420) / 160 : 3.75 + (i - 1020) / 8.6))
            ],
          ),
        ),
        'batterie');
    final today = DateTime(2026, 11, 9);
    await detail(
        t,
        Scaffold(body: Padding(
          padding: const EdgeInsets.all(16),
          child: TaktBatteryWeek(
            today: today,
            days: [
              for (var i = 0; i < 7; i++)
                BatteryDay(
                  day: DateTime(2026, 11, 3 + i),
                  morning: i == 2 ? null : <double>[80, 70, 0, 55, 66, 74, 78][i],
                  strain: <double>[6, 16, 0, 18, 9, 12, 11.4][i],
                ),
            ],
          ),
        )),
        'batterie_woche');
  });

  testWidgets('Heute ohne erkannte Nacht (16.12.)', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(Scaffold(
      body: TaktLook(child: TaktTodayView(
        data: HomeData(steps: Metric.parse({'value': 1240})),
        pulse: const PulseView(state: PulseState(PulseKind.live, bpm: 64), trace: [62, 64, 63]),
        now: DateTime(2026, 11, 26, 8, 42),
        onRing: (_) {},
      )),
    )));
    await t.pump();
    await shot(t, find.byType(Scaffold).first, 'heute_ohne_nacht');
  });

  testWidgets('README Galerie (Phone-Format)', (t) async {
    Future<void> phone(Widget w, String name) async {
      t.view.physicalSize = const Size(400, 865);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
      await t.pumpWidget(app(TaktLook(child: w)));
      await t.pumpAndSettle();
      await shot(t, find.byType(Scaffold).first, name);
    }

    final today = DateTime(2026, 11, 9, 18, 30);
    final home = HomeData(
      readiness: Metric.parse({'value': 81, 'unit': '%'}),
      sleepMin: Metric.parse({'value': 452, 'unit': 'min'}),
      sleepNeedMin: Metric.parse({'value': 470, 'unit': 'min'}),
      rhr: Metric.parse({'value': 52, 'unit': 'bpm'}),
      steps: Metric.parse({'value': 8940, 'unit': 'steps'}),
      strain: Metric.parse({'value': 12.4, 'unit': ''}),
      calories: Metric.parse({'value': 740, 'unit': 'kcal'}),
    );
    final startTs = DateTime(2026, 11, 9, 17).millisecondsSinceEpoch ~/ 1000;
    await phone(
      Scaffold(
        body: TaktTodayView(
          data: home,
          pulse: const PulseView(
            state: PulseState(PulseKind.live, bpm: 64),
            trace: [
              58, 60, 62, 65, 64, 61, 59, 60, 63, 66,
              64, 62, 61, 63, 67, 65, 63, 62, 64, 66,
              65, 63, 62, 64, 65, 64, 63, 64,
            ],
          ),
          lastData: today.subtract(const Duration(minutes: 4)),
          hrv: Metric.parse({'value': 74, 'unit': 'ms'}),
          sleepScore: const NightScore(
            score: 86,
            duration: 94,
            efficiency: 88,
            regularity: 78,
          ),
          strainPeak: 12.4,
          now: today,
          onStart: () {},
          onLog: () {},
          items: [
            ActivityItem(
              id: 'handball-1',
              startTs: startTs,
              endTs: startTs + 75 * 60,
              type: 'Handball',
              detected: false,
              durationMin: 75,
              avgHr: 152,
              maxHr: 184,
              strain: 12.4,
              calories: 640,
            ),
          ],
          week: [
            for (var i = 0; i < 7; i++)
              BatteryDay(
                day: DateTime(2026, 11, 3 + i),
                morning: <double>[82, 74, 65, 58, 70, 77, 81][i],
                strain: <double>[7.2, 14.5, 11.0, 16.1, 8.4, 10.9, 12.4][i],
              ),
          ],
        ),
      ),
      'readme_today',
    );

    await phone(
      Scaffold(
        body: SleepDetail(
          embedded: true,
          data: sleepData(),
          head: (_) => TaktSleepHead(view: view),
        ),
      ),
      'readme_sleep',
    );

    await phone(
      BatteryDetail(
        data: BatteryDetailData(
          morning: 81,
          strain: 12.4,
          strainCurve: [
            for (var i = 0; i < 1440; i++)
              i < 7 * 60 ? null : (i > 19 * 60 ? null : (i < 17 * 60 ? (i - 420) / 140 : 4.28 + (i - 1020) / 14.7))
          ],
        ),
      ),
      'readme_battery',
    );

    final ageSnap = BodyAgeCalculator.calculate(
      realAge: 34,
      dataDays: 28,
      avgSleepHours: 7.5,
      avgSri: 81,
      avgRhr: 52,
      avgSteps: 8940,
      moderateMinPerWeek: 155,
      intensiveMinPerWeek: 38,
      strengthMinPerWeek: 50,
      prevWeekDelta: -0.4,
    );
    await phone(TaktBodyAgeDetail(snapshot: ageSnap), 'readme_body_age');
    await phone(ActivitySummary(handball(), weightKg: 75), 'readme_workout');

    SharedPreferences.setMockInitialValues({});
    await phone(
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: MorningSheet(
            // Für das öffentliche README ohne die privaten Fragen (J20).
            config: JournalConfig([
              for (final q in JournalConfig.standardQuestions)
                if (!q.isPrivate) q,
            ]),
            calYesterday: '2026-11-08',
            calToday: '2026-11-09',
            initialYesterdayAnswers: const {
              'vitamin_d': 1.0,
              'read_evening': 1.0,
              'meat': 0.0,
            },
            initialTodayAnswers: const {
              'feeling': 3.0,
            },
            onSave: (_, _) async {},
            onDismiss: () async {},
            onOpenFullJournal: () {},
          ),
        ),
      ),
      'readme_morning_sheet',
    );

    await phone(
      const Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: JournalTab(),
          ),
        ),
      ),
      'readme_journal',
    );
  });

  testWidgets('Feature 19: Wochenüberblick im Körperalter-Screen (hell & dunkel)', (t) async {
    t.view.physicalSize = const Size(780, 4400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    final base = BodyAgeCalculator.calculate(
      realAge: 28,
      dataDays: 28,
      avgSleepHours: 7.4,
      avgSri: 80,
      avgRhr: 55,
      avgSteps: 8900,
      moderateMinPerWeek: 175,
      intensiveMinPerWeek: 50,
      strengthMinPerWeek: 45,
      prevWeekDelta: -0.3,
    );
    final week = BodyAgeCalculator.calculate(
      realAge: 28,
      dataDays: 7,
      avgSleepHours: 7.8,
      avgSri: 84,
      avgRhr: 52,
      avgSteps: 7600,
      moderateMinPerWeek: 195,
      intensiveMinPerWeek: 60,
      strengthMinPerWeek: 35,
    );
    final snap = base.withRecent(week);
    final weeks = computeWeekOverview(
      const [
        ReportDay('2026-11-24', values: {'strain': 11.4, 'tst_min': 435, 'rhr': 56, 'rmssd': 61, 'steps': 9200}),
        ReportDay('2026-12-02', values: {'strain': 13.8, 'tst_min': 450, 'rhr': 55, 'rmssd': 63, 'steps': 9600}),
        ReportDay('2026-12-09', values: {'strain': 12.1, 'tst_min': 442, 'rhr': 54, 'rmssd': 64, 'steps': 9100}),
        ReportDay('2026-12-14', values: {'strain': 10.6, 'tst_min': 472, 'rhr': 52, 'rmssd': 74, 'steps': 7400}),
      ],
      now: DateTime(2026, 12, 16, 12, 0),
      runningDay: '2026-12-16',
      basisModeDates: const {'2026-12-14'},
    );

    await t.pumpWidget(app(TaktLook(
      child: TaktBodyAgeDetail(snapshot: snap, initialWeeks: weeks),
    )));
    await t.pumpAndSettle();
    await shot(t, find.byType(RepaintBoundary).first, 'body_age_overview_light');

    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: RepaintBoundary(
        child: TaktLook(
          child: TaktBodyAgeDetail(snapshot: snap, initialWeeks: weeks),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await shot(t, find.byType(RepaintBoundary).first, 'body_age_overview_dark');
  });
}
