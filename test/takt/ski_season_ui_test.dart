// Feature 25, B3 und A6 – Saison-Seite und Import-Knopf.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_import.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_import_button.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_read.dart';
import 'package:openstrap_edge/takt/ski/season/season_screen.dart';
import 'package:openstrap_edge/takt/ski/season/season_store.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';

import 'support/booklet_digits.dart';
import 'support/shot.dart';
import 'support/ski_day.dart';

Widget _app(Widget child,
        {double scale = 1,
        Brightness mode = Brightness.light,
        String lang = 'de'}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          brightness: mode, fontFamily: shotsOn ? 'Manrope' : null),
      locale: Locale(lang),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child,
      ),
    );

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

SkiDay _day(String id, DateTime at, SkiDayStats? stats,
        {String source = 'manual', bool pending = false}) =>
    SkiDay(
      sessionId: id,
      startMs: at.millisecondsSinceEpoch,
      endMs: at.millisecondsSinceEpoch + 5 * 3600000,
      source: source,
      stats: stats,
      pending: pending,
    );

SkiDayStats _stats(int runs, double drop, double km, double kmh) => SkiDayStats(
    runs: runs,
    lifts: runs + 1,
    downhillM: km * 1000,
    dropM: drop,
    topMps: kmh / 3.6);

final _days = [
  _day('neu', DateTime(2027, 1, 1, 9), _stats(14, 4100, 24.2, 62),
      source: 'gpx:Slopes'),
  _day('mitte', DateTime(2026, 12, 29, 9), _stats(20, 6300, 38.4, 71)),
  _day('ohne', DateTime(2026, 12, 28, 9), null),
  _day('alt', DateTime(2026, 2, 3, 9), _stats(9, 2500, 15, 80)),
];

SeasonLoad _load(List<SkiDay> days) => ({onUpdate}) async => days;

class _Importer extends GpxImportBackend {
  _Importer(this.results, {this.path = '/x.gpx'});
  final List<GpxOutcome> results;
  final String? path;
  final calls = <String>[];

  @override
  Future<String?> pick() async => path;
  @override
  Future<GpxOutcome> import(String path, {bool keepBoth = false}) async {
    calls.add('import $keepBoth');
    return results.removeAt(0);
  }

  @override
  Future<void> cleanUp() async => calls.add('weg');
  @override
  Future<void> open(BuildContext c, String sessionId) async =>
      calls.add('open $sessionId');
}

GpxDay _gpxDay() {
  final d = Day()
    ..lift(200)
    ..run(90);
  return GpxDay(app: 'Slopes', points: d.pts, runs: 1, lifts: 1);
}

Finder _in(String key, String text) => find.descendant(
    of: find.byKey(ValueKey(key)), matching: find.text(text));

void main() {
  setUpAll(() async {
    bookletIsolates = false;
    if (shotsOn) await loadRealFonts();
  });
  tearDown(() => TaktStripe.fraction.value = null);

  Future<void> show(WidgetTester t, List<SkiDay> days,
      {GpxImportBackend? importer,
      Future<void> Function(BuildContext, String)? open,
      SeasonLoad? load,
      double scale = 1,
      Brightness mode = Brightness.light}) async {
    await t.pumpWidget(_app(
      TaktSkiSeasonScreen(
        load: load ?? _load(days),
        now: DateTime(2027, 1, 2),
        importer: importer ?? _Importer([]),
        open: open ?? (_, _) async {},
      ),
      scale: scale,
      mode: mode,
    ));
    await t.pumpAndSettle();
  }

  testWidgets('B3: Summen der Saison und insgesamt', (t) async {
    _size(t, const Size(390, 1600));
    await show(t, _days);
    expect(find.text('10400'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // Skitage, auch der ohne GPS
    expect(find.text('34'), findsOneWidget); // Abfahrten
    expect(find.text('36 Lifte'), findsOneWidget);
    expect(find.text('62.6').evaluate().length + find.text('62,6').evaluate().length, 1);
    expect(find.text('71'), findsOneWidget);
    expect(find.text('am 29.12.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ski-day-alt')), findsNothing);

    await t.tap(_in('ski-season-tabs', 'Alle Zeiten'));
    await t.pumpAndSettle();
    expect(find.text('12900'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.byKey(const ValueKey('ski-day-alt')), findsOneWidget);
    expect(find.text('Di 3.2.2026'), findsOneWidget);
  });

  testWidgets('B3: jeder Skitag öffnet sein Training, auch ohne GPS', (t) async {
    _size(t, const Size(390, 1600));
    final opened = <String>[];
    await show(t, _days, open: (_, id) async => opened.add(id));
    expect(_in('ski-day-ohne', 'ohne GPS'), findsOneWidget);
    expect(_in('ski-day-neu', 'Importiert aus Slopes'), findsOneWidget);
    for (final id in ['neu', 'mitte', 'ohne']) {
      await t.tap(find.byKey(ValueKey('ski-day-$id')));
      await t.pumpAndSettle();
    }
    expect(opened, ['neu', 'mitte', 'ohne']);
  });

  testWidgets('B3: was noch gerechnet wird, steht schon da', (t) async {
    _size(t, const Size(390, 1600));
    final done = Completer<List<SkiDay>>();
    await t.pumpWidget(_app(TaktSkiSeasonScreen(
      now: DateTime(2027, 1, 2),
      importer: _Importer([]),
      load: ({onUpdate}) {
        onUpdate!([_day('a', DateTime(2027, 1, 1), null, pending: true)]);
        return done.future;
      },
    )));
    await t.pump();
    expect(_in('ski-day-a', '…'), findsOneWidget);
    expect(find.text('–'), findsNWidgets(2)); // Höhenmeter und Tempo
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    done.complete([_day('a', DateTime(2027, 1, 1), _stats(3, 900, 5, 50))]);
    await t.pumpAndSettle();
    expect(find.text('900'), findsNWidgets(2));
  });

  testWidgets('B3: ohne Skitage erklärt die Seite, wie einer hineinkommt',
      (t) async {
    _size(t, const Size(390, 900));
    await show(t, []);
    expect(find.text('Noch kein Skitag'), findsOneWidget);
    expect(find.byKey(const ValueKey('ski-import')), findsOneWidget);
  });

  testWidgets('B3: Lesefehler ist kein leerer Skiwinter', (t) async {
    _size(t, const Size(390, 900));
    await show(t, [], load: ({onUpdate}) async => throw StateError('x'));
    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
    expect(find.text('Noch kein Skitag'), findsNothing);
  });

  group('Import', () {
    Future<void> tap(WidgetTester t) async {
      final f = find.byKey(const ValueKey('ski-import'));
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    testWidgets('A6: neuer Skitag wird gemeldet und lässt sich öffnen',
        (t) async {
      _size(t, const Size(390, 1700));
      var loads = 0;
      final b = _Importer([GpxImported('gpx:1', _gpxDay())]);
      await show(t, _days, importer: b, load: ({onUpdate}) async {
        loads++;
        return _days;
      });
      expect(loads, 1);
      await tap(t);
      expect(loads, 2);
      expect(find.textContaining('übernommen: 1 Abfahrt, 1 Lift'),
          findsOneWidget);
      // Der neue Tag ist zu sehen, auch wenn er in einer alten Saison liegt.
      expect(find.byKey(const ValueKey('ski-day-alt')), findsOneWidget);
      await t.tap(find.text('Ansehen'));
      await t.pumpAndSettle();
      expect(b.calls, ['import false', 'weg', 'open gpx:1']);
    });

    testWidgets('A6: dieselbe Datei nochmal legt nichts an', (t) async {
      _size(t, const Size(390, 1700));
      await show(t, _days,
          importer: _Importer(
              [GpxKnown('gpx:1', DateTime(2027, 1, 1).millisecondsSinceEpoch)]));
      await tap(t);
      expect(find.text('Der Skitag vom Fr 1.1.2027 ist schon da.'),
          findsOneWidget);
    });

    testWidgets('A6: bei Überschneidung fragt Takt erst', (t) async {
      _size(t, const Size(390, 1700));
      final at = DateTime(2027, 1, 1, 9).millisecondsSinceEpoch;
      final b = _Importer([
        GpxOverlap(at, at + 3600000),
        GpxOverlap(at, at + 3600000),
        GpxImported('gpx:1', _gpxDay()),
      ]);
      await show(t, _days, importer: b);
      // Solange die Frage offen ist, dreht sich der Knopf weiter.
      Future<void> ask() async {
        await t.tap(find.byKey(const ValueKey('ski-import')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
      }

      await t.ensureVisible(find.byKey(const ValueKey('ski-import')));
      await ask();
      expect(find.textContaining('Von 09:00 bis 10:00 Uhr'), findsOneWidget);
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(b.calls, ['import false', 'weg']);
      await ask();
      await t.tap(find.text('Beide behalten'));
      await t.pumpAndSettle();
      expect(b.calls.last, 'weg');
      expect(b.calls, contains('import true'));
      expect(find.textContaining('übernommen'), findsOneWidget);
    });

    testWidgets('A6: jedes Problem wird verständlich gemeldet', (t) async {
      _size(t, const Size(390, 1700));
      final texts = <String>{};
      for (final x in GpxProblem.values) {
        await t.pumpWidget(const SizedBox());
        await show(t, _days, importer: _Importer([GpxFailed(x)]));
        await tap(t);
        final card = find.byKey(const ValueKey('ski-import-problem'));
        expect(card, findsOneWidget);
        expect(_in('ski-import-problem', 'Nichts übernommen'), findsOneWidget);
        texts.add(t
            .widgetList<Text>(
                find.descendant(of: card, matching: find.byType(Text)))
            .map((e) => e.data)
            .join());
      }
      expect(texts.length, GpxProblem.values.length);
    });

    testWidgets('A6: Auswahl abgebrochen, nichts passiert', (t) async {
      _size(t, const Size(390, 1700));
      final b = _Importer([], path: null);
      await show(t, _days, importer: b);
      await tap(t);
      expect(b.calls, ['weg']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('A6: Import-Meldung verschwindet von selbst und blockiert '
        'keine Folgemeldung', (t) async {
      // K3: SnackBar mit „Ansehen" darf nicht dauerhaft kleben bleiben.
      _size(t, const Size(390, 1700));
      final b = _Importer([
        GpxImported('gpx:1', _gpxDay()),
        GpxKnown('gpx:1', _gpxDay().startMs),
      ]);
      await show(t, _days, importer: b);
      await tap(t);
      expect(find.textContaining('übernommen'), findsOneWidget);
      await tap(t);
      expect(find.textContaining('schon da'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  for (final (mode, stripe) in [
    (Brightness.light, null),
    (Brightness.dark, .25),
    (Brightness.light, .52),
    (Brightness.dark, .8),
  ]) {
    testWidgets('B3: Zahlen weichen aus, nichts läuft über ($stripe)',
        (t) async {
      for (final (size, scale) in [
        (const Size(320, 2600), 2.0),
        (const Size(412, 1700), 1.0),
      ]) {
        _size(t, size);
        TaktStripe.fraction.value = stripe;
        await t.pumpWidget(const SizedBox());
        await show(t, _days, scale: scale, mode: mode);
        await expectDigitsDodge(t);
      }
    });
  }

  for (final mode in Brightness.values) {
    testWidgets('Bildschirmfotos Saison ${mode.name}', (t) async {
      _size(t, const Size(412, 1120));
      await show(t, _days, mode: mode);
      await shot(t, find.byType(Scaffold).first, 'ski_saison_${mode.name}');
    });
  }

  testWidgets('B3: die Zeile im Sammelheft führt zur Saison', (t) async {
    _size(t, const Size(390, 900));
    await t.pumpWidget(
        _app(const TaktLook(child: Scaffold(body: SkiSeasonRow()))));
    await t.tap(find.byKey(const ValueKey('ski-season-open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(TaktSkiSeasonScreen), findsOneWidget);
  });
}

