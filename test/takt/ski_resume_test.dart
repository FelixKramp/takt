// Feature 25 – Die Aufnahme übersteht einen Abbruch: angehängt statt
// überschrieben, Live-Werte zählen weiter, hängendes GPS wird beim Öffnen neu
// gestartet. Und Ski speichert das rohe Tempo.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/state/app_state.dart';

import '../support/app_state_workout_harness.dart';

const _db = 'takt_ski_resume.db';

Future<void> _live(String id, {required int ageSec, String type = 'skiing'}) =>
    LocalDb.putSession({
      'id': id,
      'start_ts': nowMs() ~/ 1000 - ageSec,
      'type': type,
      'status': 'live',
      'source': 'manual',
      'created_at': nowMs() - ageSec * 1000,
    });

/// Eine Abfahrt: 60 Punkte im Sekundentakt, 10 m weit und 2 m tief je Punkt.
Future<List<RoutePoint>> _stored(String id, {required int endedAgoSec}) async {
  final t0 = nowMs() - endedAgoSec * 1000 - 60000;
  final pts = [
    for (var i = 0; i < 60; i++)
      RoutePoint(
        seq: i,
        tsMs: t0 + i * 1000,
        lat: 47.35 - i * 10 / 111195,
        lng: 13.35,
        alt: 1900 - i * 2.0,
        accuracy: 5,
        speed: 10,
      ),
  ];
  await LocalDb.appendRoutePoints(id, [for (final p in pts) p.toRow(id)]);
  return pts;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PlatformSpies spies;
  setUp(() async {
    await workoutDbSetUp(_db);
    spies = PlatformSpies();
  });
  tearDown(() async {
    spies.dispose();
    await workoutDbTearDown(_db);
  });

  Future<AppState> resume() async {
    final app = AppState.forTesting();
    await app.debugReconcileOrphanedLiveWorkout();
    if (app.activeWorkout != null) {
      await until(() => app.routeTracker != null && spies.geoListening,
          what: 'Aufnahme läuft wieder');
    }
    return app;
  }

  test('Randfall beendet: die fortgesetzte Aufnahme hängt an, statt den Weg '
      'von vorher zu überschreiben', () async {
    await _live('s1', ageSec: 1800);
    final before = await _stored('s1', endedAgoSec: 600);
    final app = await resume();
    for (var i = 0; i < 3; i++) {
      spies.emitFix(47.30 - i * 10 / 111195, 13.35, speed: 8);
    }
    await until(() => app.routeTracker!.pointCount >= 3);
    await app.stopWorkout();

    final rows = [
      for (final r in await LocalDb.routePoints('s1')) RoutePoint.fromRow(r)
    ];
    expect(rows, hasLength(63));
    for (var i = 0; i < 60; i++) {
      expect(rows[i].tsMs, before[i].tsMs, reason: 'Punkt $i ist noch der alte');
    }
    expect(rows[60].seq, 60);
    expect(rows[60].lat, closeTo(47.30, 1e-9));
    await finish(app);
  });

  test('Randfall beendet: Strecke und Karte laufen weiter, die Lücke zählt '
      'nicht als Weg und bleibt sichtbar', () async {
    await _live('s2', ageSec: 1800, type: 'running');
    await _stored('s2', endedAgoSec: 600);
    final app = await resume();
    expect(app.liveDistanceKm, closeTo(.59, .01));
    // 5 km weiter südlich geht es weiter.
    spies.emitFix(47.30, 13.35);
    spies.emitFix(47.30 - 10 / 111195, 13.35);
    await until(() => app.routeTracker!.pointCount >= 2);
    expect(app.liveDistanceKm, closeTo(.60, .01));
    final path = app.routeTracker!.path.value;
    expect(path.length, greaterThanOrEqualTo(61));
    expect(path[60].gapBefore, isTrue);
    await finish(app);
  });

  test('Randfall beendet: die Live-Werte zählen die Abfahrt von vorher mit',
      () async {
    await _live('s3', ageSec: 1800);
    await _stored('s3', endedAgoSec: 600);
    final app = await resume();
    final live = app.liveSkiBridge.listenable.value;
    expect(live.runCount, 1);
    expect(live.verticalDropM, inInclusiveRange(95, 120));
    await finish(app);
  });

  test('Randfall beendet: Live-Ski zählt die GPS-Lücke nach Abbruch nicht '
      'als Pisten-km oder Höhenmeter', () async {
    // M3: 60 s Abfahrt (~600 m, ~118 Hm), dann 10 min später 1500 m weiter
    // südlich und 50 m tiefer.
    await _live('s3gap', ageSec: 1800);
    await _stored('s3gap', endedAgoSec: 600);
    final app = await resume();
    try {
      final beforeDist = app.liveSkiBridge.listenable.value.downhillDistanceM;
      final beforeDrop = app.liveSkiBridge.listenable.value.verticalDropM;
      final t = nowMs();
      spies.emitFix(47.35 - 2100 / 111195, 13.35, speed: 8, tsMs: t);
      spies.emitFix(47.35 - 2110 / 111195, 13.35, speed: 8, tsMs: t + 1000);
      await until(() => app.routeTracker!.pointCount >= 2);
      final after = app.liveSkiBridge.listenable.value;
      expect(after.downhillDistanceM - beforeDist, lessThan(100));
      expect(after.verticalDropM - beforeDrop, lessThan(15));
      expect(after.liveRoute.any((p) => p.gap), isTrue);
    } finally {
      await finish(app);
    }
  });

  test('Randfall beendet: ein Skitag läuft auch nach elf Stunden weiter, ein '
      'Lauf nicht', () async {
    await _live('s4', ageSec: 11 * 3600);
    var app = await resume();
    expect(app.activeWorkout?.workoutId, 's4');
    await finish(app);

    await _live('r4', ageSec: 11 * 3600, type: 'running');
    app = AppState.forTesting();
    await app.debugReconcileOrphanedLiveWorkout();
    expect(app.activeWorkout, isNull);
    await finish(app);
  });

  test('A1: Ski speichert das rohe GPS-Tempo, ein Lauf weiter das geglättete',
      () async {
    for (final type in ['skiing', 'running']) {
      final app = AppState.forTesting();
      app.startWorkout(workoutId: 'raw-$type', type: type);
      await sessionLanded('raw-$type');
      await until(() => app.routeTracker != null && spies.geoListening);
      for (var i = 0; i < 4; i++) {
        spies.emitFix(47.35 - i * 12 / 111195, 13.35,
            speed: i == 3 ? 10 : 4, tsMs: nowMs() + i * 1000);
      }
      await until(() => app.routeTracker!.pointCount >= 4);
      await app.stopWorkout();
      final v = [
        for (final r in await LocalDb.routePoints('raw-$type'))
          (r['speed'] as num).toDouble()
      ];
      expect(v.last, type == 'skiing' ? 10 : lessThan(9));
      await finish(app);
    }
  });

  test('Randfall beendet: beim Öffnen der App wird ein stummes GPS neu '
      'gestartet, ein laufendes bleibt', () async {
    await _live('s5', ageSec: 1800);
    final app = await resume();
    final n = spies.geoListens;
    await app.resumeRouteTracking();
    expect(spies.geoListens, n, reason: 'läuft, also nichts anfassen');
    app.routeTracker!.stalled.value = true;
    await app.resumeRouteTracking();
    await until(() => spies.geoListens == n + 1 && spies.geoListening);
    spies.emitFix(47.30, 13.35);
    await until(() => app.routeTracker!.pointCount >= 1);
    await finish(app);
  });

  test('sofort wieder beendet: die Aufnahme springt nicht hinterher an',
      () async {
    final app = AppState.forTesting();
    app.startWorkout(workoutId: 'kurz', type: 'skiing');
    await app.stopWorkout();
    await settleMs(300);
    expect(app.routeTracker, isNull);
    expect(spies.geoListening, isFalse);
    await finish(app);
  });
}
