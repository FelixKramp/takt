// Feature 23 – Abfahrts-Seite an der echten Datenbank (B4, B6) und bei einem
// sehr langen Skitag (B7).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/run/run_screen.dart';
import 'package:openstrap_edge/takt/ski/run/run_source.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/takt/ski/ski_summary_views.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/basemap_fake.dart';
import 'support/booklet_fixture.dart';
import 'support/run_fixture.dart';

const _up = [(300.0, 0.0), (300.0, 1500.0)];

SkiResort _resort() {
  final a = lineOf([(0, 1500), (0, 0)]), b = lineOf([(900, 1500), (900, 0)]);
  ResortPiste piste(String id, String ref, List<GeoPt> l) => ResortPiste(
        id: id,
        ref: ref,
        name: 'Piste $id',
        difficulty: PisteDifficulty.red,
        lengthM: 1500,
        lines: [l],
        paths: const [
          [0],
        ],
        timedLine: l,
      );
  return SkiResort(
    id: 'way/1',
    name: 'Gebiet',
    box: GeoBox.of([...a, ...b])!,
    isArea: true,
    pistes: [piste('links', '1', a), piste('rechts', '2', b)],
    lifts: const [],
    updatedMs: 1,
  );
}

/// Fährt je Eintrag einmal ab: `(x, Tempo)`.
Future<List<RoutePoint>> _day(
    String id, DateTime at, List<(double, double)> rides) async {
  final pts = chainRides([
    for (final (x, v) in rides) ...[
      (t) => ride(_up, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
      (t) => ride([(x, 1520), (x, -20)],
          startMs: t, speed: v, altTop: 1900, altEnd: 1500),
    ],
  ], at.millisecondsSinceEpoch, gapSec: 90);
  await _save(id, pts);
  return pts;
}

Future<void> _save(String id, List<RoutePoint> pts) async {
  await LocalDb.putSession({
    'id': id,
    'start_ts': pts.first.tsMs ~/ 1000,
    'end_ts': pts.last.tsMs ~/ 1000 + 1,
    'type': 'skiing',
    'status': 'done',
    'source': 'manual',
    'created_at': pts.first.tsMs,
  });
  await LocalDb.appendRoutePoints(id, [for (final p in pts) p.toRow(id)]);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    bookletIsolates = false;
  });
  setUp(() async {
    await LocalDb.close();
    LocalDb.dbName = 'takt_ski_run_test.db';
    await databaseFactory.deleteDatabase(
        path.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
  });
  tearDown(LocalDb.close);

  test('B4/B6: jede Abfahrt kennt ihre Piste, Platz und Bestzeit', () async {
    await _day('alt', DateTime(2026, 2, 3, 10), [(0, 14)]);
    final pts = await _day(
        'neu', DateTime(2026, 12, 26, 10), [(0, 12), (900, 13), (0, 15)]);
    await BookletStore.install(_resort());
    final day = analyzeSkiSession(points: pts)!;
    expect(day.runs, hasLength(3));
    Future<RunPiste> piste(int n) async {
      final p =
          await const RunSource().place('neu', day, day.runs[n]);
      return p!.pistes.single;
    }

    final a = await piste(0), b = await piste(1), c = await piste(2);
    expect([a.piste.id, b.piste.id, c.piste.id], ['links', 'rechts', 'links']);
    // Alle Zeiten zählen, auch die aus der vorigen Saison.
    expect((a.rank, a.timed.length), (3, 3));
    expect((c.rank, c.timed.length), (1, 3));
    expect(a.sec! - a.bestSec!, closeTo(1350 / 12 - 1350 / 15, 2));
    expect(c.sec, c.bestSec);
    // Nur eine Fahrt: kein Vergleich.
    expect((b.timed.length, b.bestSec), (1, null));
  });

  test('B4: teilt ein langer Halt die Abfahrt, kennen beide Teile die Piste',
      () async {
    final pts = chainRides([
      (t) => ride(_up, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
      (t) => ride([(0, 1520), (0, 800)],
          startMs: t, altTop: 1900, altEnd: 1710),
      (t) => ride([(0, 800), (0, -20)],
          startMs: t, altTop: 1710, altEnd: 1500),
      (t) => ride(_up, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
      (t) => ride([(900, 1520), (900, -20)],
          startMs: t, altTop: 1900, altEnd: 1500),
    ], DateTime(2026, 12, 26, 10).millisecondsSinceEpoch, gapSec: 16 * 60);
    await _save('neu', pts);
    await BookletStore.install(_resort());
    final day = analyzeSkiSession(points: pts)!;
    expect(day.runs, hasLength(3));
    final ids = [
      for (final r in day.runs)
        [
          for (final p
              in (await const RunSource().place('neu', day, r))!.pistes)
            p.piste.id,
        ],
    ];
    expect(ids, [['links'], ['links'], ['rechts']]);
  });

  test('B6: ausgeblendete Fahrten zählen nicht mit', () async {
    final pts =
        await _day('neu', DateTime(2026, 12, 26, 10), [(0, 12), (0, 15)]);
    final r = _resort();
    await BookletStore.install(r);
    final day = analyzeSkiSession(points: pts)!;
    await BookletStore.toggle(r, r.pistes.first,
        SkiSeason.of(DateTime(2026, 12, 26)),
        now: DateTime(2026, 12, 27));
    final p = await const RunSource().place('neu', day, day.runs.first);
    // Das Gebiet bleibt für die Karte bekannt, die Piste ist ausgeblendet.
    expect(p?.pistes ?? const [], isEmpty);
  });

  test('B4: ohne Sammelheft bleibt die Seite einfach ohne Piste', () async {
    final pts = await _day('neu', DateTime(2026, 12, 26, 10), [(0, 12)]);
    final day = analyzeSkiSession(points: pts)!;
    expect(await const RunSource().place('neu', day, day.runs.first), isNull);
  });

  testWidgets('B4: die Seite aus dem Heft rechnet wie die Zusammenfassung',
      (t) async {
    late SkiAnalysis want;
    final app = AppState.forTesting()
      ..repo = LocalRepositoryImpl(getProfileMap: () => const {});
    addTearDown(app.dispose);
    late BuildContext c;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: Builder(builder: (x) {
        c = x;
        return const SizedBox();
      }),
    ));
    await t.runAsync(() async {
      final pts = await _day('neu', DateTime(2026, 12, 26, 10), [(0, 12)]);
      want = analyzeSkiSession(points: pts)!;
      final got = (await const RunSource().day(c, 'neu'))!;
      expect(got.runs.single.maxSpeedMps, want.runs.single.maxSpeedMps);
      expect(got.runs.single.distanceM, want.runs.single.distanceM);
      expect(got.profile.length, want.profile.length);
      expect(await const RunSource().day(c, 'fehlt'), isNull);
    });
  });

  testWidgets('B7: 22 000 Punkte: öffnen und abspielen ohne Ruckeln',
      (t) async {
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    FakeBasemap();
    final long = [for (var i = 0; i < 40; i++) const Leg(20, 14, 15)];
    final day = skiDay([for (var i = 0; i < 10; i++) long]);
    expect(day.profile.length, greaterThan(20000));
    Widget app(Widget w) => MaterialApp(
          locale: const Locale('de'),
          supportedLocales: const [Locale('de')],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: w,
        );
    await t.pumpWidget(app(TaktLook(
      child: Scaffold(
        body: SingleChildScrollView(
          child: TaktSkiOverview(
              ski: day,
              route: [for (final _ in day.profile) const Offset(.5, .5)]),
        ),
      ),
    )));
    final open = Stopwatch()..start();
    await t.pumpWidget(app(TaktRunScreen(day: day, run: day.runs[4])));
    await t.pump();
    expect(open.elapsedMilliseconds, lessThan(1500));
    await t.tap(find.byKey(const ValueKey('run-play')));
    await t.pump();
    final frames = <int>[];
    for (var i = 0; i < 240; i++) {
      final w = Stopwatch()..start();
      await t.pump(const Duration(milliseconds: 16));
      frames.add(w.elapsedMicroseconds);
    }
    frames.sort();
    // Im Testlauf (ohne Optimierung) unter einem Bild bei 60 Hz.
    expect(frames[frames.length ~/ 2], lessThan(16000));
    debugPrint('Median ${frames[120]} µs, 95 % ${frames[228]} µs');
    await t.tap(find.byKey(const ValueKey('run-play')));
    await t.pump();
  });
}
