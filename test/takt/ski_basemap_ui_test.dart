// Feature 23 – Kartenbild in der Oberfläche (B1–B3, B7).
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_layer.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_tiles.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_screen.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';

import 'support/basemap_fake.dart';
import 'support/booklet_digits.dart';
import 'support/booklet_sample.dart';

Widget _app(Widget child,
        {double scale = 1, Brightness mode = Brightness.dark}) =>
    MaterialApp(
      theme: ThemeData(brightness: mode),
      locale: const Locale('de'),
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: TaktLook(child: Scaffold(body: child)),
      ),
    );

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget _view([SkiResort? r]) {
  final d = sampleData();
  return BookletView(
    data: ValueNotifier(BookletData(r ?? d.resort, d.checkins, d.overrides)),
    now: DateTime(2026, 12, 28),
    onToggle: (_, _) async {},
    onRematch: () async {},
    onUpdate: () async {},
    onRemove: () async {},
  );
}

final _load = find.byKey(const ValueKey('basemap-load'));

void main() {
  testWidgets('B1/B2: Größe vorher, laden erst nach dem Tipp, danach entfernen',
      (t) async {
    _size(t, const Size(390, 2000));
    final m = FakeBasemap();
    await t.pumpWidget(_app(_view()));
    await FakeBasemap.settle(t);
    expect(m.asked, isEmpty);
    expect(find.textContaining('basemap.at'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Karte laden · ca\. \d+ MB$')),
        findsOneWidget);
    expect(find.byType(BasemapLayer), findsNothing);

    await t.tap(_load);
    await t.pump();
    expect(find.text('Karte lädt …'), findsOneWidget);
    await m.finish(t, sampleResort());
    expect(m.store.statusOf(sampleResort())!.complete, isTrue);
    expect(m.asked.length, basemapPlan(sampleResort()).length);
    expect(_load, findsNothing);
    expect(find.byType(BasemapLayer), findsOneWidget);
    expect(find.text('Datenquelle: basemap.at'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('booklet-basemap-remove')));
    await t.pumpAndSettle();
    await t.tap(find.text('Entfernen'));
    await t.pump();
    await FakeBasemap.until(t, () => _load.evaluate().isNotEmpty);
    expect(_load, findsOneWidget);
    expect(find.byType(BasemapLayer), findsNothing);
  });

  testWidgets('B1: ohne Netz klare Meldung, das Heft bleibt heil', (t) async {
    _size(t, const Size(390, 2000));
    final m = FakeBasemap()..offline = true;
    await t.pumpWidget(_app(_view()));
    await FakeBasemap.settle(t);
    await t.tap(_load);
    await t.pump();
    await m.finish(t, sampleResort());
    expect(find.byKey(const ValueKey('basemap-error')), findsOneWidget);
    expect(find.textContaining('Keine Verbindung'), findsOneWidget);
    expect(_load, findsOneWidget);
    expect(find.byKey(const ValueKey('booklet-map')), findsOneWidget);
  });

  testWidgets('B3: außerhalb Österreichs gibt es kein Angebot', (t) async {
    _size(t, const Size(390, 2000));
    FakeBasemap();
    final r = sampleResort();
    await t.pumpWidget(_app(_view(SkiResort(
      id: r.id,
      name: r.name,
      box: r.box,
      isArea: true,
      lifts: const [],
      updatedMs: 9,
      pistes: [
        for (final p in r.pistes)
          ResortPiste(
            id: p.id,
            ref: p.ref,
            name: p.name,
            difficulty: p.difficulty,
            lengthM: p.lengthM,
            paths: p.paths,
            lines: [
              for (final l in p.lines)
                [for (final q in l) (lat: q.lat - .75, lng: q.lng - 1.65)],
            ],
          ),
      ],
    ))));
    await FakeBasemap.settle(t);
    expect(_load, findsNothing);
    expect(find.byKey(const ValueKey('booklet-map')), findsOneWidget);
  });

  testWidgets('B3: große Karte mit Kartenbild, zoomen und antippen wie bisher',
      (t) async {
    _size(t, const Size(390, 900));
    await FakeBasemap().load(t, sampleResort());
    await t.pumpWidget(_app(_view()));
    await FakeBasemap.settle(t);
    await t.tap(find.byKey(const ValueKey('booklet-map-large')));
    await t.pumpAndSettle();
    final map = find.byKey(const ValueKey('booklet-map-zoom'));
    expect(find.descendant(of: map, matching: find.byType(BasemapLayer)),
        findsOneWidget);
    expect(
        find.descendant(
            of: map, matching: find.text('Datenquelle: basemap.at')),
        findsOneWidget);
    final c = t.getCenter(map);
    final a = await t.startGesture(c - const Offset(20, 0));
    final b = await t.startGesture(c + const Offset(20, 0));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    final v = t.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    expect(v.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1.5));
    await expectDigitsDodge(t);
  });

  for (final mode in Brightness.values) {
    testWidgets('B3: jede Kachel liegt an ihrem Platz, ${mode.name}',
        (t) async {
      _size(t, const Size(400, 400));
      final r = sampleResort(), box = resortLinesBox(r)!;
      final frame = MercatorFrame.fit(box, const Size(400, 400), pad: 12);
      // Alles hell, nur die Kacheln über der Gebietsmitte sind schwarz.
      late final white = solidPng(const Color(0xFFFFFFFF));
      late final black = solidPng(const Color(0xFF000000));
      final w = (await t.runAsync(() => white))!;
      final k = (await t.runAsync(() => black))!;
      await FakeBasemap().load(t, r,
          image: (x) => tileAt(box.center, x.z) == x ? k : w);
      await t.pumpWidget(_app(
          RepaintBoundary(
              key: const ValueKey('bild'), child: BasemapLayer(frame: frame)),
          mode: mode));
      await FakeBasemap.settle(t);
      final ro = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('bild')));
      final data = (await t.runAsync(() async {
        final img = await ro.toImage();
        return img.toByteData(format: ui.ImageByteFormat.rawRgba);
      }))!;
      int lum(Offset o) => data.getUint8((o.dy.round() * 400 + o.dx.round()) * 4);
      final z = [
        for (var z = 12; z <= 15; z++)
          if (frame.rectOf(tileAt(box.center, z)).width case final n
              when n >= 150 && n <= 320)
            z,
      ].single;
      final tile = frame.rectOf(tileAt(box.center, z));
      final inside = lum(frame.at(box.center));
      final beside = lum(Offset(
          tile.center.dx,
          tile.bottom + 20 < 400 ? tile.bottom + 20 : tile.top - 20));
      if (mode == Brightness.light) {
        expect((inside, beside), (0, 255));
      } else {
        // „Nacht" kehrt um: Weißes Papier wird dunkel, schwarze Schrift hell.
        expect(inside, greaterThan(190));
        expect(beside, lessThan(30));
      }
    });
  }

  testWidgets('B3: das Kartenbild bleibt in seinem Rahmen', (t) async {
    _size(t, const Size(400, 400));
    final r = sampleResort();
    final frame = MercatorFrame.fit(resortLinesBox(r)!, const Size(200, 200));
    await FakeBasemap().load(t, r);
    await t.pumpWidget(_app(RepaintBoundary(
      key: const ValueKey('bild'),
      child: Center(child: BasemapLayer(frame: frame)),
    )));
    await FakeBasemap.settle(t);
    final ro = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('bild')));
    final data = (await t.runAsync(() async {
      final img = await ro.toImage();
      return img.toByteData(format: ui.ImageByteFormat.rawRgba);
    }))!;
    int alpha(int x, int y) => data.getUint8((y * 400 + x) * 4 + 3);
    expect(alpha(200, 200), 255);
    expect([alpha(95, 200), alpha(305, 200), alpha(200, 95), alpha(200, 305)],
        everyElement(0));
  });

  for (final mode in Brightness.values) {
    testWidgets('B7: 360 px, 1,3× Schrift, ${mode.name}: nichts läuft über, '
        'alle Zahlen weichen dem Streifen aus', (t) async {
      _size(t, const Size(360, 2400));
      TaktStripe.fraction.value = .52;
      addTearDown(() => TaktStripe.fraction.value = null);
      final m = FakeBasemap()..offline = true;
      await t.pumpWidget(_app(_view(), scale: 1.3, mode: mode));
      await FakeBasemap.settle(t);
      await expectDigitsDodge(t);
      await t.tap(_load);
      await t.pump();
      await expectDigitsDodge(t); // Fortschritt
      await FakeBasemap.settle(t);
      await expectDigitsDodge(t); // Fehler
      m.offline = false;
      await t.tap(_load);
      await m.finish(t, sampleResort());
      expect(m.store.statusOf(sampleResort())!.complete, isTrue);
      await expectDigitsDodge(t); // fertig, mit „Kartenbild entfernen"
    });
  }
}
