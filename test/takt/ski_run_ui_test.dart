// Feature 23 – Abfahrts-Seite und ihre Einstiege (B3–B7).
import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/journal_fields.dart' show formatMinuteOfDay;
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_layer.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_widgets.dart';
import 'package:openstrap_edge/takt/ski/run/run_painters.dart';
import 'package:openstrap_edge/takt/ski/run/run_screen.dart';
import 'package:openstrap_edge/takt/ski/run/run_source.dart';
import 'package:openstrap_edge/takt/ski/run/run_track.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/takt/ski/ski_summary_views.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';

import 'support/basemap_fake.dart';
import 'support/booklet_digits.dart';
import 'support/booklet_sample.dart';
import 'support/run_fixture.dart';

const _legs = [
  Leg(30, 8, 8),
  Leg(30, 16, 26),
  Leg(15, 0, 0),
  Leg(30, 12, 17),
];

class _Source implements RunSource {
  _Source({this.days = const {}, this.found});
  final Map<String, SkiAnalysis> days;
  final RunPlace? found;
  final asked = <String>[];

  @override
  Future<SkiAnalysis?> day(BuildContext c, String id) async {
    asked.add(id);
    return days[id];
  }

  @override
  Future<RunPlace?> place(String id, SkiAnalysis day, SkiRun run) async =>
      found;
}

void _source(_Source s) {
  RunSource.instance = s;
  addTearDown(() => RunSource.instance = const RunSource());
}

Widget _app(Widget child,
        {double scale = 1,
        Brightness mode = Brightness.dark,
        bool still = false}) =>
    MaterialApp(
      theme: ThemeData(brightness: mode),
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, app) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
            textScaler: TextScaler.linear(scale), disableAnimations: still),
        child: app!,
      ),
      home: child,
    );

Widget _page(Widget child) =>
    TaktLook(child: Scaffold(body: SingleChildScrollView(child: child)));

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Finder _k(String key) => find.byKey(ValueKey(key));

/// Stelle, die Karte und Profil gerade zeigen.
double _at(WidgetTester t) {
  final dot = t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<RunDotPainter>()
      .single;
  final cursor = t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<RunCursorPainter>()
      .single;
  expect(identical(dot.at, cursor.at), isTrue);
  return dot.at.value;
}

String _readout(WidgetTester t) => t
    .widgetList<Text>(
        find.descendant(of: _k('run-readout'), matching: find.byType(Text)))
    .map((w) => w.data)
    .join('|');

BookletCheckin _ride(String piste, SkiRun r, int sec) => BookletCheckin(
      kind: BookletKind.piste,
      itemId: piste,
      sessionId: 's',
      runIndex: 0,
      tsMs: r.startTsMs,
      maxSpeedMps: 16,
      durationMs: sec * 1000,
    );

void main() {
  final day = skiDay(const [_legs, [Leg(40, 14, 15)], _legs]);
  final run = day.runs.first;
  final track = RunTrack.of(day, run);

  testWidgets('B4: jede Karte in „Abfahrten“ öffnet genau ihre Abfahrt',
      (t) async {
    _size(t, const Size(390, 2400));
    FakeBasemap();
    await t.pumpWidget(_app(_page(TaktSkiRunsTab(ski: day))));
    for (final r in day.runs) {
      await t.tap(_k('takt-ski-run-${r.index}'));
      await t.pumpAndSettle();
      expect(t.widget<TaktRunScreen>(find.byType(TaktRunScreen)).run, r);
      expect(find.text('abfahrt ${r.index}'), findsOneWidget);
      final at = DateTime.fromMillisecondsSinceEpoch(r.startTsMs);
      expect(
          find.text(
              '26.12.2026 · ${formatMinuteOfDay(at.hour * 60 + at.minute)}'),
          findsOneWidget);
      await t.tap(_k('takt-back'));
      await t.pumpAndSettle();
    }
  });

  testWidgets('B4: Karte des Skitags öffnet die angetippte Abfahrt',
      (t) async {
    _size(t, const Size(390, 2400));
    FakeBasemap();
    // Zwei Abfahrten nebeneinander statt übereinander.
    final route = [
      for (final (i, q) in day.profile.indexed)
        Offset(
            q.runIndex == 2 ? .9 : .1, i / (day.profile.length - 1)),
    ];
    await t.pumpWidget(_app(_page(TaktSkiOverview(ski: day, route: route))));
    await t.pumpAndSettle();
    final map = t.getRect(_k('takt-ski-route-map'));
    final r = day.runs[1];
    final mid = (r.startPointIndex + r.endPointIndex) ~/ 2;
    final side = map.height - 24;
    await t.tapAt(map.topLeft +
        Offset((map.width - side) / 2 + .9 * side,
            12 + route[mid].dy * side));
    await t.pumpAndSettle();
    expect(t.widget<TaktRunScreen>(find.byType(TaktRunScreen)).run.index, 2);
    await t.tap(_k('takt-back'));
    await t.pumpAndSettle();
    // Daneben getippt passiert nichts.
    await t.tapAt(map.topLeft + const Offset(4, 4));
    await t.pumpAndSettle();
    expect(find.byType(TaktRunScreen), findsNothing);
    // Ausgewählt über die Leiste darunter.
    await t.ensureVisible(find.text('Abf. 3'));
    await t.pumpAndSettle();
    await t.tap(find.text('Abf. 3'));
    await t.pumpAndSettle();
    await t.tap(_k('takt-ski-open-run'));
    await t.pumpAndSettle();
    expect(t.widget<TaktRunScreen>(find.byType(TaktRunScreen)).run.index, 3);
  });

  testWidgets('B4: zum Antippen lädt die Karte nur ein, wenn es Abfahrten gibt',
      (t) async {
    _size(t, const Size(390, 2400));
    FakeBasemap();
    // Ohne Höhe erkennt Takt keine Abfahrten.
    final flat = analyzeSkiSession(points: [
      for (final p in skiDayPoints(const [_legs]))
        RoutePoint(
            seq: p.seq, tsMs: p.tsMs, lat: p.lat, lng: p.lng, speed: p.speed),
    ])!;
    expect(flat.runs, isEmpty);
    for (final (ski, hint) in [(day, findsOneWidget), (flat, findsNothing)]) {
      await t.pumpWidget(_app(_page(TaktSkiOverview(
          key: ObjectKey(ski),
          ski: ski,
          route: [for (final _ in ski.profile) const Offset(.5, .5)]))));
      await FakeBasemap.settle(t);
      expect(_k('takt-ski-route-map'), findsOneWidget);
      expect(find.textContaining('Tippe auf eine Abfahrt'), hint);
    }
  });

  testWidgets('B3: Skitag und Abfahrt liegen auf der geladenen Karte',
      (t) async {
    _size(t, const Size(390, 3200));
    final m = FakeBasemap();
    await m.load(t, sampleResort());
    final route = [for (final _ in day.profile) const Offset(.5, .5)];
    await t.pumpWidget(_app(_page(Column(children: [
      TaktSkiOverview(ski: day, route: route),
      TaktSkiRunsTab(ski: day),
    ]))));
    await FakeBasemap.settle(t);
    expect(find.byType(BasemapLayer), findsOneWidget);
    expect(find.text('Datenquelle: basemap.at'), findsOneWidget);
    await t.tap(_k('takt-ski-run-1'));
    await t.pumpAndSettle();
    await FakeBasemap.settle(t);
    expect(
        find.descendant(
            of: _k('run-map-card'), matching: find.byType(BasemapLayer)),
        findsOneWidget);
    expect(find.text('Datenquelle: basemap.at'), findsOneWidget);
    expect(m.asked, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('B3: ohne Karte bleibt der Skitag wie bisher', (t) async {
    _size(t, const Size(390, 2400));
    FakeBasemap();
    await t.pumpWidget(_app(_page(TaktSkiOverview(
        ski: day,
        route: [for (final _ in day.profile) const Offset(.5, .5)]))));
    await FakeBasemap.settle(t);
    expect(find.byType(BasemapLayer), findsNothing);
    expect(find.textContaining('basemap.at'), findsNothing);
    expect(t.getSize(_k('takt-ski-route-map')).height, 200);
  });

  group('B4: Fahrten im Detail einer Piste', () {
    BookletDetailSheet sheet(List<BookletCheckin> rides) {
      final d = sampleData(), r = d.resort;
      return BookletDetailSheet(
        data: ValueNotifier(BookletData(r, rides, const [])),
        item: r.pistes.first,
        season: null,
        onToggle: () {},
      );
    }

    testWidgets('öffnen ihre Abfahrt, ohne passende sind sie nicht antippbar',
        (t) async {
      _size(t, const Size(390, 1400));
      FakeBasemap();
      final id = sampleResort().pistes.first.id;
      final hit = _ride(id, day.runs[2], 90);
      final lost = BookletCheckin(
        kind: BookletKind.piste,
        itemId: id,
        sessionId: 's',
        runIndex: 0,
        tsMs: day.runs[2].endTsMs + 3600000,
      );
      final gone = BookletCheckin(
        kind: BookletKind.piste,
        itemId: id,
        sessionId: 'weg',
        runIndex: 0,
        tsMs: day.runs[1].startTsMs,
      );
      _source(_Source(days: {'s': day}));
      await t.pumpWidget(_app(Scaffold(body: sheet([gone, hit, lost]))));
      await t.pumpAndSettle();
      expect(_k('booklet-ride-${hit.tsMs}'), findsOneWidget);
      expect(_k('booklet-ride-${lost.tsMs}'), findsNothing);
      expect(_k('booklet-ride-${gone.tsMs}'), findsNothing);
      await t.tap(_k('booklet-ride-${hit.tsMs}'));
      await t.pumpAndSettle();
      expect(
          t.widget<TaktRunScreen>(find.byType(TaktRunScreen)).run.index, 3);
    });
  });

  group('B5', () {
    testWidgets('Wischen, Tippen und Karte bewegen beide Punkte zusammen',
        (t) async {
      _size(t, const Size(390, 1600));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pumpAndSettle();
      expect(_at(t), 0);
      final box = t.getRect(_k('run-profile'));
      final mid = track.indexAtDist(track.distM.last / 2);
      await t.tapAt(box.center);
      await t.pump();
      expect(_at(t), closeTo(track.playS[mid], 2));
      expect(_readout(t), contains('${(track.run.maxSpeedMps! * 3.6).round()}|km/h'));
      await t.dragFrom(box.center, Offset(box.width / 2, 0));
      await t.pump();
      expect(_at(t), closeTo(track.playEnd, 1));

      final layout = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<RunMapPainter>()
          .single
          .layout;
      final map = t.getRect(_k('run-map'));
      const i = 40;
      await t.tapAt(map.topLeft + layout.pts[i]);
      await t.pump();
      expect(_at(t), track.playS[i]);
      final alt = track.altM[i]!.round(), deg = track.slopeDeg[i]!.round();
      expect(_readout(t),
          '${(track.speedMps[i]! * 3.6).round()}|km/h|$alt|Höhe m|$deg°|'
          'Gefälle|${track.hr[i]}|Puls');
    });

    testWidgets('quer gehalten sind Karte und Abspielen zugleich zu sehen',
        (t) async {
      _size(t, const Size(860, 400));
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pump();
      expect(t.getRect(_k('run-map')).height, greaterThan(150));
      expect(t.getRect(_k('run-play')).bottom, lessThan(400));
    });

    testWidgets('Abspielen läuft zehnmal so schnell und hält an', (t) async {
      _size(t, const Size(390, 1600));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pumpAndSettle();
      await t.tap(_k('run-play'));
      await t.pump();
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(_at(t), closeTo(10, .5));
      await t.tap(_k('run-play'));
      final held = _at(t);
      await t.pump(const Duration(seconds: 1));
      expect(_at(t), held);
      // Weiter bis ins Ziel, dann von vorn.
      await t.tap(_k('run-play'));
      for (var i = 0; i < 900; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(_at(t), track.playEnd);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.tap(_k('run-play'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(_at(t), lessThan(2));
      await t.tap(_k('run-play'));
      await t.pump();
    });

    testWidgets('ohne Animationen springt der Punkt in Schritten', (t) async {
      _size(t, const Size(390, 1600));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run), still: true));
      await t.pumpAndSettle();
      await t.tap(_k('run-play'));
      await t.pump(const Duration(milliseconds: 900));
      expect(_at(t), 0);
      await t.pump(const Duration(milliseconds: 200));
      expect(_at(t), 10);
      await t.pump(const Duration(seconds: 1));
      expect(_at(t), 20);
      // Seite zu: nichts läuft weiter.
      await t.tap(_k('run-play'));
      await t.pump(const Duration(seconds: 2));
      expect(_at(t), 20);
    });

    testWidgets('Vorlesehilfe kann den Punkt bewegen', (t) async {
      final h = t.ensureSemantics();
      _size(t, const Size(390, 1600));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pumpAndSettle();
      final node = t.getSemantics(_k('run-profile'));
      expect(node.value, contains('nach 0 m'));
      t.binding.performSemanticsAction(SemanticsActionEvent(
        type: SemanticsAction.increase,
        viewId: t.view.viewId,
        nodeId: node.id,
      ));
      await t.pump();
      expect(_at(t), greaterThan(0));
      h.dispose();
    });
  });

  group('B6', () {
    testWidgets('besondere Stellen springen dorthin', (t) async {
      _size(t, const Size(390, 700));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pumpAndSettle();
      for (final (key, i, value) in [
        ('fastest', track.fastest!, '64 km/h'),
        ('steepest', track.steepest!, '${run.maxSlopeDeg!.round()}°'),
        ('halt', track.halt!.index, '${track.halt!.sec} s'),
      ]) {
        final row = _k('run-spot-$key');
        await t.ensureVisible(row);
        await t.pumpAndSettle();
        expect(find.descendant(of: row, matching: find.text(value)),
            findsOneWidget);
        expect(
            find.descendant(
                of: row,
                matching: find.text('nach ${track.distM[i].round()} m')),
            findsOneWidget);
        await t.tap(row);
        await t.pumpAndSettle();
        expect(_at(t), track.playS[i]);
        // Die Karte mit dem Punkt ist wieder zu sehen.
        expect(t.getRect(_k('run-map')).top, greaterThanOrEqualTo(0));
      }
    });

    testWidgets('ohne Halt fehlt die Zeile', (t) async {
      _size(t, const Size(390, 1800));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: day.runs[1])));
      await t.pumpAndSettle();
      expect(_k('run-spot-fastest'), findsOneWidget);
      expect(_k('run-spot-halt'), findsNothing);
    });

    testWidgets('Platz und Abstand erst ab zwei gestoppten Fahrten',
        (t) async {
      _size(t, const Size(390, 1800));
      FakeBasemap();
      final r = sampleResort(), piste = r.pistes.first;
      final mine = _ride(piste.id, run, 118);
      Future<void> show(List<BookletCheckin> timed, Key key) async {
        _source(_Source(
            found: RunPlace(r, [RunPiste(piste, mine, timed)])));
        await t.pumpWidget(_app(
            TaktRunScreen(key: key, day: day, run: run, sessionId: 's')));
        await t.pumpAndSettle();
        expect(
            find.descendant(
                of: _k('run-piste-${piste.id}'),
                matching: find.text(piste.name)),
            findsOneWidget);
        expect(find.byType(PisteSign), findsOneWidget);
        expect(find.text('1:58'), findsOneWidget);
      }

      await show([mine], const ValueKey(1));
      expect(find.textContaining('Platz'), findsNothing);
      await show([
        mine,
        _ride(piste.id, day.runs[2], 112),
        _ride(piste.id, day.runs[1], 130),
      ], const ValueKey(2));
      expect(find.textContaining('Platz 2 von 3'), findsOneWidget);
      expect(find.text('+0:06'), findsOneWidget);
      await show([mine, _ride(piste.id, day.runs[1], 130)],
          const ValueKey(3));
      expect(find.textContaining('Platz 1 von 2'), findsOneWidget);
      expect(find.text('Bestzeit'), findsOneWidget);
    });

    testWidgets('Tempobereiche ergeben zusammen 100 Prozent', (t) async {
      _size(t, const Size(390, 1800));
      FakeBasemap();
      await t.pumpWidget(_app(TaktRunScreen(day: day, run: run)));
      await t.pumpAndSettle();
      final all = t
          .widgetList<Text>(find.descendant(
              of: _k('run-bands'), matching: find.byType(Text)))
          .map((w) => w.data!)
          .toList();
      expect(all, containsAll(['0–20', '20–35', '35–50', '50+']));
      final pct = [
        for (final s in all)
          if (RegExp(r'^(\d+) %$').firstMatch(s) case final m?)
            int.parse(m.group(1)!),
      ];
      expect(pct, hasLength(4));
      expect(pct.reduce((a, b) => a + b), 100);
      // Der Balken darüber hat dieselben Anteile.
      final bars = [for (var i = 0; i < 4; i++) t.getSize(_k('run-band-$i'))];
      final wide = bars.fold(0.0, (a, b) => a + b.width);
      for (final (i, b) in bars.indexed) {
        expect(b.height, greaterThan(8));
        expect(b.width / wide * 100, closeTo(pct[i], 1));
      }
    });
  });

  testWidgets('B7: dieselben Werte wie in der Liste', (t) async {
    _size(t, const Size(390, 2400));
    FakeBasemap();
    await t.pumpWidget(_app(_page(TaktSkiRunsTab(ski: day))));
    final list = t
        .widgetList<Text>(find.descendant(
            of: _k('takt-ski-run-1'), matching: find.byType(Text)))
        .map((w) => w.data)
        .join(' | ');
    await t.tap(_k('takt-ski-run-1'));
    await t.pumpAndSettle();
    final cells = t
        .widgetList<Text>(find.descendant(
            of: _k('run-values'), matching: find.byType(Text)))
        .map((w) => w.data!)
        .toList();
    String of(String label) => cells[cells.indexOf(label) - 1];
    expect(list, contains('${of('Top km/h')} | km/h'));
    expect(list, contains('Ø ${of('Ø km/h')} km/h'));
    expect(list, contains('↓ ${of('Höhenmeter')} hm'));
    expect(list, contains('${of('Länge km')} km'));
    expect(list, contains('Ø ${of('Ø Gefälle')} ('));
    expect(list, contains('Max ${of('Max. Gefälle')} ('));
    expect(list, contains('${of('Ø Puls')} / ${of('Max. Puls')} bpm'));
    final [m, s] = of('Dauer').split(':').map(int.parse).toList();
    expect(list, contains('${m}m ${s}s'));
  });

  testWidgets('B7: ohne Puls und Sensoren fehlen diese Werte ganz',
      (t) async {
    _size(t, const Size(390, 1800));
    FakeBasemap();
    final bare = skiDay(const [_legs], pulse: false);
    await t.pumpWidget(_app(TaktRunScreen(day: bare, run: bare.runs.single)));
    await t.pumpAndSettle();
    expect(find.textContaining('Puls'), findsNothing);
    for (final s in ['Schwünge', 'Radius', 'G-Kraft', 'Sprünge']) {
      expect(find.textContaining(s), findsNothing);
    }
    expect(_readout(t), isNot(contains('–')));
  });

  testWidgets('B7: eine GPS-Lücke wird benannt und nicht gefüllt', (t) async {
    _size(t, const Size(390, 1800));
    FakeBasemap();
    final d = skiDay(const [
      [Leg(30, 12, 15), Leg(20, 12, 15, blind: true), Leg(30, 12, 15)],
    ]);
    await t.pumpWidget(_app(TaktRunScreen(day: d, run: d.runs.single)));
    await t.pumpAndSettle();
    expect(find.textContaining('kein GPS'), findsOneWidget);
    await t.pumpWidget(_app(
        TaktRunScreen(key: UniqueKey(), day: day, run: run)));
    await t.pumpAndSettle();
    expect(find.textContaining('kein GPS'), findsNothing);
  });

  testWidgets('A1: Abfahrts-Seite stürzt ohne gehaltenes Höchsttempo nicht ab',
      (t) async {
    // N1: Spärliche Punkte mit Plattform-Tempo → maxSpeedMps == null.
    _size(t, const Size(390, 2400));
    FakeBasemap();
    final sparse = [
      for (var i = 0; i < 12; i++)
        RoutePoint(
          seq: i,
          tsMs: 1798790400000 + i * 16000,
          lat: 47.3 - (i * 160.0) / kMetersPerDegree,
          lng: 13.4,
          alt: 2000 - i * 30.0,
          accuracy: 5,
          speed: 25.0,
        ),
    ];
    final d = analyzeSkiSession(points: sparse)!;
    expect(d.runs.single.maxSpeedMps, isNull);
    await t.pumpWidget(_app(TaktRunScreen(day: d, run: d.runs.single)));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(_k('run-spot-fastest'), findsNothing);
  });

  testWidgets('B5: 360 px, 1,3× Schrift: die Beschriftungen bleiben ganz',
      (t) async {
    _size(t, const Size(360, 2400));
    FakeBasemap();
    await t.pumpWidget(_app(TaktRunScreen(day: day, run: run), scale: 1.3));
    await t.pumpAndSettle();
    final labels = find.descendant(
        of: _k('run-readout'), matching: find.byType(RichText));
    expect(labels, findsAtLeastNWidgets(8));
    for (final e in labels.evaluate()) {
      final r = e.renderObject! as RenderParagraph;
      expect(r.didExceedMaxLines, isFalse, reason: r.text.toPlainText());
      expect(r.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(r.size.width + .5),
          reason: r.text.toPlainText());
    }
  });

  for (final mode in Brightness.values) {
    testWidgets('B7: 360 px, 1,3× Schrift, ${mode.name}: nichts läuft über, '
        'alle Zahlen weichen dem Streifen aus', (t) async {
      _size(t, const Size(360, 2400));
      FakeBasemap();
      final r = sampleResort(), piste = r.pistes.first;
      final mine = _ride(piste.id, run, 718);
      _source(_Source(
          found: RunPlace(r, [
        for (final q in r.pistes.take(2))
          RunPiste(q, mine, [mine, _ride(piste.id, day.runs[2], 112)]),
      ])));
      for (final stripe in [null, .25, .52, .8]) {
        TaktStripe.fraction.value = stripe;
        await t.pumpWidget(_app(
            TaktRunScreen(
                key: UniqueKey(), day: day, run: run, sessionId: 's'),
            scale: 1.3,
            mode: mode));
        await t.pumpAndSettle();
        await expectDigitsDodge(t);
        await t.tapAt(t.getCenter(_k('run-profile')));
        await t.pumpAndSettle();
        await expectDigitsDodge(t);
      }
      addTearDown(() => TaktStripe.fraction.value = null);
      await t.pumpWidget(_app(
          _page(TaktSkiRunsTab(ski: day)), scale: 1.3, mode: mode));
      await t.pumpAndSettle();
      await expectDigitsDodge(t);
    });
  }
}
