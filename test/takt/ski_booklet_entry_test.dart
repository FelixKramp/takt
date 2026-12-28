// Feature 22 – Einstiege ins Sammelheft (A7, A8, A9).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_entry.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/setup.dart';

import 'support/booklet_digits.dart';
import 'support/booklet_sample.dart';

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: TaktLook(
            child: Scaffold(body: SingleChildScrollView(child: child))),
      ),
    );

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

BookletDay _day(String session) {
  final d = sampleData();
  return BookletDay(1, [
    SkiDayInResort(
      d.resort,
      sessionEntries(
        resort: d.resort,
        sessionId: session,
        checkins: d.checkins,
        overrides: d.overrides,
      ),
    ),
  ]);
}

void main() {
  tearDown(() => TaktStripe.fraction.value = null);

  testWidgets('A7: Zusammenfassung zeigt Pisten, Lifte und „Neu"', (t) async {
    _size(t, const Size(360, 1600));
    TaktStripe.fraction.value = .52;
    await t.pumpWidget(_app(
      TaktSkiDayCard(
          sessionId: 's20261227', load: (id) async => _day(id)),
      scale: 1.3,
    ));
    await t.pumpAndSettle();
    // 27.12.: Piste 1 (schon am 26. gefahren), 3 und 7 neu, Lift 2 neu.
    expect(find.text('3 Pisten · 1 Lift · 3 neu'), findsOneWidget);
    expect(find.text('Neu'), findsNWidgets(3));
    expect(find.text('Waldabfahrt'), findsOneWidget);
    expect(find.text('Sammelheft öffnen'), findsOneWidget);
    expect(find.textContaining('Neue Bestzeit'), findsNothing,
        reason: 'die Fahrt auf Piste 1 hatte keine Zeit');
    await expectDigitsDodge(t);
  });

  testWidgets('A9: neue Bestzeit steht in der Zusammenfassung', (t) async {
    _size(t, const Size(390, 1600));
    await t.pumpWidget(_app(TaktSkiDayCard(
        sessionId: 's20261226', load: (id) async => _day(id))));
    await t.pumpAndSettle();
    expect(find.text('Neue Bestzeit: Hauptabfahrt'), findsOneWidget);
    expect(find.text('2:11'), findsOneWidget);
    // Sonnenhang: erste gestoppte Fahrt überhaupt, also keine „neue Bestzeit".
    expect(find.text('Neue Bestzeit: Sonnenhang'), findsNothing);
    expect(find.text('2×'), findsNWidgets(2)); // Hauptabfahrt und Achterjet
  });

  testWidgets('A7: ohne Gebiet lädt die Karte zum Laden ein', (t) async {
    _size(t, const Size(360, 900));
    await t.pumpWidget(_app(
        TaktSkiDayCard(
            sessionId: 'x', load: (_) async => const BookletDay(0, [])),
        scale: 1.3));
    await t.pumpAndSettle();
    expect(find.text('Skigebiet laden'), findsOneWidget);
    expect(find.textContaining('von diesem Tag'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('A7: Gebiet geladen, aber hier nichts erkannt', (t) async {
    _size(t, const Size(360, 900));
    await t.pumpWidget(_app(TaktSkiDayCard(
        sessionId: 'x', load: (_) async => const BookletDay(2, []))));
    await t.pumpAndSettle();
    expect(find.text('Keine Piste aus deinen Gebieten erkannt.'),
        findsOneWidget);
    expect(find.text('Weiteres Skigebiet laden'), findsOneWidget);
  });

  testWidgets('A7: Zeile im Setup nennt die geladenen Gebiete', (t) async {
    for (final (n, text) in [
      (0, 'Skigebiet laden'),
      (1, '1 Gebiet geladen'),
      (3, '3 Gebiete geladen'),
    ]) {
      await t.pumpWidget(_app(
          TaktBookletSetupRow(key: ValueKey(n), count: () async => n)));
      await t.pumpAndSettle();
      expect(find.text('Pisten-Sammelheft'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      await expectDigitsDodge(t);
    }
  });

  testWidgets('A7: Einstieg im Setup nur bei Ski und Snowboard', (t) async {
    _size(t, const Size(390, 1600));
    for (final (sport, there) in [
      ('skiing', true),
      ('snowboarding', true),
      ('running', false),
    ]) {
      await t.pumpWidget(MaterialApp(
        key: ValueKey(sport),
        locale: const Locale('de'),
        supportedLocales: const [Locale('de'), Locale('en')],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaktLook(
          child: ActivitySetup(activityByName(sport)!),
        ),
      ));
      await t.pump();
      expect(find.byType(TaktBookletSetupRow),
          there ? findsOneWidget : findsNothing,
          reason: sport);
    }
  });
}
