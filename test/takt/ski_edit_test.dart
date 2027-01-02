// Feature 25, B2 – Einen Skitag nachträglich korrigieren.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/edit/ski_edits.dart';
import 'package:openstrap_edge/takt/ski/edit/ski_result.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';

import '../support/app_state_workout_harness.dart';
import 'support/booklet_fixture.dart' as fix;
import 'support/ski_day.dart';

const _db = 'takt_ski_edit.db';

SkiAnalysis _ana(List<RoutePoint> pts, [List<SkiEdit> edits = const []]) {
  final extras = const SkiTelemetryData().withEdits(edits);
  return analyzeSkiSession(
      points: keptPoints(pts, extras), telemetry: extras)!;
}

List<SkiSegment> _of(SkiAnalysis a, SkiSegmentKind k) =>
    [for (final s in a.segments) if (s.kind == k) s];

SkiEdit _as(SkiSegment s, SkiSegmentKind k) =>
    SkiEdit(s.startTsMs, s.endTsMs, k);

/// Lift, Abfahrt mit einem Gegenhang, der wie ein Lift aussieht, Abfahrt.
Day _bump() => Day()
  ..lift(240)
  ..stand(30)
  ..run(90)
  ..lift(40)
  ..run(90);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Auswertung', () {
    test('B2: ein falsch erkannter Lift wird zur Abfahrt', () {
      final pts = _bump().pts, raw = _ana(pts);
      expect((raw.liftCount, raw.runCount), (2, 2));
      final wrong = _of(raw, SkiSegmentKind.lift).last;

      final a = _ana(pts, [_as(wrong, SkiSegmentKind.downhill)]);
      expect((a.liftCount, a.runCount), (1, 1));
      expect(a.runs.single.startTsMs, raw.runs.first.startTsMs);
      expect(a.runs.single.endTsMs, raw.runs.last.endTsMs);
      expect(a.liftSec, lessThan(raw.liftSec));
    });

    test('B2: … oder zur Pause, dann bleiben es zwei Abfahrten', () {
      final pts = _bump().pts, raw = _ana(pts);
      final wrong = _of(raw, SkiSegmentKind.lift).last;
      final a = _ana(pts, [_as(wrong, SkiSegmentKind.pause)]);
      expect((a.liftCount, a.runCount), (1, 2));
      expect(a.totalVerticalDropM, closeTo(raw.totalVerticalDropM!, 3));
    });

    test('B2: was keine Regel erkennt, zählt von Hand trotzdem', () {
      // 10 m Höhe sind zu wenig für eine Abfahrt.
      final day = Day()
        ..lift(240)
        ..stand(200)
        ..run(20, kmh: 15, grade: .1);
      final raw = _ana(day.pts);
      expect(raw.runCount, 0);
      final last = raw.segments.last;
      final a = _ana(day.pts, [_as(last, SkiSegmentKind.downhill)]);
      expect(a.runCount, 1);
      expect(a.runs.single.verticalDropM, greaterThan(3));
    });

    test('B2: ein ergänztes Stück Lift gehört zum Lift daneben', () {
      // Dazwischen kriecht er so langsam, dass es wie Umsteigen aussieht.
      final day = Day()
        ..lift(200)
        ..ride(List.filled(60, 3.0), grade: 0)
        ..lift(200)
        ..run(60);
      final raw = _ana(day.pts);
      final lifts = _of(raw, SkiSegmentKind.lift);
      expect(lifts.length, 2);
      final a = _ana(day.pts, [
        SkiEdit(lifts.first.endTsMs + 1, lifts.last.startTsMs - 1,
            SkiSegmentKind.lift),
      ]);
      expect((a.liftCount, a.runCount), (1, 1));
      expect(a.segments.first.startTsMs, lifts.first.startTsMs);
      expect(a.segments.first.endTsMs, lifts.last.endTsMs);
    });

    test('B2: nur ein Teil eines Abschnitts lässt sich umstellen', () {
      final day = Day()
        ..lift(240)
        ..run(120);
      final run = _ana(day.pts).runs.single;
      final mid = run.startTsMs + 60000;
      final a = _ana(day.pts, [SkiEdit(mid, run.endTsMs, SkiSegmentKind.pause)]);
      expect(a.runCount, 1);
      expect(a.runs.single.endTsMs, mid - 1000);
      expect(a.pauseSec, greaterThanOrEqualTo(59));
    });

    test('B2: die letzte Korrektur gewinnt', () {
      final pts = _bump().pts;
      final wrong = _of(_ana(pts), SkiSegmentKind.lift).last;
      final a = _ana(pts, [
        _as(wrong, SkiSegmentKind.downhill),
        _as(wrong, SkiSegmentKind.lift),
      ]);
      expect((a.liftCount, a.runCount), (2, 2));
    });

    test('B2: gelöschte Heimfahrt zählt nirgends mehr', () {
      Day ski() => Day()
        ..lift(240)
        ..stand(30)
        ..run(120)
        ..stand(300);
      final want = _ana(ski().pts);
      final day = ski();
      final car = day.ts;
      day.ride(List.filled(900, 90.0), grade: .03);
      final raw = _ana(day.pts);
      expect(raw.maxSpeedMps! * 3.6, greaterThan(85));

      final a = _ana(day.pts, [SkiEdit.delete(car + 1000, day.ts)]);
      expect(a.maxSpeedMps, want.maxSpeedMps);
      expect(a.totalDistanceM, want.totalDistanceM);
      expect(a.totalVerticalDropM, want.totalVerticalDropM);
      expect(a.profile.length, want.profile.length);
      expect(a.pauseSec, want.pauseSec);
    });

    test('B2: was vor und nach einer gelöschten Zeit liegt, verbindet nichts',
        () {
      final day = Day()
        ..lift(240)
        ..run(90);
      final from = day.ts + 1000;
      // Mit dem Auto ins nächste Gebiet, 400 m tiefer.
      day.ride(List.filled(600, 80.0), grade: .03);
      final to = day.ts;
      day
        ..lift(240)
        ..run(90);
      final a = _ana(day.pts, [SkiEdit.delete(from, to)]);
      final one = _ana((Day()
            ..lift(240)
            ..run(90))
          .pts);
      expect((a.liftCount, a.runCount), (2, 2));
      expect(a.totalDistanceM, closeTo(2 * one.totalDistanceM, 15));
      expect(a.totalVerticalDropM, closeTo(2 * one.totalVerticalDropM!, 5));
      expect(a.totalAscentM, closeTo(2 * one.totalAscentM!, 5));
      expect(a.maxSpeedMps, closeTo(one.maxSpeedMps!, .3));
      expect(a.totalClassifiedSec, closeTo(2 * one.totalClassifiedSec, 4));
    });

    test('B2: Schwünge und Sprünge aus gelöschter Zeit zählen nicht', () {
      const t = SkiTelemetryData(hasGyro: true, turns: [
        SkiTurn(
            tsMs: 1000,
            direction: SkiTurnDirection.left,
            durationSec: 1,
            peakYawRadS: 1),
        SkiTurn(
            tsMs: 5000,
            direction: SkiTurnDirection.left,
            durationSec: 1,
            peakYawRadS: 1),
      ], jumps: [
        SkiJump(tsMs: 5000, airtimeSec: 1, landingG: 2),
      ]);
      final e = t.withEdits(const [SkiEdit.delete(4000, 6000)]);
      expect(e.turns.single.tsMs, 1000);
      expect(e.jumps, isEmpty);
      expect(e.encode(), isNot(contains('deleted')));
    });

    test('B2: Speicherform überlebt den Weg hin und zurück', () {
      const edits = [
        SkiEdit(1, 2, SkiSegmentKind.lift),
        SkiEdit.delete(3, 4),
      ];
      final back = SkiEdit.decode(SkiEdit.encode(edits));
      expect([for (final e in back) (e.fromMs, e.toMs, e.kind)],
          [(1, 2, SkiSegmentKind.lift), (3, 4, null)]);
      expect(SkiEdit.decode('kaputt'), isEmpty);
      expect(SkiEdit.decode('[[5,1,"lift"],[1,2,"fliegen"]]'), isEmpty);
    });
  });

  test('B2: Dauer, Beginn und Puls folgen den gelöschten Zeiten', () {
    final day = Day()
      ..lift(300)
      ..run(300);
    final t0 = day.pts.first.tsMs;
    final start = DateTime.fromMillisecondsSinceEpoch(t0);
    final route = WorkoutRoute(
      sessionId: 's',
      points: day.pts,
      hr: [
        for (var i = 0; i < 600; i++)
          HrSample(tsMs: t0 + i * 1000, hr: i < 300 ? 100 : 160),
      ],
      distanceMeters: 1,
      movingSec: 1,
      splitsKm: const [],
      splitsMi: const [],
    );
    final r = ActivityResult(
      activityByName('skiing')!,
      start: start,
      duration: const Duration(minutes: 10),
      avgHr: 130,
      maxHr: 160,
      strain: 9,
      calories: 300,
      hr: [for (var i = 0; i < 10; i++) i < 5 ? 100.0 : 160.0],
      zoneMinutes: const [5, 0, 5, 0, 0],
      zoneLowerBpm: const [90, 110, 150, 170, 190],
    );
    SkiTelemetryData cut(int from, int to) => const SkiTelemetryData()
        .withEdits([SkiEdit.delete(t0 + from * 1000, t0 + to * 1000)]);

    final (tail, kept) = trimSkiResult(r, route, cut(300, 9999));
    expect(kept.points.last.tsMs, lessThan(t0 + 300000));
    expect(tail.start, start);
    expect(tail.duration.inSeconds, closeTo(299, 2));
    expect((tail.avgHr, tail.maxHr), (100, 100));
    expect(tail.hr, everyElement(100.0));
    expect(tail.zoneMinutes, [5, 0, 0, 0, 0]);
    expect((tail.strain, tail.calories), (9, 300));

    final (head, _) = trimSkiResult(r, route, cut(0, 299));
    expect(head.start.difference(start).inSeconds, closeTo(300, 2));
    expect(head.avgHr, 160);
    expect(head.hr.whereType<double>(), everyElement(160.0));
    expect(head.hrFrom!.isBefore(head.start.add(const Duration(minutes: 1))),
        isTrue);

    final (mid, _) = trimSkiResult(r, route, cut(120, 239));
    expect(mid.start, start);
    expect(mid.duration.inSeconds, closeTo(480, 3));
    expect(mid.hr.where((v) => v == null).length, 2);
    // Idempotent: ein zweiter Aufruf auf bereits gekürzter Dauer zieht nicht
    // noch einmal ab.
    final (midAgain, _) = trimSkiResult(mid, route, cut(120, 239));
    expect(midAgain.duration.inSeconds, closeTo(480, 3));
    expect(midAgain.hr.length, mid.hr.length);

    final (same, whole) = trimSkiResult(r, route, null);
    expect((identical(same, r), identical(whole, route)), (true, true));

    // M5: Liegt im behaltenen Teil gar kein Puls, müssen alte Werte weg.
    final hrOnlyEnd = WorkoutRoute(
      sessionId: 's',
      points: day.pts,
      hr: [
        for (var i = 300; i < 600; i++)
          HrSample(tsMs: t0 + i * 1000, hr: 165),
      ],
      distanceMeters: 1,
      movingSec: 1,
      splitsKm: const [],
      splitsMi: const [],
    );
    final rEnd = ActivityResult(
      activityByName('skiing')!,
      start: start,
      duration: const Duration(minutes: 10),
      avgHr: 165,
      maxHr: 175,
      hr: [for (var i = 0; i < 10; i++) i < 5 ? null : 165.0],
      hrFrom: start.add(const Duration(minutes: 5)),
      zoneMinutes: const [0, 0, 0, 5, 0],
      zoneLowerBpm: const [90, 110, 150, 160, 190],
    );
    final (noHr, _) = trimSkiResult(rEnd, hrOnlyEnd, cut(300, 9999));
    expect(noHr.avgHr, isNull);
    expect(noHr.maxHr, isNull);
    expect(noHr.hrFrom, isNull);
    expect(noHr.zoneMinutes, isEmpty);
  });

  group('Datenbank', () {
    setUp(() async {
      bookletIsolates = false;
      await workoutDbSetUp(_db);
    });
    tearDown(() => workoutDbTearDown(_db));

    const up = [(300.0, 0.0), (300.0, 1500.0)];
    final t0 = DateTime(2026, 12, 26, 10).millisecondsSinceEpoch;

    Future<List<RoutePoint>> store() async {
      final pts = fix.chainRides([
        (t) => fix.ride(up, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
        (t) => fix.ride([(0, 1520), (0, -20)],
            startMs: t, speed: 12, altTop: 1900, altEnd: 1500),
      ], t0);
      await LocalDb.putSession({
        'id': 's1',
        'start_ts': t0 ~/ 1000,
        'end_ts': pts.last.tsMs ~/ 1000 + 1,
        'type': 'skiing',
        'status': 'done',
        'source': 'manual',
        'created_at': t0,
      });
      await LocalDb.appendRoutePoints('s1', [for (final p in pts) p.toRow('s1')]);
      final line = fix.lineOf([(0, 1500), (0, 0)]), lift = fix.lineOf(up);
      await BookletStore.install(SkiResort(
        id: 'way/1',
        name: 'Gebiet',
        box: GeoBox.of([...line, ...lift])!,
        isArea: true,
        pistes: [
          ResortPiste(
            id: 'p1',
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
      ));
      return pts;
    }

    Future<Set<String>> ticks() async =>
        {for (final c in await BookletStore.checkins('way/1')) c.itemId};

    Future<int> rows(String table) async =>
        (await (await LocalDb.instance).query(table)).length;

    test('B2: Löschen räumt das Sammelheft auf, das Original bleibt', () async {
      final pts = await store();
      expect(await ticks(), {'p1', 'l1'});
      final run = _ana(pts).runs.single;
      await (await LocalDb.instance).insert('takt_ski_day_stats',
          {'session_id': 's1', 'payload_json': '{}', 'updated_ts': 1});

      await SkiEditStore.save(
          's1', [SkiEdit.delete(run.startTsMs, run.endTsMs + 60000)]);
      expect(await ticks(), {'l1'});
      expect(await rows('takt_ski_day_stats'), 0);
      expect((await LocalDb.routePoints('s1')).length, pts.length);
      expect((await SkiEditStore.load('s1')).single.deletes, isTrue);

      await SkiEditStore.save('s1', const []);
      expect(await ticks(), {'p1', 'l1'});
      expect(await rows('takt_ski_edits'), 0);
    });

    test('B2: eine umgestellte Abfahrt ist im Sammelheft keine mehr', () async {
      final pts = await store();
      final raw = _ana(pts);
      await SkiEditStore.save(
          's1', [_as(_of(raw, SkiSegmentKind.downhill).single, SkiSegmentKind.pause)]);
      expect(await ticks(), {'l1'});
      await SkiEditStore.save(
          's1', [_as(_of(raw, SkiSegmentKind.lift).single, SkiSegmentKind.pause)]);
      expect(await ticks(), {'p1'});
    });

    test('B2: mit dem Training gehen auch seine Korrekturen', () async {
      await store();
      await SkiEditStore.save('s1', [SkiEdit.delete(t0, t0 + 5000)]);
      expect(await rows('takt_ski_edits'), 1);
      await LocalDb.deleteSession('s1');
      expect(await rows('takt_ski_edits'), 0);
    });

    test('B2: von Hand umgestellte Abfahrt (trotz Höhensprung) und flache '
        'Gondel liefern Haken im Sammelheft', () async {
      // K1a: 60-m-GPS-Höhensprung mitten auf der Piste zerreißt sie in zwei
      // Legs. Nach Umstellen auf „Abfahrt" muss die Piste abgehakt sein.
      await store();
      final pts = fix.ride([(0, 1520), (0, -20)],
          startMs: t0, speed: 12, altTop: 1900, altEnd: 1500);
      final mid = pts.length ~/ 2;
      final jump = [
        for (var i = 0; i < pts.length; i++)
          RoutePoint(
            seq: i,
            tsMs: pts[i].tsMs,
            lat: pts[i].lat,
            lng: pts[i].lng,
            alt: i >= mid && i < mid + 25 ? pts[i].alt! + 80 : pts[i].alt,
            accuracy: pts[i].accuracy,
            speed: pts[i].speed,
          ),
      ];
      await LocalDb.putSession({
        'id': 'k1a',
        'start_ts': t0 ~/ 1000,
        'end_ts': jump.last.tsMs ~/ 1000 + 1,
        'type': 'skiing',
        'status': 'done',
        'source': 'manual',
        'created_at': t0,
      });
      await LocalDb.appendRoutePoints(
          'k1a', [for (final p in jump) p.toRow('k1a')]);
      await LocalDb.deleteSession('s1');
      await BookletStore.matchSession('k1a');
      expect(await ticks(), isEmpty);

      await SkiEditStore.save(
          'k1a', [SkiEdit(jump.first.tsMs, jump.last.tsMs, SkiSegmentKind.downhill)]);
      expect(await ticks(), contains('p1'));

      // K1b: Flache/leicht fallende Verbindungsgondel auf „Lift" gestellt
      // liefert im Sammelheft den Lift-Haken.
      final flatLift = fix.ride(up,
          startMs: t0 + 3600000, speed: 8, altTop: 1700, altEnd: 1690);
      await LocalDb.putSession({
        'id': 'k1b',
        'start_ts': flatLift.first.tsMs ~/ 1000,
        'end_ts': flatLift.last.tsMs ~/ 1000 + 1,
        'type': 'skiing',
        'status': 'done',
        'source': 'manual',
        'created_at': t0,
      });
      await LocalDb.appendRoutePoints(
          'k1b', [for (final p in flatLift) p.toRow('k1b')]);
      await SkiEditStore.save('k1b', [
        SkiEdit(flatLift.first.tsMs, flatLift.last.tsMs, SkiSegmentKind.lift),
      ]);
      expect(await ticks(), contains('l1'));
    });

    test('B2: Umstellen einer flachen Gondel oder zweiten Abfahrt löscht '
        'keine benachbarten Haken im Sammelheft', () async {
      // N2: (1) Bergfahrt-Lift l1 + flache Verbindungsgondel l2 (per B2 auf Lift)
      // → beide Lifte bleiben abgehakt.
      // (2) Piste p1 + 20-min-Hüttenpause + Piste p2 mit Höhensprung (per B2 auf
      // Abfahrt) → beide Pisten bleiben abgehakt.
      const l1Line = [(300.0, 0.0), (300.0, 1000.0)];
      const l2Line = [(300.0, 1000.0), (1300.0, 1000.0)];
      const p1Line = [(0.0, 2000.0), (0.0, 1000.0)];
      const p2Line = [(0.0, 1000.0), (0.0, 0.0)];
      final gL1 = fix.lineOf(l1Line), gL2 = fix.lineOf(l2Line);
      final gP1 = fix.lineOf(p1Line), gP2 = fix.lineOf(p2Line);
      await BookletStore.install(SkiResort(
        id: 'way/n2',
        name: 'N2',
        box: GeoBox.of([...gL1, ...gL2, ...gP1, ...gP2])!,
        isArea: true,
        pistes: [
          for (final (id, line) in [('p1', gP1), ('p2', gP2)])
            ResortPiste(
              id: id,
              ref: id,
              name: id,
              difficulty: PisteDifficulty.red,
              lengthM: 1000,
              lines: [line],
              paths: const [
                [0],
              ],
              timedLine: line,
            ),
        ],
        lifts: [
          for (final (id, line) in [('l1', gL1), ('l2', gL2)])
            ResortLift(
              id: id,
              name: id,
              liftKind: LiftKind.gondola,
              lengthM: 1000,
              lines: [line],
            ),
        ],
        updatedMs: 1,
      ));

      // Fall 1: Bergfahrt l1 (1000→1500 m) + 2 min Umsteigen + flache Gondel l2
      final liftPts = fix.chainRides([
        (t) => fix.ride(l1Line, startMs: t, speed: 5, altTop: 1000, altEnd: 1500),
        (t) => fix.ride([(300, 1000), (305, 1000)],
            startMs: t + 120000, speed: 1, altTop: 1500, altEnd: 1500),
        (t) => fix.ride(l2Line, startMs: t, speed: 8, altTop: 1500, altEnd: 1495),
      ], t0);
      final l2Start = liftPts.last.tsMs - (1000 / 8 * 1000).round();
      await LocalDb.putSession({
        'id': 'n2-lift',
        'start_ts': liftPts.first.tsMs ~/ 1000,
        'end_ts': liftPts.last.tsMs ~/ 1000 + 1,
        'type': 'skiing',
        'status': 'done',
        'source': 'manual',
        'created_at': t0,
      });
      await LocalDb.appendRoutePoints(
          'n2-lift', [for (final p in liftPts) p.toRow('n2-lift')]);
      await BookletStore.matchSession('n2-lift');
      Future<Set<String>> got() async =>
          {for (final c in await BookletStore.checkins('way/n2')) c.itemId};
      expect(await got(), {'l1'});
      await SkiEditStore.save(
          'n2-lift', [SkiEdit(l2Start, liftPts.last.tsMs, SkiSegmentKind.lift)]);
      expect(await got(), {'l1', 'l2'});

      // Fall 2: Piste p1 (2000→1500 m) + 20 min Hüttenpause + Piste p2 mit
      // 80-m-Höhensprung (1500→1000 m), p2 auf „Abfahrt" umgestellt.
      final p1Pts = fix.ride(p1Line,
          startMs: t0 + 7200000, speed: 12, altTop: 2000, altEnd: 1500);
      final p2Raw = fix.ride(p2Line,
          startMs: p1Pts.last.tsMs + 20 * 60000,
          speed: 12,
          altTop: 1500,
          altEnd: 1000);
      final mid = p2Raw.length ~/ 2;
      final p2Pts = [
        for (var i = 0; i < p2Raw.length; i++)
          RoutePoint(
            seq: p1Pts.length + i,
            tsMs: p2Raw[i].tsMs,
            lat: p2Raw[i].lat,
            lng: p2Raw[i].lng,
            alt: i >= mid && i < mid + 25 ? p2Raw[i].alt! + 80 : p2Raw[i].alt,
            accuracy: p2Raw[i].accuracy,
            speed: p2Raw[i].speed,
          ),
      ];
      final runPts = [...p1Pts, ...p2Pts];
      await LocalDb.putSession({
        'id': 'n2-piste',
        'start_ts': runPts.first.tsMs ~/ 1000,
        'end_ts': runPts.last.tsMs ~/ 1000 + 1,
        'type': 'skiing',
        'status': 'done',
        'source': 'manual',
        'created_at': t0,
      });
      await LocalDb.appendRoutePoints(
          'n2-piste', [for (final p in runPts) p.toRow('n2-piste')]);
      await BookletStore.matchSession('n2-piste');
      expect(await got(), contains('p1'));
      await SkiEditStore.save('n2-piste', [
        SkiEdit(p2Pts.first.tsMs, p2Pts.last.tsMs, SkiSegmentKind.downhill),
      ]);
      expect(await got(), containsAll(['p1', 'p2']));
    });

    test('B2: gekürzte Dauer gilt auch in Heute und Verlauf, Original bleibt',
        () async {
      // K4: Nach Löschen der Abfahrt zeigt die Trainingsliste die gekürzte
      // Dauer; Wiederherstellen bringt die Originaldauer zurück.
      final pts = await store();
      final origMin = (pts.last.tsMs - pts.first.tsMs) ~/ 60000;
      await (await LocalDb.instance).update(
          'sessions', {'duration_min': origMin},
          where: 'id = ?', whereArgs: ['s1']);
      final run = _ana(pts).runs.single;
      await SkiEditStore.save(
          's1', [SkiEdit.delete(run.startTsMs, run.endTsMs + 60000)]);

      final repo = LocalRepositoryImpl(getProfileMap: () => const {});
      final list = await repo.sessionsBetween(
          t0 ~/ 1000 - 60, pts.last.tsMs ~/ 1000 + 60);
      final w = list.singleWhere((e) => e['id'] == 's1');
      expect(w['duration_min'], lessThan(origMin));
      final month = (await repo.getWorkouts(range: 'all'))['workouts'] as List;
      expect(
          month.cast<Map>().singleWhere((e) => e['id'] == 's1')['duration_min'],
          w['duration_min']);
      // Die Originalspalte in `sessions` bleibt unberührt.
      expect((await LocalDb.session('s1'))!['duration_min'], origMin);

      await SkiEditStore.save('s1', const []);
      final restored = await repo.sessionsBetween(
          t0 ~/ 1000 - 60, pts.last.tsMs ~/ 1000 + 60);
      expect(restored.singleWhere((e) => e['id'] == 's1')['duration_min'],
          origMin);
    });
  });
}
