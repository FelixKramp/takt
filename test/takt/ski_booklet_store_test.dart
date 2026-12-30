// Feature 22 – Speichern, rückwirkend abgleichen, Löschen (A1, A3, A4, A8, A9).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/recent_slice.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/basemap_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/ski_controller.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/booklet_fixture.dart';

const _up = [(300.0, 0.0), (300.0, 1500.0)];

SkiResort _resort({String id = 'way/1', double x = 0, String piste = 'p1'}) {
  final line = lineOf([(x, 1500), (x, 0)]), lift = lineOf(_up);
  return SkiResort(
    id: id,
    name: 'Gebiet $id',
    box: GeoBox.of([...line, ...lift])!,
    isArea: true,
    pistes: [
      ResortPiste(
        id: piste,
        ref: '1',
        name: 'Süd',
        difficulty: PisteDifficulty.red,
        lengthM: 1500,
        lines: [line],
        paths: const [
          [0],
        ],
        timedLine: line,
      ),
    ],
    lifts: [
      ResortLift(
          id: 'l1',
          name: 'Bahn',
          liftKind: LiftKind.chair,
          lengthM: 1500,
          lines: [lift]),
    ],
    updatedMs: 1,
  );
}

Future<void> _session(String id, DateTime day,
    {String type = 'skiing',
    double speed = 12,
    double x = 0,
    String status = 'done'}) async {
  final t0 = day.millisecondsSinceEpoch;
  final pts = chainRides([
    (t) => ride(_up, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
    (t) => ride([(x, 1520), (x, -20)],
        startMs: t, speed: speed, altTop: 1900, altEnd: 1500),
  ], t0);
  await LocalDb.putSession({
    'id': id,
    'start_ts': t0 ~/ 1000,
    'end_ts': pts.last.tsMs ~/ 1000 + 1,
    'type': type,
    'status': status,
    'source': 'manual',
    'created_at': t0,
  });
  await LocalDb.appendRoutePoints(
      id, [for (final RoutePoint p in pts) p.toRow(id)]);
}

Future<List<BookletCheckin>> _checkins([String resort = 'way/1']) =>
    BookletStore.checkins(resort);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    bookletIsolates = false;
  });

  setUp(() async {
    await LocalDb.close();
    LocalDb.dbName = 'takt_ski_booklet_test.db';
    await databaseFactory.deleteDatabase(
        path.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
  });
  tearDown(LocalDb.close);

  test('A1/A3: Gebiet laden gleicht frühere Skitage rückwirkend ab', () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await _session('s2', DateTime(2026, 2, 3, 10), type: 'snowboarding');
    await _session('lauf', DateTime(2026, 12, 25, 10), type: 'running');
    await _session('offen', DateTime(2026, 12, 27, 10), status: 'active');
    await BookletStore.install(_resort());

    final c = await _checkins();
    expect(c.where((e) => e.kind == BookletKind.piste).map((e) => e.sessionId)
        .toSet(), {'s1', 's2'});
    expect(c.where((e) => e.kind == BookletKind.lift), hasLength(2));
    final p = c.firstWhere((e) => e.sessionId == 's1' && e.itemId == 'p1');
    expect(p.season.label, '2026/27');
    expect(p.maxSpeedMps, closeTo(12, .5));
    expect(p.durationMs! / 1000, closeTo(1350 / 12, 1.5));
    expect((await BookletStore.resorts()).single.name, 'Gebiet way/1');
  });

  test('A3: mehrfaches Abgleichen erzeugt keine doppelten Einträge', () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    final first = await _checkins();
    await BookletStore.matchAll();
    await BookletStore.matchSession('s1');
    await Future.wait([
      BookletStore.matchSession('s1'),
      BookletStore.matchAll(),
    ]);
    expect(await _checkins(), hasLength(first.length));
  });

  test('A3: neue Session nach dem Laden wird einzeln abgeglichen', () async {
    await BookletStore.install(_resort());
    expect(await _checkins(), isEmpty);
    await _session('s1', DateTime(2026, 12, 26, 10));
    final rev = BookletStore.revision.value;
    await BookletStore.matchSession('s1');
    expect(await _checkins(), hasLength(2));
    expect(BookletStore.revision.value, greaterThan(rev));
  });

  test('A4: Handkorrekturen bleiben über Abgleich und Update erhalten',
      () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    final r = _resort();
    await BookletStore.install(r);
    const s = SkiSeason(2026);
    await BookletStore.setOverride(r.id, r.pistes.single, s,
        OverrideState.dismissed,
        now: DateTime(2026, 12, 26, 20));
    await BookletStore.matchAll();
    await BookletStore.install(r);
    var p = await BookletStore.progress(r, season: s);
    expect(p.of(r.pistes.single).done, isFalse);
    expect(p.of(r.pistes.single).hiddenRides, 1);
    expect(p.of(r.lifts.single).done, isTrue);

    await BookletStore.setOverride(r.id, r.pistes.single, s, null);
    p = await BookletStore.progress(r, season: s);
    expect(p.of(r.pistes.single).done, isTrue);
  });

  test('A4: ein Tipp auf den Haken macht das Naheliegende', () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await _session('alt', DateTime(2026, 2, 3, 10));
    final r = _resort(), p = r.pistes.single;
    await BookletStore.install(r);
    const s26 = SkiSeason(2026), s25 = SkiSeason(2025), s24 = SkiSeason(2024);
    Future<ItemProgress> at(SkiSeason? s) async =>
        (await BookletStore.progress(r, season: s)).of(p);
    final now = DateTime(2026, 12, 28);

    // Erkannt → ausgeblendet, nur in dieser Saison → wieder da.
    await BookletStore.toggle(r, p, s26, now: now);
    expect((await at(s26)).done, isFalse);
    expect((await at(s25)).done, isTrue);
    await BookletStore.toggle(r, p, s26, now: now);
    expect((await at(s26)).rides, hasLength(1));

    // Offen → von Hand, ohne erfundene Werte → wieder offen.
    await BookletStore.toggle(r, p, s24, now: now);
    final m = await at(s24);
    expect((m.done, m.manual), (true, true));
    expect(m.rides, isEmpty);
    expect((m.bestSpeedMps, m.best), (null, null));
    await BookletStore.toggle(r, p, s24, now: now);
    expect((await at(s24)).done, isFalse);

    // „Alle Zeiten" blendet überall aus und holt überall zurück.
    await BookletStore.toggle(r, p, null, now: now);
    expect((await at(null)).done, isFalse);
    expect((await at(null)).hiddenRides, 2);
    await BookletStore.toggle(r, p, null, now: now);
    expect((await at(null)).rides, hasLength(2));
    expect(await BookletStore.overrides(r.id), isEmpty);
  });

  test('A3: Sportart nachträglich geändert → Treffer zählen sofort nicht mehr',
      () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    expect(await _checkins(), isNotEmpty);
    await LocalDb.setSessionType('s1', 'running');
    expect(await _checkins(), isEmpty, reason: 'ohne neuen Abgleich');
    expect(await BookletStore.sessionDay('s1'), isEmpty);
    // Zurück auf Snowboard: alles wieder da.
    await LocalDb.setSessionType('s1', 'snowboarding');
    expect(await _checkins(), hasLength(2));
    await LocalDb.setSessionType('s1', 'running');
    await BookletStore.matchAll();
    await LocalDb.setSessionType('s1', 'skiing');
    expect(await _checkins(), isEmpty, reason: 'der Abgleich räumt auf');
  });

  test('A4: „Alle Zeiten“ aus und wieder an behält Handhaken jeder Saison',
      () async {
    final r = _resort(), p = r.pistes.single;
    await BookletStore.install(r);
    final now = DateTime(2026, 12, 28);
    const old = [SkiSeason(2023), SkiSeason(2024)];
    for (final s in old) {
      await BookletStore.toggle(r, p, s, now: now);
    }
    Future<ItemProgress> at(SkiSeason? s) async =>
        (await BookletStore.progress(r, season: s)).of(p);
    await BookletStore.toggle(r, p, null, now: now);
    expect((await at(null)).done, isFalse);
    expect((await at(null)).hiddenRides, 0);
    await BookletStore.toggle(r, p, null, now: now);
    for (final s in old) {
      expect((await at(s)).manual, isTrue, reason: s.label);
    }
    expect((await at(const SkiSeason(2026))).done, isFalse);
  });

  test('A4: ein über „Alle Zeiten“ entfernter Handhaken blendet nichts aus',
      () async {
    final r = _resort(), p = r.pistes.single;
    await BookletStore.install(r);
    const s26 = SkiSeason(2026);
    // Vormittags gefahren, mittags von Hand abgehakt und wieder entfernt, erst
    // danach wird der Skitag beendet.
    final noon = DateTime(2026, 12, 26, 13);
    await BookletStore.toggle(r, p, s26, now: noon);
    await BookletStore.toggle(r, p, null, now: noon);
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.matchSession('s1');
    final at = (await BookletStore.progress(r, season: s26)).of(p);
    expect((at.rides.length, at.hiddenRides), (1, 0));
  });

  test('A4: „Alle Zeiten“ hakt sonst in der aktuellen Saison ab', () async {
    final r = _resort(), p = r.pistes.single;
    await BookletStore.install(r);
    const s24 = SkiSeason(2024), s26 = SkiSeason(2026);
    // Vor Wochen entfernt: Das ist kein Rückgängig mehr.
    await BookletStore.toggle(r, p, s24, now: DateTime(2026, 11, 1));
    await BookletStore.toggle(r, p, null, now: DateTime(2026, 11, 1));
    await BookletStore.toggle(r, p, null, now: DateTime(2026, 12, 28));
    Future<bool> done(SkiSeason s) async =>
        (await BookletStore.progress(r, season: s)).of(p).done;
    expect((await done(s24), await done(s26)), (false, true));
  });

  test('A3: Abgleich läuft auch im Hintergrund-Isolate', () async {
    bookletIsolates = true;
    addTearDown(() => bookletIsolates = false);
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    expect(await _checkins(), hasLength(2));
    expect(await BookletStore.sessionDay('s1'), hasLength(1));
  });

  test('A9: geänderter Pistenverlauf rechnet Zeiten neu und räumt auf',
      () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    final before =
        (await _checkins()).firstWhere((e) => e.itemId == 'p1').durationMs!;
    // Update: die Messstrecke ist jetzt nur noch halb so lang.
    final half = lineOf([(0, 1500), (0, 750)]);
    final base = _resort();
    await BookletStore.install(SkiResort(
      id: base.id,
      name: base.name,
      box: base.box,
      isArea: true,
      pistes: [
        ResortPiste(
          id: 'p1',
          ref: '1',
          name: 'Süd',
          difficulty: PisteDifficulty.red,
          lengthM: 750,
          lines: [half],
          paths: const [
            [0],
          ],
          timedLine: half,
        ),
      ],
      lifts: const [],
      updatedMs: 2,
    ));
    final c = await _checkins();
    expect(c, hasLength(1), reason: 'der Lift ist aus der Karte verschwunden');
    expect(c.single.durationMs!, closeTo(before / 2, 2000));
  });

  test('A3: gelöschte Session und gelöschtes Gebiet nehmen ihre Treffer mit',
      () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await _session('s2', DateTime(2026, 12, 27, 10));
    await BookletStore.install(_resort());
    await BookletStore.install(_resort(id: 'way/2', piste: 'p9'));
    await LocalDb.deleteSession('s1');
    expect((await _checkins()).map((e) => e.sessionId).toSet(), {'s2'});
    await BookletStore.matchSession('s1');
    expect((await _checkins()).map((e) => e.sessionId).toSet(), {'s2'});

    await BookletStore.setOverride('way/1', _resort().pistes.single,
        const SkiSeason(2026), OverrideState.checked);
    await BookletStore.remove('way/1');
    expect(await _checkins(), isEmpty);
    expect(await BookletStore.overrides('way/1'), isEmpty);
    expect((await BookletStore.resorts()).single.id, 'way/2');
    expect(await _checkins('way/2'), isNotEmpty);

    await LocalDb.deleteDays({'2026-12-27'});
    expect(await _checkins('way/2'), isEmpty);
  });

  test('B1: ein entferntes Gebiet nimmt sein Kartenbild mit', () async {
    final dir = Directory.systemTemp.createTempSync('takt_karte_heft');
    BasemapStore.instance = BasemapStore(root: () async => dir);
    addTearDown(() {
      BasemapStore.instance = BasemapStore();
      dir.deleteSync(recursive: true);
    });
    for (final f in ['way_1', 'way_2']) {
      File('${dir.path}/$f/12_2200_1436.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
    }
    await BookletStore.install(_resort());
    await BookletStore.remove('way/1');
    expect([for (final f in dir.listSync()) path.basename(f.path)], ['way_2']);
  });

  test('A8: alles löschen leert auch das Sammelheft', () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    await LocalDb.wipeAll();
    expect(await BookletStore.resorts(), isEmpty);
    expect(await _checkins(), isEmpty);
  });

  test('A8: Backup und Wiederherstellung nehmen das Sammelheft mit', () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    final r = _resort();
    await BookletStore.install(r);
    await BookletStore.setOverride(r.id, r.pistes.single, const SkiSeason(2025),
        OverrideState.checked);
    final file = path.join(await databaseFactory.getDatabasesPath(),
        'takt_ski_booklet_backup.db');
    await databaseFactory.deleteDatabase(file);
    await (await LocalDb.instance).execute('VACUUM INTO ?', [file]);
    await LocalDb.wipeAll();
    await LocalDb.importFromDbFile(file);
    expect((await BookletStore.resorts()).single.id, r.id);
    expect(await _checkins(), hasLength(2));
    expect((await BookletStore.overrides(r.id)).single.state,
        OverrideState.checked);
  });

  test('A9: nach einem Backup gehören alle Zeiten zur selben Messstrecke',
      () async {
    await _session('s1', DateTime(2026, 12, 26, 10));
    await BookletStore.install(_resort());
    final file = path.join(await databaseFactory.getDatabasesPath(),
        'takt_ski_booklet_backup2.db');
    await databaseFactory.deleteDatabase(file);
    await (await LocalDb.instance).execute('VACUUM INTO ?', [file]);
    await LocalDb.wipeAll();
    // Neuerer Kartenstand: nur noch die halbe Piste, dazu ein neuer Skitag.
    final half = lineOf([(0, 1500), (0, 750)]);
    final b = _resort();
    await BookletStore.install(SkiResort(
      id: b.id,
      name: b.name,
      box: b.box,
      isArea: true,
      pistes: [
        ResortPiste(
          id: 'p1',
          ref: '1',
          name: 'Süd',
          difficulty: PisteDifficulty.red,
          lengthM: 750,
          lines: [half],
          paths: const [
            [0],
          ],
          timedLine: half,
        ),
      ],
      lifts: const [],
      updatedMs: 2,
    ));
    await _session('s2', DateTime(2026, 12, 27, 10));
    await BookletStore.matchSession('s2');
    await LocalDb.importFromDbFile(file);
    await BookletStore.matchAll();
    final c = await _checkins();
    expect(c.map((e) => e.sessionId).toSet(), {'s1', 's2'});
    for (final e in c) {
      expect(e.durationMs! / 1000, closeTo(675 / 12, 1.5), reason: e.sessionId);
    }
  });

  test('A9: Einspielen eines Backups stößt den Abgleich an', () {
    final src = File('lib/state/app_state.dart').readAsStringSync();
    final at = src.indexOf('Future<int> importEdgeBackup(');
    final body = src.substring(at, src.indexOf('return counts', at));
    expect(body.indexOf('BookletStore.matchAll('),
        greaterThan(body.indexOf('LocalDb.importFromDbFile(')));
  });

  test('A8: ein Fehlerbericht enthält nichts aus dem Sammelheft', () {
    for (final table in const [
      'takt_ski_resorts',
      'takt_ski_checkins',
      'takt_ski_booklet_overrides',
    ]) {
      expect(kSliceTables[table]!.$1, SliceKeep.none, reason: table);
    }
  });

  test('A1: Ort des letzten Skitags für die Suche in der Nähe', () async {
    expect(await BookletStore.lastSkiPlace(), isNull);
    await _session('alt', DateTime(2026, 2, 3, 10));
    await _session('neu', DateTime(2026, 12, 26, 10), x: 40);
    final p = (await BookletStore.lastSkiPlace())!;
    expect(geoDist(p, at(300, 0)), lessThan(30));
  });

  test('A7: Beitrag eines Skitags je Gebiet', () async {
    await _session('s1', DateTime(2026, 12, 26, 10), speed: 10);
    await _session('s2', DateTime(2026, 12, 27, 10), speed: 14);
    await BookletStore.install(_resort());
    final day = await BookletStore.sessionDay('s2');
    expect(day.single.resort.id, 'way/1');
    final piste =
        day.single.entries.firstWhere((e) => e.item.kind == BookletKind.piste);
    expect(piste.isNew, isFalse);
    expect(piste.newBest!.durationSec, closeTo(1350 / 14, 2));
    expect(await BookletStore.sessionDay('unbekannt'), isEmpty);
  });

  test('A9: Pausen stehen in der Ski-Telemetrie und verhindern die Zeit',
      () async {
    final ctrl = TaktSkiController(
        sensorStreamFactory: () => const Stream.empty())
      ..start();
    ctrl.setPaused(true);
    ctrl.setPaused(false);
    ctrl.setPaused(true);
    final data = await ctrl.stop();
    ctrl.dispose();
    expect(data.pausesMs, hasLength(2));
    expect(data.isEmpty, isFalse, reason: 'sonst würde sie nicht gespeichert');
    expect(SkiTelemetryData.decode(data.encode())!.pausesMs, data.pausesMs);

    await _session('s1', DateTime(2026, 12, 26, 10));
    final rows = await LocalDb.routePoints('s1');
    final mid = (rows[rows.length - 60]['ts_ms'] as num).toInt();
    await LocalDb.saveSkiTelemetry(
        's1', SkiTelemetryData(pausesMs: [(mid, mid + 5000)]).encode());
    await BookletStore.install(_resort());
    final p = (await _checkins()).firstWhere((e) => e.itemId == 'p1');
    expect(p.durationMs, isNull);
    expect(p.maxSpeedMps, isNotNull);
  });
}
