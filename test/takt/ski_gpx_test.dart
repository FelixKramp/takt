// Feature 25, A6 – Skitage aus einer GPX-Datei übernehmen.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/gps/route_math.dart' show haversineMeters;
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/health/health_export.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_import.dart';
import 'package:openstrap_edge/takt/ski/gpx/gpx_read.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';

import '../support/app_state_workout_harness.dart';
import 'support/ski_day.dart';

const _db = 'takt_ski_gpx.db';

/// Wie Slopes schreibt: Zeit mit Zone und vielen Nachkommastellen, Tempo und
/// Genauigkeit als Erweiterung. [sloped] verrechnet das Tempo mit dem Hang.
String gpx(List<RoutePoint> pts,
    {bool sloped = false, String creator = 'Slopes', bool time = true}) {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n'
      '<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" '
      'creator="$creator" tracker="$creator">\n<!-- <trkpt lat="0" lon="0"/> -->'
      '<trk><name>x</name><trkseg>\n');
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i];
    var v = p.speed!;
    if (sloped && i > 0) {
      final q = pts[i - 1];
      final d = haversineMeters(q.lat, q.lng, p.lat, p.lng);
      if (d > .5) v *= math.sqrt(1 + math.pow((p.alt! - q.alt!) / d, 2));
    }
    final t = DateTime.fromMillisecondsSinceEpoch(p.tsMs, isUtc: true)
        .add(const Duration(hours: 1))
        .toIso8601String()
        .replaceAll('Z', '000064+01:00');
    b.write('<trkpt lon="${p.lng}" lat="${p.lat}"><ele>${p.alt}</ele>'
        '${time ? '<time>$t</time>' : ''}<hdop>0.6</hdop><extensions>'
        '<gpxtpx:TrackPointExtension><gpxtpx:speed>${v.toStringAsFixed(3)}'
        '</gpxtpx:speed></gpxtpx:TrackPointExtension>'
        '<slopes:accuracy_horizontal>2.9</slopes:accuracy_horizontal>'
        '</extensions></trkpt>\n');
  }
  return (b..write('</trkseg></trk></gpx>')).toString();
}

Day _day() => Day()
  ..lift(240)
  ..stand(30)
  ..ride(dash(50, 72, 5), grade: .3)
  ..stand(90)
  ..lift(240)
  ..stand(20)
  ..run(180);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    await workoutDbSetUp(_db);
    tmp = await Directory.systemTemp.createTemp('takt_gpx');
  });
  tearDown(() async {
    await workoutDbTearDown(_db);
    await tmp.delete(recursive: true);
  });

  Future<String> file(String text) async {
    final f = File('${tmp.path}/${text.hashCode}.gpx');
    await f.writeAsString(text);
    return f.path;
  }

  Future<int> count(String table) async =>
      ((await (await LocalDb.instance).rawQuery('SELECT COUNT(*) n FROM $table'))
          .first['n'] as num)
          .toInt();

  test('A6: der Tag kommt mit Abfahrten, Liften und Weg an und trägt seine '
      'Herkunft', () async {
    final day = _day();
    final r = await importGpx(await file(gpx(day.pts))) as GpxImported;
    expect(r.day.app, 'Slopes');
    expect((r.day.runs, r.day.lifts), (2, 2));

    final s = (await LocalDb.session(r.sessionId))!;
    expect(s['type'], 'skiing');
    expect(s['status'], 'done');
    expect(s['source'], 'gpx:Slopes');
    expect(s['start_ts'], day.pts.first.tsMs ~/ 1000);
    expect(s['strain'], isNull);
    expect(s['calories'], isNull);
    expect(s['max_hr'], isNull);
    expect(isImportedSource(s['source']), isTrue,
        reason: 'fremde Aufzeichnung geht nicht in den Health-Speicher');

    final pts = [
      for (final p in await LocalDb.routePoints(r.sessionId))
        RoutePoint.fromRow(p)
    ];
    final a = analyzeSkiSession(points: pts)!;
    expect(a.runs.length, 2);
    expect(a.maxSpeedMps! * 3.6, closeTo(72 * math.sqrt(1.09), 2));
  });

  test('A6: steckt der Hang schon im Tempo der Datei, zählt er nicht doppelt',
      () {
    final flat = readGpxDay(utf8.encode(gpx(_day().pts)));
    final sloped = readGpxDay(utf8.encode(gpx(_day().pts, sloped: true)));
    double top(GpxDay d) => analyzeSkiSession(points: d.points)!.maxSpeedMps! * 3.6;
    expect(top(sloped), closeTo(top(flat), 1));
    expect(top(sloped), closeTo(72 * math.sqrt(1.09), 2));
  });

  test('A6: dieselbe Datei ein zweites Mal legt nichts doppelt an', () async {
    final path = await file(gpx(_day().pts));
    final first = await importGpx(path) as GpxImported;
    final points = await count('workout_route');
    final again = await importGpx(path);
    expect(again, isA<GpxKnown>());
    expect((again as GpxKnown).sessionId, first.sessionId);
    expect(await count('sessions'), 1);
    expect(await count('workout_route'), points);
  });

  test('A6: war Takt zur selben Zeit selbst dabei, fragt der Import erst',
      () async {
    final day = _day();
    await LocalDb.putSession({
      'id': 'eigen',
      'start_ts': day.pts.first.tsMs ~/ 1000 + 300,
      'end_ts': day.pts.last.tsMs ~/ 1000 + 300,
      'type': 'skiing',
      'status': 'done',
      'source': 'manual',
      'created_at': 1,
    });
    final path = await file(gpx(day.pts));
    expect(await importGpx(path), isA<GpxOverlap>());
    expect(await count('sessions'), 1);
    expect(await count('workout_route'), 0);
    expect(await importGpx(path, keepBoth: true), isA<GpxImported>());
    expect(await count('sessions'), 2);
  });

  test('A6: kaputte und fremde Dateien ändern nichts und sagen warum',
      () async {
    final good = gpx(_day().pts);
    final flat = Day()..ride([for (var i = 0; i < 300; i++) 15], grade: 0);
    for (final (text, want) in [
      ('', GpxProblem.broken),
      ('PK\u0003\u0004 kein XML', GpxProblem.broken),
      ('<html><body>Seite</body></html>', GpxProblem.broken),
      (good.substring(0, good.length ~/ 2), GpxProblem.broken),
      ('<gpx creator="x"><rte><rtept lat="1" lon="1"/></rte></gpx>',
          GpxProblem.noTrack),
      (gpx(_day().pts, time: false), GpxProblem.noTime),
      (gpx(flat.pts), GpxProblem.noRun),
    ]) {
      final r = await importGpx(await file(text));
      expect(r, isA<GpxFailed>());
      expect((r as GpxFailed).problem, want);
    }
    expect(await importGpx('${tmp.path}/gibtsnicht.gpx'), isA<GpxFailed>());
    expect(await count('sessions'), 0);
    expect(await count('workout_route'), 0);
  });

  test('A6: einzelne unsinnige Punkte fallen weg, eine bösartige Datei hält '
      'nicht auf', () {
    final odd = gpx(_day().pts).replaceFirst(
        '<trkseg>',
        '<trkseg><trkpt lat="999" lon="0"><time>2027-01-01T10:00:00Z</time>'
            '</trkpt><trkpt lat="NaN" lon="x"/><trkpt>');
    expect(readGpxDay(utf8.encode(odd)).runs, 2);

    final evil = '<gpx>${'<trkpt lat="1" lon="1"><!-- ' * 200000}</gpx>';
    final w = Stopwatch()..start();
    expect(() => readGpxDay(utf8.encode(evil)), throwsA(isA<GpxException>()));
    expect(w.elapsed, lessThan(const Duration(seconds: 5)));

    // M4: ungeschlossene Sub-Tags dürfen kein O(N²)-Backtracking auslösen.
    final unclosed = '<gpx><trk><trkseg><trkpt lat="47.3" lon="13.4">'
        '${'<time ' * 20000}</trkpt></trkseg></trk></gpx>';
    final w2 = Stopwatch()..start();
    expect(() => readGpxDay(utf8.encode(unclosed)),
        throwsA(isA<GpxException>()));
    expect(w2.elapsed, lessThan(const Duration(milliseconds: 500)));

    final unclosedRoot = '${'<gpx ' * 20000}</gpx>';
    final w3 = Stopwatch()..start();
    expect(() => readGpxDay(utf8.encode(unclosedRoot)),
        throwsA(isA<GpxException>()));
    expect(w3.elapsed, lessThan(const Duration(milliseconds: 500)));
  });
}
