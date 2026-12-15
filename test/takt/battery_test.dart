// Feature 04: Batterie statt Erholung.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/takt/battery/battery.dart';
import 'package:openstrap_edge/takt/battery/battery_detail.dart';
import 'package:openstrap_edge/takt/battery/battery_week.dart';
import 'package:openstrap_edge/takt/battery/load_recovery_week.dart';
import 'package:openstrap_edge/takt/detail/value_card.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/takt/today/dial_ring.dart';
import 'package:openstrap_edge/takt/today/pulse_display.dart';
import 'package:openstrap_edge/takt/today/pulse_state.dart';
import 'package:openstrap_edge/takt/today/takt_today_screen.dart';
import 'package:openstrap_edge/ui2/charts.dart' show LineChart;
import 'package:openstrap_edge/ui2/screens/driver_breakdown.dart' show driverFacts;
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/shot.dart' show loadRealFonts;

Metric m(num v) => Metric.parse({'value': v, 'unit': ''});
Finder _key(String k) => find.byKey(ValueKey(k));
int sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

const livePulse = PulseView(state: PulseState(PulseKind.live, bpm: 72), trace: [70, 72]);

Future<void> pump(WidgetTester t, Widget w, {double width = 390, double scale = 1}) async {
  t.view.physicalSize = Size(width, 2000);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    locale: const Locale('de'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: TaktLook(child: Scaffold(body: w)),
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadRealFonts);

  group('Rechnung', () {
    test('D1: ohne Belastung bleibt die Ladung vom Morgen', () {
      expect(batteryLeft(78, 0), 78);
    });

    test('D2: sanftere Kurve, Beispiele aus der Spec', () {
      expect(batteryLeft(78, 6), 66);
      expect(batteryLeft(78, 14), 36);
      expect(batteryLeft(78, 16), 26);
      expect(batteryLeft(78, 21), 0);
      expect(batteryLeft(78, 25), 0, reason: 'über 21 bleibt leer');
    });

    test('Randfall: ohne Strain bleibt die Ladung stehen', () {
      expect(batteryLeft(78, null), 78);
    });

    test('D4: Kurve pro Minute aus der Strain-Kurve, Lücken bleiben Lücken', () {
      expect(batteryCurve(78, [0, null, 6, 14]), [78, null, 66, 36]);
    });

    test('B2: sinkt der Strain am Abend, lädt die Batterie nicht wieder auf', () {
      expect(batteryCurve(78, [10.74, 9.38, null, 6]),
          [batteryLeft(78, 10.74), batteryLeft(78, 10.74), null, batteryLeft(78, 10.74)]);
    });

    test('B2′: überall der höchste Strain des Tages', () {
      expect(peakStrain(9.38, [10.74, 9.38]), 10.74);
      expect(peakStrain(null, [null]), isNull);
      final today = DateTime(2026, 11, 9);
      final y = DateTime(2026, 11, 8);
      final week = batteryWeek(
        recovery: [(t: sec(DateTime(2026, 11, 8, 7)), v: 50)],
        strain: [(t: sec(DateTime(2026, 11, 8, 7)), v: 12)],
        today: today,
        todayMorning: 78,
        todayStrain: 9.38,
        peaks: {y: 18, today: 10.74},
      );
      expect(week[5].strain, 18);
      expect(week[5].over, isTrue, reason: 'der Höchststand zog unter 20 %');
      expect(week[6].left, batteryLeft(78, 10.74));
    });

    test('B1: heute ohne frische Erholung bleibt leer, auch wenn der Verlauf einen Wert hat', () {
      final today = DateTime(2026, 11, 9);
      final week = batteryWeek(
        recovery: [(t: sec(DateTime(2026, 11, 9, 3)), v: 34)],
        strain: const [],
        today: today,
      );
      expect(week.last.morning, isNull);
      expect(week.last.left, isNull);
    });

    test('D6, D7: sieben Tage aus den Verläufen, heute aus den frischen Werten', () {
      final today = DateTime(2026, 11, 9);
      ({int t, double v}) pt(int daysAgo, double v) =>
          (t: sec(DateTime(2026, 11, 9 - daysAgo, 7)), v: v);
      final week = batteryWeek(
        recovery: [pt(6, 80), pt(5, 70), pt(3, 50), pt(1, 78)],
        strain: [pt(6, 6), pt(5, 16), pt(3, 18), pt(1, 14), pt(0, 3)],
        today: today,
        todayMorning: 62,
        todayStrain: 13.8,
      );
      expect(week.length, 7);
      expect(week.first.day, DateTime(2026, 11, 3));
      expect(week.last.day, today);
      expect(week[0].left, batteryLeft(80, 6));
      expect(week[2].morning, isNull, reason: 'ohne Erholung leer');
      expect(week[2].left, isNull);
      expect(week[3].over, isTrue, reason: '50 % und Strain 18: unter 20 %');
      expect(week[1].over, isFalse);
      expect(week[6].left, batteryLeft(62, 13.8));
    });
  });

  group('Ring', () {
    final full = HomeData(readiness: m(62), strain: m(13.8), sleepMin: m(432), sleepNeedMin: m(480));

    testWidgets('D3: erster Ring heißt Batterie, zeigt Flüssigkeits-Füllstand ohne „von X %“',
        (t) async {
      await pump(t, TaktTodayView(data: full, pulse: livePulse));
      final first = find.byType(DialRing).first;
      expect(find.descendant(of: first, matching: find.text('Batterie')), findsOneWidget);
      expect(find.descendant(of: first, matching: find.text('${batteryLeft(62, 13.8)}')),
          findsOneWidget);
      expect(find.descendant(of: first, matching: find.text('von 62 %')), findsNothing);
      final ring = t.widget<DialRing>(first);
      expect(ring.liquidFrac, closeTo(batteryLeft(62, 13.8) / 100, 0.001));
      expect(ring.peakFrac, closeTo(0.62, 0.001));
      expect(find.text('Erholung'), findsNothing);
    });

    testWidgets('D5: ohne Erholung Strich und der Grund des Erholungsrings', (t) async {
      const d = HomeData(strain: Metric.empty);
      await pump(t, TaktTodayView(data: d, pulse: livePulse));
      final first = find.byType(DialRing).first;
      final base =
          ringViewOf(HomeRingKind.recovery, d, AppLocalizations.of(t.element(first)));
      expect(find.descendant(of: first, matching: find.text('Batterie')), findsOneWidget);
      expect(find.descendant(of: first, matching: find.text(dialCenter(base))), findsOneWidget);
    });

    testWidgets('Randfall: ohne Strain voll und der Hinweis', (t) async {
      await pump(t, TaktTodayView(data: HomeData(readiness: m(70)), pulse: livePulse));
      final first = find.byType(DialRing).first;
      expect(find.descendant(of: first, matching: find.text('70')), findsOneWidget);
      expect(find.text('Belastung noch nicht berechnet'), findsOneWidget);
    });

    testWidgets('B2′: Ring rechnet mit dem höchsten Strain heute', (t) async {
      await pump(
          t,
          TaktTodayView(
              data: HomeData(readiness: m(78), strain: m(9.38)),
              pulse: livePulse,
              strainPeak: 10.74));
      final first = find.byType(DialRing).first;
      expect(find.descendant(of: first, matching: find.text('${batteryLeft(78, 10.74)}')),
          findsOneWidget);
    });

    testWidgets('D4: der Ring öffnet die Batterie', (t) async {
      expect(taktRingTarget(HomeRingKind.recovery), isA<BatteryDetail>());
    });
  });

  group('Detail', () {
    final now = DateTime(2026, 11, 9, 18, 30);
    BatteryDetailData data({double? strain = 11.0, double? morning = 78}) => BatteryDetailData(
          morning: morning,
          strain: strain,
          strainCurve: [for (var i = 0; i < 1440; i++) i < 7 * 60 ? null : (i > 18 * 60 + 30 ? null : (i - 420) / 60)],
          now: now,
        );

    testWidgets('D4: Wertkarte, Kurve über den Tag, Rechnung, Weg zur Erholung', (t) async {
      await pump(t, BatteryDetail(data: data()));
      expect(find.text('batterie'), findsOneWidget);
      final card = find.byType(TaktValueCard);
      // Höchster Strain aus Tageswert und Kurve (B2′).
      final d0 = data();
      expect(find.descendant(of: card, matching: find.text('${batteryLeft(78, peakStrain(d0.strain, d0.strainCurve))}')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('von 78 % am Morgen')), findsOneWidget);
      final line = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<LineChart>()
          .single;
      expect(line.d.length, 1440);
      expect(line.d[7 * 60], 78);
      expect(line.d[6 * 60], isNull);
      expect(_key('takt-battery-rule'), findsOneWidget);
      await t.tap(_key('takt-battery-why'));
      await t.pumpAndSettle();
      expect(find.byType(ReadinessDetail), findsOneWidget);
    });

    testWidgets('D5: ohne Erholung Strich und Grund', (t) async {
      await pump(t, BatteryDetail(data: data(morning: null).copyWith(why: 'Noch keine Nacht.')));
      final card = find.byType(TaktValueCard);
      expect(find.descendant(of: card, matching: find.text('–')), findsOneWidget);
      expect(find.text('Noch keine Nacht.'), findsOneWidget);
    });

    testWidgets('B2′: „Stand jetzt“, Wertkarte und Kurvenende stimmen überein', (t) async {
      await pump(
          t,
          BatteryDetail(
              data: BatteryDetailData(
                  morning: 78, strain: 9.38, strainCurve: const [5, 10.74, 9.38], now: now)));
      final want = '${batteryLeft(78, 10.74)}';
      expect(find.descendant(of: find.byType(TaktValueCard), matching: find.text(want)),
          findsOneWidget);
      expect(find.descendant(of: _key('takt-battery-rule'), matching: find.text(want)),
          findsOneWidget);
      final line = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<LineChart>()
          .single;
      expect(line.d.last, double.parse(want));
    });

    testWidgets('Randfall: ohne Strain der Hinweis im Detail', (t) async {
      await pump(t, BatteryDetail(data: BatteryDetailData(morning: 78, now: now)));
      expect(find.text('Belastung noch nicht berechnet'), findsOneWidget);
    });

    testWidgets('Faktoren der Morgenladung erscheinen direkt in BatteryDetail', (t) async {
      final facts = driverFacts(
        breakdown: const [
          {'label': 'hrv', 'used': true, 'weight': .4, 'weighted_contribution': -6.2, 'past_mdc': true},
          {'label': 'rhr', 'used': true, 'weight': .3, 'weighted_contribution': 2.1, 'past_mdc': false},
        ],
        baselines: const {
          'hrv': {'value': 48.0, 'baseline': 64.0, 'spread': 6.0, 'delta': -16.0},
          'resting_hr': {'value': 56.0, 'baseline': 56.0, 'spread': 2.0, 'delta': 0.0},
        },
      );
      await pump(
        t,
        BatteryDetail(
          data: BatteryDetailData(
            morning: 62,
            strain: 6.0,
            strainCurve: const [0, 3.0, 6.0],
            drivers: facts,
            now: now,
          ),
        ),
      );
      expect(_key('takt-battery-drivers'), findsOneWidget);
      expect(find.text('HRV'), findsOneWidget);
      expect(find.text('Ruhepuls'), findsOneWidget);
    });

    test('Startwert-Verlauf: dichtes Fenster, Lücken, Vortags-Delta und Ø', () {
      int sec(int day) =>
          DateTime(2026, 12, day, 12).millisecondsSinceEpoch ~/ 1000;
      final pts = <ChartPoint>[
        (t: sec(1), v: 60),
        (t: sec(2), v: 70),
        // Tag 3 fehlt (Lücke bleibt null)
        (t: sec(4), v: 66),
        (t: sec(5), v: 78),
      ];
      final w = buildBatteryHistoryWindow(
        pts,
        days: 7,
        anchor: DateTime(2026, 12, 5, 13),
      );
      expect(w.values.length, 7);
      expect(w.validCount, 4);
      expect(w.values.last, 78);
      expect(w.values[w.values.length - 3], isNull); // Tag 3 fehlt
      expect(w.deltaIsYesterday, isTrue);
      expect(w.deltaLabel, 'Zu gestern');
      expect(w.deltaPrevious, closeTo(12, 0.01));
      expect(w.average, closeTo((60 + 70 + 66 + 78) / 4, 0.01));

      // Vergangener Tag zeigt „Zum Vortag“ statt „Zu gestern“
      final past = buildBatteryHistoryWindow(
        pts,
        days: 7,
        anchor: DateTime(2026, 12, 5, 13),
        anchorIsToday: false,
      );
      expect(past.deltaIsYesterday, isFalse);
      expect(past.deltaLabel, 'Zum Vortag');

      // Alte Punkte außerhalb des 7-Tage-Fensters liefern kein veraltetes Delta
      final stale = buildBatteryHistoryWindow(
        [(t: sec(1), v: 60), (t: sec(2), v: 70)],
        days: 7,
        anchor: DateTime(2026, 12, 20, 13),
      );
      expect(stale.validCount, 0);
      expect(stale.deltaPrevious, isNull);
      expect(stale.average, isNull);

      // Lücke vor dem letzten Tag zeigt „Zum letzten Wert“
      final gapped = buildBatteryHistoryWindow(
        [(t: sec(1), v: 60), (t: sec(5), v: 75)],
        days: 7,
        anchor: DateTime(2026, 12, 5, 13),
      );
      expect(gapped.deltaLabel, 'Zum letzten Wert');
      expect(gapped.deltaPrevious, closeTo(15, 0.01));
    });

    testWidgets('Startwert-Verlauf erscheint in BatteryDetail, 7T/14T/30T schaltbar, 320px/2.0x sauber', (t) async {
      int sec(int day) =>
          DateTime(2026, 12, day, 12).millisecondsSinceEpoch ~/ 1000;
      final pts = <ChartPoint>[
        for (var d = 1; d <= 5; d++) (t: sec(d), v: 55.0 + d * 5),
      ];
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 800),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TaktLook(
              child: BatteryDetail(
                data: BatteryDetailData(
                  morning: 80,
                  strain: 6.0,
                  strainCurve: const [0, 3.0, 6.0],
                  morningHistory: pts,
                  now: DateTime(2026, 12, 5, 13),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(_key('takt-battery-history'), findsOneWidget);
      expect(find.text('Startwert-Verlauf'), findsOneWidget);
      expect(find.text('Zu gestern'), findsOneWidget);
      expect(find.text('+5 %'), findsOneWidget);
      expect(find.text('7-Tage-Schnitt'), findsOneWidget);

      await t.ensureVisible(_key('takt-battery-range-30'));
      await t.tap(_key('takt-battery-range-30'));
      await t.pumpAndSettle();
      expect(find.text('30-Tage-Schnitt'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('Woche', () {
    final today = DateTime(2026, 11, 9);
    List<BatteryDay> week() => [
          for (var i = 0; i < 7; i++)
            BatteryDay(
              day: DateTime(2026, 11, 3 + i),
              morning: i == 2 ? null : 60.0 + i * 3,
              strain: i == 3 ? 19 : 8.0 + i,
            ),
        ];

    testWidgets('D6: sieben Säulen mit Rest, Wochentag, heute hervorgehoben', (t) async {
      await pump(t, TaktBatteryWeek(days: week(), today: today));
      for (var i = 0; i < 7; i++) {
        expect(_key('takt-battery-day-$i'), findsOneWidget);
      }
      final w = week();
      expect(find.descendant(of: _key('takt-battery-day-0'), matching: find.text('${w[0].left}')),
          findsOneWidget);
      expect(find.descendant(of: _key('takt-battery-day-2'), matching: find.text('–')),
          findsOneWidget);
      expect(find.descendant(of: _key('takt-battery-day-6'), matching: find.text('Mo')),
          findsOneWidget);
      final todayLabel = t.widget<Text>(
          find.descendant(of: _key('takt-battery-day-6'), matching: find.text('Mo')));
      final otherLabel = t.widget<Text>(
          find.descendant(of: _key('takt-battery-day-5'), matching: find.text('So')));
      expect(todayLabel.style?.fontWeight, isNot(otherLabel.style?.fontWeight));
    });

    testWidgets('D7: zu viel gemacht ist markiert und benannt', (t) async {
      await pump(t, TaktBatteryWeek(days: week(), today: today));
      expect(week()[3].over, isTrue);
      expect(_key('takt-battery-over-3'), findsOneWidget);
      expect(_key('takt-battery-over-1'), findsNothing);
      expect(find.textContaining('Mehr belastet als erholt'), findsOneWidget);
      expect(find.textContaining('Fr'), findsWidgets);
    });

    testWidgets('D8: alle Ziffern weichen dem Displaystreifen aus', (t) async {
      await pump(t, TaktBatteryWeek(days: week(), today: today));
      for (var i = 0; i < 7; i++) {
        final n = find.descendant(of: _key('takt-battery-day-$i'), matching: find.byType(Text)).first;
        expect(find.ancestor(of: n, matching: find.byType(StripeDodge)), findsWidgets,
            reason: 'Tag $i');
      }
    });

    testWidgets('D6: auf Heute unter den Karten, bei 320 px und Schrift 2,0 ohne Überlauf',
        (t) async {
      final full = HomeData(readiness: m(62), strain: m(13.8));
      await pump(t, TaktTodayView(data: full, pulse: livePulse, week: week()),
          width: 320, scale: 2.0);
      // Seit 14.11. steht dort Belastung & Erholung statt der Säulen.
      expect(_key('takt-load-recovery'), findsOneWidget);
      expect(t.getTopLeft(_key('takt-load-recovery')).dy,
          greaterThan(t.getTopLeft(_key('takt-cards')).dy));
      expect(t.takeException(), isNull);
    });

    testWidgets('ohne Verlauf keine Wochenkarte', (t) async {
      await pump(t, TaktTodayView(data: HomeData(readiness: m(62)), pulse: livePulse));
      expect(_key('takt-battery-week'), findsNothing);
      expect(_key('takt-load-recovery'), findsNothing);
    });

    testWidgets('14.11.: Belastung & Erholung zeigt beide Linien und Tage über dem Limit',
        (t) async {
      final today = DateTime(2026, 11, 14);
      final days = [
        for (var i = 6; i >= 0; i--)
          BatteryDay(
            day: DateTime(2026, 11, 14 - i),
            morning: i == 3 ? null : 40.0 + i * 8,
            strain: i == 5 ? 19.0 : 6.0 + i,
          ),
      ];
      await pump(t, TaktLoadRecoveryWeek(days: days, today: today), width: 320, scale: 2.0);
      expect(t.takeException(), isNull);
      expect(_key('takt-lr-strain-1'), findsOneWidget);
      expect(_key('takt-lr-charge-3'), findsNothing, reason: 'ohne Ladung kein Prozentwert');
      // Tag 1 (Index 1, i = 5): 80 % morgens, Strain 19 → abends unter 20 %.
      expect(days[1].over, isTrue);
      expect(_key('takt-lr-over-1'), findsOneWidget);
      expect(_key('takt-lr-left-1'), findsOneWidget);
      expect(find.textContaining('Mehr belastet als erholt'), findsOneWidget);
    });

    test('resolveLoadRecoveryLabels verhindert Überlappung bei nahen und vertauschten Werten', () {
      // Identische Höhe: mindestens 20 px Abstand.
      final same = resolveLoadRecoveryLabels(yCharge: 90, yStrain: 90, chartHeight: 188);
      expect((same.strainY! - same.chargeY!).abs(), greaterThanOrEqualTo(20));

      // Strain liegt höher (kleineres y) als Ladung: Strain darüber, Ladung darunter.
      final inv = resolveLoadRecoveryLabels(yCharge: 110, yStrain: 95, chartHeight: 188);
      expect(inv.strainY!, lessThan(95));
      expect(inv.chargeY!, greaterThan(110));
      expect((inv.chargeY! - inv.strainY!).abs(), greaterThanOrEqualTo(20));

      // Am oberen Rand: beide im Zeichenbereich und getrennt.
      final top = resolveLoadRecoveryLabels(yCharge: 26, yStrain: 26, chartHeight: 188);
      expect(top.chargeY!, greaterThanOrEqualTo(10));
      expect((top.strainY! - top.chargeY!).abs(), greaterThanOrEqualTo(20));
    });

    testWidgets('Belastung & Erholung: nahe Zahlen überlappen sich nicht im Layout', (t) async {
      final today = DateTime(2026, 11, 25);
      final days = [
        for (var i = 6; i >= 0; i--)
          BatteryDay(
            day: DateTime(2026, 11, 25 - i),
            // 50 % Ladung und Strain 10.5 liegen exakt auf derselben Höhe.
            morning: 50.0,
            strain: 10.5,
          ),
      ];
      await pump(t, TaktLoadRecoveryWeek(days: days, today: today));
      for (var i = 0; i < 7; i++) {
        final cRect = t.getRect(_key('takt-lr-charge-$i'));
        final sRect = t.getRect(_key('takt-lr-strain-$i'));
        expect(cRect.overlaps(sRect), isFalse, reason: 'Tag $i darf nicht kollidieren');
      }
    });

    testWidgets('14.11.: Belastung steht schon, solange die Batterie lernt', (t) async {
      final days = [
        for (var i = 6; i >= 0; i--) BatteryDay(day: DateTime(2026, 11, 14 - i), strain: 8.0),
      ];
      await pump(t, TaktLoadRecoveryWeek(days: days, today: DateTime(2026, 11, 14)));
      expect(_key('takt-lr-strain-6'), findsOneWidget);
      expect(find.textContaining('Die Batterie lernt noch'), findsOneWidget);
    });
  });
}
