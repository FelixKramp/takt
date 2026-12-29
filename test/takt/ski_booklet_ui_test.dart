// Feature 22 – Sammelheft-Oberfläche (A1, A4–A6, A8, A9).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_map.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_screen.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_search.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_text.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_widgets.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/booklet/osm_resort_client.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/grammar.dart' show SubTabs;

import 'support/basemap_fake.dart';
import 'support/booklet_digits.dart';
import 'support/booklet_sample.dart';

Widget _app(Widget child,
        {double scale = 1, Brightness mode = Brightness.light}) =>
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

class _Host {
  _Host([BookletData? d]) : data = ValueNotifier(d ?? sampleData());
  final ValueNotifier<BookletData> data;
  final calls = <String>[];
  Object? updateError;

  Widget get view => BookletView(
        data: data,
        now: DateTime(2026, 12, 28),
        onPick: () => calls.add('pick'),
        onToggle: (i, s) async => calls.add('toggle ${i.id} ${s?.label}'),
        onRematch: () async => calls.add('rematch'),
        onUpdate: () async {
          calls.add('update');
          if (updateError != null) throw updateError!;
        },
        onRemove: () async => calls.add('remove'),
      );
}

Finder _row(String id) => find.byKey(ValueKey('booklet-item-$id'));

Future<void> _tab(WidgetTester t, int i) async {
  await t.tap(find.byKey(ValueKey('booklet-tab-$i')));
  await t.pumpAndSettle();
}

Future<void> _chip(WidgetTester t, String bar, String text) async {
  final f = find.descendant(
      of: find.byKey(ValueKey(bar)), matching: find.text(text));
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => bookletIsolates = false);
  tearDown(() => TaktStripe.fraction.value = null);

  testWidgets('A6: Fortschritt nach Pisten, Farben und Liften', (t) async {
    _size(t, const Size(390, 1600));
    await t.pumpWidget(_app(_Host().view));
    // 10 Pisten, gefahren 1, 2, 2a, 3, 7 und von Hand 4.
    expect(find.text('6'), findsOneWidget);
    expect(find.text(' / 10'), findsOneWidget);
    expect(find.text('60 %'), findsOneWidget);
    expect(find.text('3 von 3'), findsOneWidget); // Blau
    expect(find.text('2 von 4'), findsOneWidget); // Rot
    expect(find.text('1 von 2'), findsOneWidget); // Schwarz
    expect(find.text(' / 4'), findsOneWidget); // Lifte
    expect(find.text('Karte: © OpenStreetMap-Mitwirkende'), findsOneWidget);
  });

  testWidgets('A5: Saison und „Alle Zeiten" ändern Stand, Datum und Bestzeit',
      (t) async {
    _size(t, const Size(390, 1600));
    await t.pumpWidget(_app(_Host().view));
    await _chip(t, 'booklet-seasons', '2025/26');
    expect(find.text('2'), findsOneWidget);
    await _tab(t, 1);
    expect(find.descendant(of: _row('p1'), matching: find.text('2:51')),
        findsOneWidget);
    await _chip(t, 'booklet-seasons', 'Alle Zeiten');
    expect(find.descendant(of: _row('p1'), matching: find.text('2:11')),
        findsOneWidget);
    expect(
        find.descendant(
            of: _row('p1'), matching: find.textContaining('4 Fahrten')),
        findsOneWidget);
    expect(
        find.descendant(
            of: _row('p1'), matching: find.textContaining('27.12.2026')),
        findsOneWidget);
  });

  testWidgets('A5: gewählte Saison bleibt, wenn ihr letzter Haken wegfällt',
      (t) async {
    _size(t, const Size(390, 1600));
    final d = sampleData();
    final hand = BookletOverride(
      kind: BookletKind.piste,
      itemId: d.resort.pistes.first.id,
      season: const SkiSeason(2021),
      state: OverrideState.checked,
      updatedMs: DateTime(2026, 12, 28).millisecondsSinceEpoch,
    );
    final h = _Host(BookletData(d.resort, d.checkins, [hand]));
    await t.pumpWidget(_app(h.view));
    await _chip(t, 'booklet-seasons', '2021/22');
    h.data.value = BookletData(d.resort, d.checkins, const []);
    await t.pumpAndSettle();
    final tabs = t.widget<SubTabs>(find.byKey(const ValueKey('booklet-seasons')));
    expect(tabs.items[tabs.index], '2021/22');
    await _tab(t, 1);
    await t.tap(find.byKey(const ValueKey('booklet-tick-p10')));
    expect(h.calls.last, 'toggle p10 2021/22');
  });

  test('A6: Prozent wird abgerundet, aber nicht verrechnet', () {
    const t = BookletText(true, null);
    expect(t.percent(29 / 50), '58 %');
    expect(t.percent(29 / 100), '29 %');
    expect(t.percent(99 / 100.5), '98 %');
    expect(t.percent(1), '100 %');
  });

  testWidgets('A6: Pistenliste filtert nach Stand, Farbe und Suchtext',
      (t) async {
    _size(t, const Size(390, 1600));
    await t.pumpWidget(_app(_Host().view));
    await _tab(t, 1);
    expect(find.byType(BookletRow), findsNWidgets(10));
    await _chip(t, 'booklet-piste-filter', 'Offen');
    expect(find.byType(BookletRow), findsNWidgets(4));
    expect(_row('p1'), findsNothing);
    await _chip(t, 'booklet-piste-filter', 'Gefahren');
    expect(find.byType(BookletRow), findsNWidgets(6));
    await _chip(t, 'booklet-piste-filter', 'Schwarz');
    expect(find.byType(BookletRow), findsNWidgets(2));
    await _chip(t, 'booklet-piste-filter', 'Alle');
    await t.enterText(find.byType(TextField), 'sonnen');
    await t.pumpAndSettle();
    expect(find.byType(BookletRow), findsNWidgets(2));
    await t.enterText(find.byType(TextField), '10');
    await t.pumpAndSettle();
    expect(_row('p10'), findsOneWidget);
    expect(find.byType(BookletRow), findsOneWidget);
    await t.enterText(find.byType(TextField), 'xyz');
    await t.pumpAndSettle();
    expect(find.text('Nichts gefunden.'), findsOneWidget);
  });

  testWidgets('A6: Lifte mit Typ, Fahrten und Filter', (t) async {
    _size(t, const Size(390, 1200));
    await t.pumpWidget(_app(_Host().view));
    await _tab(t, 2);
    expect(find.byType(BookletRow), findsNWidgets(4));
    expect(
        find.descendant(
            of: _row('l1'), matching: find.textContaining('Gondel')),
        findsOneWidget);
    expect(
        find.descendant(
            of: _row('l1'), matching: find.textContaining('2 Fahrten')),
        findsOneWidget);
    expect(find.descendant(of: _row('l4'), matching: find.text('Schlepplift')),
        findsOneWidget);
    await _chip(t, 'booklet-lift-filter', 'Offen');
    expect(find.byType(BookletRow), findsNWidgets(2));
  });

  testWidgets('A4: Haken in der Liste meldet Piste und Saison', (t) async {
    _size(t, const Size(390, 1600));
    final h = _Host();
    await t.pumpWidget(_app(h.view));
    await _tab(t, 1);
    await t.tap(find.byKey(const ValueKey('booklet-tick-p10')));
    await _chip(t, 'booklet-seasons', 'Alle Zeiten');
    await t.tap(find.byKey(const ValueKey('booklet-tick-p1')));
    expect(h.calls, ['toggle p10 2026/27', 'toggle p1 null']);
    // Von Hand: markiert, aber ohne Tempo und Zeit.
    final manual = find.descendant(
        of: _row('p4'), matching: find.textContaining('von Hand'));
    expect(manual, findsOneWidget);
    expect(find.descendant(of: _row('p4'), matching: find.textContaining('km/h')),
        findsNothing);
  });

  testWidgets('A9: Detail zeigt Bestzeit, alle Fahrten und den Abstand',
      (t) async {
    _size(t, const Size(390, 1400));
    await t.pumpWidget(_app(_Host().view));
    await _tab(t, 1);
    await t.tap(_row('p1'));
    await t.pumpAndSettle();
    final sheet = find.byType(BookletDetailSheet);
    Finder inSheet(String s) =>
        find.descendant(of: sheet, matching: find.text(s));
    expect(inSheet('2:11'), findsNWidgets(2)); // Kopf und Liste
    expect(inSheet('2:38'), findsOneWidget);
    expect(inSheet('+0:27'), findsOneWidget);
    expect(inSheet('ohne Zeit'), findsOneWidget); // Fahrt ohne ganze Strecke
    expect(inSheet('26.12.2026'), findsNWidgets(2));
    expect(inSheet('3.2.2026'), findsNothing); // andere Saison
    expect(find.text('Keine Zeitmessung möglich'), findsNothing);
  });

  testWidgets('A9: Piste ohne Messstrecke sagt das ehrlich', (t) async {
    _size(t, const Size(390, 1400));
    await t.pumpWidget(_app(_Host().view));
    await _tab(t, 1);
    await t.tap(_row('p2a'));
    await t.pumpAndSettle();
    expect(find.text('Keine Zeitmessung möglich'), findsOneWidget);
    expect(find.text('ohne Zeit'), findsNothing);
  });

  testWidgets('A4: Haken im Detail ändert das offene Blatt sofort', (t) async {
    _size(t, const Size(390, 1400));
    final h = _Host();
    await t.pumpWidget(_app(h.view));
    await _tab(t, 1);
    await t.tap(_row('p1'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('booklet-toggle')));
    expect(h.calls, ['toggle p1 2026/27']);
    final d = h.data.value;
    h.data.value = BookletData(d.resort, d.checkins, [
      BookletOverride(
        kind: BookletKind.piste,
        itemId: 'p1',
        season: const SkiSeason(2026),
        state: OverrideState.dismissed,
        updatedMs: DateTime(2026, 12, 28).millisecondsSinceEpoch,
      ),
    ]);
    await t.pumpAndSettle();
    expect(find.text('Wieder zählen'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(BookletDetailSheet),
            matching: find.text('3 erkannte Fahrten ausgeblendet')),
        findsOneWidget);
    expect(find.text('2:11'), findsNothing);
  });

  testWidgets('A6: Tipp auf die Karte wählt die Piste aus', (t) async {
    _size(t, const Size(390, 1800));
    await t.pumpWidget(_app(_Host().view));
    expect(find.text('Tippe auf eine Piste oder einen Lift.'), findsOneWidget);
    final map = find.byKey(const ValueKey('booklet-map'));
    final box = t.getRect(map);
    final layout = BookletMapLayout(sampleResort(), box.size);
    // Einen Punkt suchen, an dem sicher die „Weltcup"-Piste liegt.
    Offset? at;
    for (var y = 4.0; y < box.height && at == null; y += 4) {
      for (var x = 4.0; x < box.width; x += 4) {
        if (layout.hit(Offset(x, y), 2)?.id == 'p10') {
          at = Offset(x, y);
          break;
        }
      }
    }
    await t.tapAt(box.topLeft + at!);
    await t.pumpAndSettle();
    expect(_row('p10'), findsOneWidget);
    expect(find.text('Tippe auf eine Piste oder einen Lift.'), findsNothing);
    // Groß öffnen übernimmt die Auswahl.
    await t.tap(find.byKey(const ValueKey('booklet-map-large')));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(_row('p10'), findsOneWidget);
    await expectDigitsDodge(t);
  });

  testWidgets('A1: Karte aktualisieren meldet Netzfehler, Entfernen fragt nach',
      (t) async {
    _size(t, const Size(390, 1800));
    final h = _Host()
      ..updateError = const ResortLoadException(ResortLoadError.offline);
    await t.pumpWidget(_app(h.view));
    await t.tap(find.byKey(const ValueKey('booklet-update')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Keine Verbindung'), findsOneWidget);
    expect(find.text('Musterberg'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 5));
    await t.tap(find.byKey(const ValueKey('booklet-remove')));
    await t.pumpAndSettle();
    await t.tap(find.text('Behalten'));
    await t.pumpAndSettle();
    expect(h.calls, ['update']);
    await t.tap(find.byKey(const ValueKey('booklet-remove')));
    await t.pumpAndSettle();
    await t.tap(find.text('Entfernen'));
    await t.pumpAndSettle();
    expect(h.calls, ['update', 'remove']);
  });

  for (final (mode, stripe) in [
    (Brightness.light, null),
    (Brightness.dark, .52),
  ]) {
    testWidgets('A8: 360 px, 1,3× Schrift, ${mode.name}: nichts läuft über, '
        'alle Zahlen weichen dem Streifen aus', (t) async {
      _size(t, const Size(360, 1500));
      TaktStripe.fraction.value = stripe;
      await t.pumpWidget(_app(_Host().view, scale: 1.3, mode: mode));
      await expectDigitsDodge(t);
      await _chip(t, 'booklet-seasons', 'Alle Zeiten');
      for (final tab in [1, 2]) {
        await _tab(t, tab);
        await expectDigitsDodge(t);
      }
      await _tab(t, 1);
      for (final id in ['p1', 'p2a', 'p10', 'p4']) {
        await t.ensureVisible(_row(id));
        await t.tap(_row(id));
        await t.pumpAndSettle();
        await expectDigitsDodge(t);
        Navigator.of(t.element(find.byType(BookletDetailSheet))).pop();
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
    });
  }

  group('Suche', () {
    testWidgets('A1/A8: Netz erst nach einem Tipp, dann laden und schließen',
        (t) async {
      _size(t, const Size(360, 1200));
      final b = _Backend(), m = FakeBasemap();
      String? got;
      await t.pumpWidget(_app(Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await openResortSearch(c, backend: b),
          child: const Text('auf'),
        ),
      )));
      await t.tap(find.text('auf'));
      await t.pumpAndSettle();
      expect(b.requests, isEmpty);
      await t.tap(find.byKey(const ValueKey('booklet-near-last')));
      await t.pumpAndSettle();
      expect(b.requests, ['near']);
      expect(find.text('Musterberg'), findsOneWidget);
      expect(find.text('hier'), findsOneWidget);
      await t.tap(find.text('Laden'));
      await FakeBasemap.settle(t);
      expect(b.installed, ['way/1']);
      // Feature 23: danach die Frage nach dem Kartenbild, noch ohne Anfrage.
      expect(m.asked, isEmpty);
      expect(got, isNull);
      await t.tap(find.byKey(const ValueKey('basemap-skip')));
      await t.pumpAndSettle();
      expect(got, 'way/1');
    });

    for (final (what, end) in [
      ('wegwischen', false),
      ('Karte laden', true),
    ]) {
      testWidgets('B1 (Feature 23): nach dem Laden $what, Gebiet ist da',
          (t) async {
        _size(t, const Size(360, 1200));
        final b = _Backend(), m = FakeBasemap();
        String? got;
        await t.pumpWidget(_app(Builder(
          builder: (c) => TextButton(
            onPressed: () async => got = await openResortSearch(c, backend: b),
            child: const Text('auf'),
          ),
        ), scale: 1.3));
        await t.tap(find.text('auf'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('booklet-near-last')));
        await t.pumpAndSettle();
        await t.tap(find.text('Laden'));
        await FakeBasemap.settle(t);
        await expectDigitsDodge(t);
        if (end) {
          await t.tap(find.byKey(const ValueKey('basemap-load')));
          await t.pump();
          expect(m.store.statusOf(sampleResort())!.running, isTrue);
          await m.finish(t, sampleResort());
          expect(m.asked, isNotEmpty);
          expect(m.store.statusOf(sampleResort())!.error, isNull);
        } else {
          await t.tapAt(const Offset(180, 10));
        }
        await t.pumpAndSettle();
        expect(find.byType(TaktResortSearchSheet), findsNothing);
        expect(got, 'way/1');
        expect(m.asked.isEmpty, !end);
      });
    }

    testWidgets('A1: Fehler bleibt wiederholbar', (t) async {
      _size(t, const Size(360, 1200));
      final b = _Backend()..fail = true;
      await t.pumpWidget(_app(TaktResortSearchSheet(backend: b)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Musterberg');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('booklet-search-go')));
      await t.pumpAndSettle();
      expect(find.text('Kartenserver ausgelastet'), findsOneWidget);
      b.fail = false;
      await t.tap(find.byKey(const ValueKey('booklet-error')));
      await t.pumpAndSettle();
      expect(find.text('Kartenserver ausgelastet'), findsNothing);
      expect(find.text('Laden'), findsOneWidget);
    });

    testWidgets('A1: ohne Standortfreigabe klare Meldung, keine Abfrage',
        (t) async {
      _size(t, const Size(360, 1200));
      final b = _Backend();
      await t.pumpWidget(_app(TaktResortSearchSheet(backend: b), scale: 1.3));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('booklet-near-here')));
      await t.pumpAndSettle();
      expect(find.text('Kein Standort'), findsOneWidget);
      expect(b.requests, isEmpty);
    });
  });

  test('A6: Karte bleibt im Rahmen und trifft nur in der Nähe', () {
    final l = BookletMapLayout(sampleResort(), const Size(300, 250));
    expect(l.hit(const Offset(-200, -200), 24), isNull);
    expect(BookletMapLayout.aspectOf(sampleResort()), inInclusiveRange(.6, 1.1));
  });
}

class _Backend implements ResortSearchBackend {
  final requests = <String>[];
  final installed = <String>[];
  bool fail = false;

  @override
  OsmResortClient client() => OsmResortClient(client: MockClient((r) async {
        final q = r.bodyFields['data'] ?? '';
        requests.add(q.contains('around:')
            ? 'near'
            : q.contains('out geom')
                ? 'download'
                : 'name');
        if (fail) return http.Response('', 504);
        return http.Response(
            q.contains('piste:type') ? _resortJson : _hitJson, 200);
      }));

  @override
  Future<GeoPt?> here() async => null;
  @override
  Future<void> install(SkiResort r) async => installed.add(r.id);
  @override
  Future<GeoPt?> lastSkiPlace() async => (lat: 47.3, lng: 13.4);
  @override
  Future<Set<String>> loadedIds() async => {};
}

const _hitJson = '{"elements":[{"type":"way","id":1,'
    '"tags":{"landuse":"winter_sports","name":"Musterberg"},'
    '"bounds":{"minlat":47.2,"minlon":13.3,"maxlat":47.4,"maxlon":13.5}}]}';

const _resortJson = '{"elements":[{"type":"way","id":1,'
    '"tags":{"landuse":"winter_sports","name":"Musterberg"},"geometry":['
    '{"lat":47.2,"lon":13.3},{"lat":47.2,"lon":13.5},{"lat":47.4,"lon":13.5},'
    '{"lat":47.4,"lon":13.3},{"lat":47.2,"lon":13.3}]},'
    '{"type":"way","id":11,"tags":{"piste:type":"downhill",'
    '"piste:difficulty":"easy","ref":"1","name":"Hang"},'
    '"geometry":[{"lat":47.31,"lon":13.4},{"lat":47.3,"lon":13.4}]}]}';
