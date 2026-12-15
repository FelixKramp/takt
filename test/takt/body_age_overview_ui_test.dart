// Oberflächentests für Feature 19 (Wochenüberblick im Körperalter-Screen):
// WO1–WO9 (Radar, Vier Wochen, Basis-Modus-Hinweis, Wochensatz, Reihenfolge &
// Migration, DE/EN, Hell/Dunkel, große Schrift, StripeDodge).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/takt/claude/claude_report.dart' show ReportDay;
import 'package:openstrap_edge/takt/health/body_age.dart';
import 'package:openstrap_edge/takt/health/body_age_order.dart';
import 'package:openstrap_edge/takt/health/body_age_radar.dart';
import 'package:openstrap_edge/takt/health/body_age_view.dart';
import 'package:openstrap_edge/takt/health/body_age_weeks.dart';
import 'package:openstrap_edge/takt/health/week_overview.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool _hasDigit(RenderParagraph p) =>
    RegExp(r'\d').hasMatch(p.text.toPlainText(includeSemanticsLabels: false));

void _assertAllDigitsDodged(WidgetTester t) {
  final paragraphs =
      t.allRenderObjects.whereType<RenderParagraph>().where(_hasDigit).toList();
  expect(paragraphs, isNotEmpty);
  for (final p in paragraphs) {
    RenderObject? o = p.parent;
    var wrapped = false;
    while (o != null) {
      if (o is RenderStripeDodge) {
        wrapped = true;
        break;
      }
      o = o.parent;
    }
    expect(
      wrapped,
      isTrue,
      reason:
          'Ungeschützte Zahl: "${p.text.toPlainText(includeSemanticsLabels: false)}"',
    );
  }
}

BodyAgeSnapshot _readySnapshot({bool omitStrength = false}) {
  final s30 = BodyAgeCalculator.calculate(
    realAge: 25,
    dataDays: 28,
    avgSleepHours: 7.4,
    avgSri: 82.0,
    avgRhr: 54.0,
    avgSteps: 9200.0,
    moderateMinPerWeek: 180.0,
    intensiveMinPerWeek: 60.0,
    strengthMinPerWeek: omitStrength ? null : 45.0,
  );
  final s7 = BodyAgeCalculator.calculate(
    realAge: 25,
    dataDays: 7,
    avgSleepHours: 7.8,
    avgSri: 86.0,
    avgRhr: 52.0,
    avgSteps: 10500.0,
    moderateMinPerWeek: 210.0,
    intensiveMinPerWeek: 50.0,
    strengthMinPerWeek: omitStrength ? null : 35.0,
  );
  return s30.withRecent(s7);
}

WeekOverview _sampleOverview({bool withTransition = true}) {
  return computeWeekOverview(
    const [
      ReportDay('2026-11-24', values: {'strain': 11.2, 'tst_min': 440, 'rhr': 55, 'rmssd': 62, 'steps': 9000}),
      ReportDay('2026-12-09', values: {'strain': 13.4, 'tst_min': 465, 'rhr': 54, 'rmssd': 64, 'steps': 9500}),
      ReportDay('2026-12-14', values: {'strain': 10.6, 'tst_min': 480, 'rhr': 52, 'rmssd': 74, 'steps': 7500}),
    ],
    now: DateTime(2026, 12, 16, 12, 0),
    runningDay: '2026-12-16',
    basisModeDates: withTransition ? const {'2026-12-14'} : const {},
  );
}

Widget _app(
  Widget child, {
  bool de = true,
  bool dark = false,
  double textScale = 1.0,
}) =>
    MaterialApp(
      theme: buildTheme(dark ? Brightness.dark : Brightness.light),
      locale: Locale(de ? 'de' : 'en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: w!,
      ),
      home: TaktLook(child: child),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    BodyAgeOrder.reset();
    TaktStripe.fraction.value = null;
  });

  tearDown(() => TaktStripe.fraction.value = null);

  group('Reihenfolge & Migration (WO8)', () {
    test('WO8: bestehende gespeicherte Reihenfolge erhält radar und weeks vor method', () {
      const legacyOrder = [
        BodyAgeSection.pace,
        BodyAgeSection.recent,
        BodyAgeSection.history,
        BodyAgeSection.tips,
        BodyAgeSection.factors,
        BodyAgeSection.method,
      ];
      final migrated = normalizeBodyAgeOrder(legacyOrder);
      expect(migrated.contains(BodyAgeSection.radar), isTrue);
      expect(migrated.contains(BodyAgeSection.weeks), isTrue);
      expect(migrated.indexOf(BodyAgeSection.radar),
          lessThan(migrated.indexOf(BodyAgeSection.method)));
      expect(migrated.indexOf(BodyAgeSection.weeks),
          lessThan(migrated.indexOf(BodyAgeSection.method)));
      expect(migrated.last, BodyAgeSection.method);
    });

    testWidgets('WO8: Radar und Vier Wochen lassen sich ausblenden und verschieben', (t) async {
      t.view.physicalSize = const Size(390, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      BodyAgeOrder.saveHidden({BodyAgeSection.radar, BodyAgeSection.weeks});
      await t.pumpWidget(_app(
        TaktBodyAgeDetail(
          snapshot: _readySnapshot(),
          initialWeeks: _sampleOverview(),
        ),
      ));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-body-age-radar-card')), findsNothing);
      expect(find.byKey(const ValueKey('takt-body-age-weeks-card')), findsNothing);

      BodyAgeOrder.saveHidden(const {});
      await t.pumpAndSettle();
      final radarFinder = find.byKey(const ValueKey('takt-body-age-radar-card'));
      final weeksFinder = find.byKey(const ValueKey('takt-body-age-weeks-card'));
      expect(radarFinder, findsOneWidget);
      expect(weeksFinder, findsOneWidget);
      // Standardreihenfolge: Radar über Vier Wochen
      expect(t.getTopLeft(radarFinder).dy, lessThan(t.getTopLeft(weeksFinder).dy));

      // Umsortieren: Vier Wochen vor Radar
      BodyAgeOrder.save([
        BodyAgeSection.weeks,
        BodyAgeSection.radar,
        BodyAgeSection.pace,
        BodyAgeSection.recent,
        BodyAgeSection.history,
        BodyAgeSection.tips,
        BodyAgeSection.factors,
        BodyAgeSection.method,
      ]);
      await t.pumpAndSettle();
      expect(t.getTopLeft(weeksFinder).dy, lessThan(t.getTopLeft(radarFinder).dy));
    });
  });

  group('Radar-Karte & Sprung zur Faktor-Zeile (WO1, WO2, WO3)', () {
    testWidgets('WO1/WO2: zeigt Achsen für vorhandene Faktoren und lässt fehlende weg', (t) async {
      final radar = computeRadar(_readySnapshot(omitStrength: true))!;
      await t.pumpWidget(_app(
        Scaffold(body: TaktBodyAgeRadarCard(data: radar)),
      ));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-body-age-radar-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-radar-axis-sleep_duration')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-radar-axis-resting_hr')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-radar-axis-strength')), findsNothing);

      // Vorlesefunktion (Semantics) trägt Faktorname und Prozent
      final sem = t.getSemantics(find.byKey(const ValueKey('takt-radar-axis-resting_hr')));
      expect(sem.label, contains('Ruhepuls'));
      expect(sem.label, contains('Prozent'));
    });

    testWidgets('WO3: Tipp auf Faktor im Radar springt zur Zeile und klappt sie auf', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_app(
        TaktBodyAgeDetail(
          snapshot: _readySnapshot(),
          initialWeeks: _sampleOverview(),
        ),
      ));
      await t.pumpAndSettle();

      // Vor dem Tipp ist die 7-Tage-Zeile für Ruhepuls zu
      expect(find.byKey(const ValueKey('takt-body-age-week-resting_hr')), findsNothing);

      await t.ensureVisible(find.byKey(const ValueKey('takt-radar-axis-resting_hr')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-radar-axis-resting_hr')));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-body-age-week-resting_hr')), findsOneWidget);
    });

    testWidgets('WO3: Tipp im Radar bei ausgeblendeter Faktoren-Liste stürzt nicht ab', (t) async {
      BodyAgeOrder.saveHidden({BodyAgeSection.factors});
      await t.pumpWidget(_app(
        TaktBodyAgeDetail(
          snapshot: _readySnapshot(),
          initialWeeks: _sampleOverview(),
        ),
      ));
      await t.pumpAndSettle();

      await t.ensureVisible(find.byKey(const ValueKey('takt-radar-axis-steps')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('takt-radar-axis-steps')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('Vier-Wochen-Karte & asynchrones Laden (WO4, WO5, WO6, WO7)', () {
    testWidgets('WO4/WO5/WO6/WO7: zeigt vier Blöcke, leere Woche als Strich, Satz und Basis-Hinweis',
        (t) async {
      await t.pumpWidget(_app(
        Scaffold(
          body: SingleChildScrollView(
            child: TaktFourWeeksCard(overview: _sampleOverview(withTransition: true)),
          ),
        ),
      ));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-weeks-metric-strain')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-weeks-metric-sleep')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-weeks-metric-rhr')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-weeks-metric-hrv')), findsOneWidget);
      // KW 49 hat keine Werte -> Strich "–"
      expect(find.text('–'), findsWidgets);
      // KW 51 trägt Basis-Modus-Stern und Hinweis
      expect(find.text('KW 51*'), findsNWidgets(4));
      expect(find.byKey(const ValueKey('takt-weeks-basis-note')), findsOneWidget);
      // Wochensatz vorhanden (HRV +17 %, Schritte -19 %)
      expect(
        find.text('Dein Herz ist ausgeruht, deine Beine weniger beschäftigt.'),
        findsOneWidget,
      );
    });

    testWidgets('WO6: ohne Modus-Wechsel erscheint kein Basis-Hinweis', (t) async {
      await t.pumpWidget(_app(
        Scaffold(
          body: SingleChildScrollView(
            child: TaktFourWeeksCard(overview: _sampleOverview(withTransition: false)),
          ),
        ),
      ));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-weeks-basis-note')), findsNothing);
      expect(find.text('KW 51*'), findsNothing);
      expect(find.text('KW 51'), findsNWidgets(4));
    });

    testWidgets('WO4: Vier Wochen lädt nachträglich ohne den Screen zu blockieren', (t) async {
      final completer = Completer<WeekOverview>();
      await t.pumpWidget(_app(
        TaktBodyAgeDetail(
          snapshot: _readySnapshot(),
          weekLoader: () => completer.future,
        ),
      ));
      await t.pump();

      // Screen & Radar sind sofort da, Vier Wochen zeigt Ladezustand
      expect(find.byKey(const ValueKey('takt-body-age-radar-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('takt-weeks-loading')), findsOneWidget);

      completer.complete(_sampleOverview());
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('takt-weeks-loading')), findsNothing);
      expect(find.byKey(const ValueKey('takt-weeks-metric-strain')), findsOneWidget);
    });
  });

  group('Sprache, Theme, große Schrift & Displaystreifen (WO9)', () {
    for (final cfg in const [
      (de: true, dark: false, scale: 1.0, width: 390.0),
      (de: false, dark: true, scale: 1.0, width: 390.0),
      (de: true, dark: false, scale: 2.0, width: 320.0),
      (de: false, dark: true, scale: 2.0, width: 320.0),
    ]) {
      testWidgets(
        'WO9: ${cfg.de ? 'DE' : 'EN'} / ${cfg.dark ? 'dunkel' : 'hell'} / '
        'scale ${cfg.scale} / ${cfg.width.round()}px ohne Überlauf und mit StripeDodge',
        (t) async {
          t.view.physicalSize = Size(cfg.width, 2400);
          t.view.devicePixelRatio = 1.0;
          addTearDown(t.view.reset);

          await t.pumpWidget(_app(
            TaktBodyAgeDetail(
              snapshot: _readySnapshot(),
              initialWeeks: _sampleOverview(withTransition: true),
            ),
            de: cfg.de,
            dark: cfg.dark,
            textScale: cfg.scale,
          ));
          await t.pumpAndSettle();

          expect(t.takeException(), isNull);
          _assertAllDigitsDodged(t);
          expect(
            find.text(cfg.de ? 'Faktoren-Radar' : 'Factor radar'),
            findsOneWidget,
          );
          expect(
            find.text(cfg.de ? 'Vier Wochen' : 'Four weeks'),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('WO9: bei aktivem Displaystreifen quer über die Breite liegt keine Ziffer darauf', (t) async {
      t.view.physicalSize = const Size(390, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(_app(
        Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                TaktBodyAgeRadarCard(data: computeRadar(_readySnapshot())!),
                TaktFourWeeksCard(overview: _sampleOverview(withTransition: true)),
              ],
            ),
          ),
        ),
      ));

      for (var f = 0.10; f <= 0.90; f += 0.10) {
        TaktStripe.fraction.value = f;
        await t.pump();
        expect(t.takeException(), isNull);
        final x = f * 390;
        final hulls = t.allRenderObjects.whereType<RenderStripeDodge>().toList();
        expect(hulls, isNotEmpty);
        var checkedDigits = 0;
        for (final h in hulls) {
          for (final r in h.paintedDigitRects()) {
            checkedDigits++;
            final hit = r.right > x - kStripeGap + 0.01 && r.left < x + kStripeGap - 0.01;
            expect(
              hit,
              isFalse,
              reason: 'Streifen bei ${x.toStringAsFixed(1)}: Ziffer $r',
            );
          }
        }
        expect(checkedDigits, greaterThan(15));
      }
    });
  });
}
