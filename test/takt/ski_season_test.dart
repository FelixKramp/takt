// Feature 25, B3 – Saison auf einen Blick: Kennzahlen je Skitag.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/off_main.dart';
import 'package:openstrap_edge/takt/ski/edit/ski_edits.dart';
import 'package:openstrap_edge/takt/ski/season/season_store.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';

import '../support/app_state_workout_harness.dart';
import 'support/ski_day.dart';

const _name = 'takt_ski_season.db';

Future<SkiAnalysis> _save(String id, DateTime at,
    {int runs = 1,
    double kmh = 36,
    String type = 'skiing',
    String status = 'done',
    bool gps = true}) async {
  final day = Day()..ts = at.millisecondsSinceEpoch;
  for (var i = 0; i < runs; i++) {
    day
      ..lift(200)
      ..stand(30)
      ..run(90, kmh: kmh);
  }
  await LocalDb.putSession({
    'id': id,
    'start_ts': at.millisecondsSinceEpoch ~/ 1000,
    'end_ts': day.ts ~/ 1000,
    'type': type,
    'status': status,
    'source': 'manual',
    'created_at': 1,
  });
  if (gps) {
    await LocalDb.appendRoutePoints(id, [for (final p in day.pts) p.toRow(id)]);
  }
  return analyzeSkiSession(points: day.pts)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    bookletIsolates = false;
    await workoutDbSetUp(_name);
  });
  tearDown(() => workoutDbTearDown(_name));

  Future<int> cached() async =>
      (await (await LocalDb.instance).query('takt_ski_day_stats')).length;

  test('B3: jeder Skitag mit den Zahlen seiner Zusammenfassung', () async {
    final a = await _save('a', DateTime(2026, 12, 26, 10), runs: 2, kmh: 50);
    final b = await _save('b', DateTime(2027, 1, 1, 9), type: 'snowboarding');
    final c = await _save('c', DateTime(2026, 2, 3, 10));
    await _save('lauf', DateTime(2026, 12, 27), type: 'running');
    await _save('offen', DateTime(2026, 12, 28), status: 'active');

    final steps = <List<SkiDay>>[];
    final days = await SeasonStore.load(onUpdate: steps.add);
    expect([for (final d in days) d.sessionId], ['b', 'a', 'c']);
    expect(steps.first.every((d) => d.pending), isTrue);
    expect(days.any((d) => d.pending), isFalse);
    for (final (d, want) in [(days[1], a), (days[0], b), (days[2], c)]) {
      expect(d.stats!.runs, want.runCount);
      expect(d.stats!.lifts, want.liftCount);
      expect(d.stats!.dropM, want.totalVerticalDropM);
      expect(d.stats!.downhillM, want.downhillDistanceM);
      expect(d.stats!.topMps, want.maxSpeedMps);
    }

    final season = SkiTotals.of(
        days.where((d) => d.season == const SkiSeason(2026)));
    expect((season.days, season.runs, season.lifts), (2, 3, 3));
    expect(season.dropM,
        closeTo(a.totalVerticalDropM! + b.totalVerticalDropM!, .01));
    expect(season.downhillM,
        closeTo(a.downhillDistanceM + b.downhillDistanceM, .01));
    expect(season.topDay!.sessionId, 'a');
    expect(SkiTotals.of(days).days, 3);
  });

  test('B3: zwei Aufnahmen am selben Datum sind ein Skitag', () async {
    await _save('vor', DateTime(2026, 12, 26, 10));
    await _save('nach', DateTime(2026, 12, 26, 13));
    final t = SkiTotals.of(await SeasonStore.load());
    expect((t.days, t.runs), (1, 2));
  });

  test('B3: ohne GPS steht der Tag da, ohne erfundene Zahlen', () async {
    await _save('x', DateTime(2026, 12, 26, 10), gps: false);
    final d = (await SeasonStore.load()).single;
    expect((d.stats, d.pending), (null, false));
    final t = SkiTotals.of([d]);
    expect((t.days, t.dropM, t.topMps), (1, null, null));
  });

  test('B3: gerechnet wird einmal, nach einer Korrektur neu', () async {
    final a = await _save('a', DateTime(2026, 12, 26, 10), runs: 2);
    await SeasonStore.load();
    expect(await cached(), 1);
    final first = <List<SkiDay>>[];
    await SeasonStore.load(onUpdate: first.add);
    expect(first.first.single.pending, isFalse);

    final run = a.runs.last;
    await SkiEditStore.save(
        'a', [SkiEdit.delete(run.startTsMs, run.endTsMs)]);
    expect((await SeasonStore.load()).single.stats!.runs, 1);

    // Anderes Zeitfenster, andere Zahlen.
    await (await LocalDb.instance).rawUpdate(
        'UPDATE sessions SET end_ts = ?', [a.runs.first.startTsMs ~/ 1000 - 10]);
    expect((await SeasonStore.load()).single.stats!.runs, 0);
  });

  test('B3: eine Korrektur während der Rechnung wird nicht überschrieben',
      () async {
    final a = await _save('a', DateTime(2026, 12, 26, 10), runs: 2);
    final run = a.runs.last;
    await Future.wait([
      SeasonStore.load(),
      SkiEditStore.save('a', [SkiEdit.delete(run.startTsMs, run.endTsMs)]),
    ]);
    expect((await SeasonStore.load()).single.stats!.runs, 1);
  });
}
