// Feature 25, B2 – Korrekturen an einem Skitag: laden, speichern, anwenden.
//
// Die Aufnahme selbst fasst niemand an. Jeder, der einen Skitag auswertet,
// holt sich hier die Sensorwerte samt Korrekturen und die Punkte ohne das, was
// gelöscht ist. So rechnen Zusammenfassung, Abfahrts-Seite, Sammelheft und
// Saison immer dasselbe.

import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../../../data/db.dart';
import '../../../gps/route_math.dart' as rmath;
import '../../../gps/route_models.dart';
import '../booklet/booklet_store.dart';
import '../ski_models.dart';

/// Was neben den GPS-Punkten zu einem Skitag gespeichert ist, noch verpackt.
/// Auspacken geht so auch neben dem UI-Thread.
typedef SkiExtrasRaw = ({String? telemetry, String? edits});

Future<SkiExtrasRaw> skiExtrasRaw(String sessionId) async => (
      telemetry: await LocalDb.skiTelemetry(sessionId),
      edits: await SkiEditStore._raw(sessionId),
    );

SkiTelemetryData? decodeSkiExtras(SkiExtrasRaw raw) {
  final sensors = SkiTelemetryData.decode(raw.telemetry);
  final edits = SkiEdit.decode(raw.edits);
  return edits.isEmpty
      ? sensors
      : (sensors ?? const SkiTelemetryData()).withEdits(edits);
}

Future<SkiTelemetryData?> loadSkiExtras(String sessionId) async =>
    decodeSkiExtras(await skiExtrasRaw(sessionId));

/// Wie beim Anzeigen der Strecke: GPS-Punkte knapp neben dem Zeitfenster der
/// Session gehören noch dazu (siehe `getWorkoutRoute`).
const int kSkiClipPadMs = 5000;

/// Die gespeicherten Punkte eines Skitags zwischen [fromMs] und [toMs].
Future<List<Map<String, Object?>>> skiRouteRows(
        String sessionId, int fromMs, int toMs) async =>
    (await LocalDb.instance).query('workout_route',
        where: 'session_id = ? AND ts_ms >= ? AND ts_ms <= ?',
        whereArgs: [sessionId, fromMs, toMs],
        orderBy: 'seq');

/// Die Punkte ohne gelöschte Zeiten. Nur die gehören in die Auswertung.
List<RoutePoint> keptPoints(List<RoutePoint> points, SkiTelemetryData? extras) =>
    extras == null || !extras.edits.any((e) => e.deletes)
        ? points
        : [for (final p in points) if (!extras.deleted(p.tsMs)) p];

/// Dasselbe für den ganzen Weg samt Puls.
WorkoutRoute keptRoute(WorkoutRoute route, SkiTelemetryData? extras) {
  final points = keptPoints(route.points, extras);
  if (identical(points, route.points)) return route;
  final hr = [for (final h in route.hr) if (!extras!.deleted(h.tsMs)) h];
  return WorkoutRoute(
    sessionId: route.sessionId,
    points: points,
    hr: hr,
    distanceMeters: rmath.totalDistanceMeters(points),
    movingSec: rmath.movingSeconds(points),
    splitsKm: const [],
    splitsMi: const [],
  );
}

/// Verbleibende Dauer und Beginn nach gelöschten Zeiten (B2). Gibt `null`
/// zurück, wenn nichts gelöscht ist oder keine Punkte übrig bleiben.
({int startMs, Duration duration})? trimmedSkiSpan(
  List<int> allTsMs,
  int origStartMs,
  int origEndMs,
  List<SkiEdit> edits,
) {
  if (allTsMs.isEmpty || !edits.any((e) => e.deletes)) return null;
  bool del(int ts) => edits.any((e) => e.deletes && e.covers(ts));
  final kept = [for (final ts in allTsMs) if (!del(ts)) ts];
  if (kept.isEmpty) return null;
  final startMs = kept.first == allTsMs.first ? origStartMs : kept.first;
  final endMs = kept.last == allTsMs.last ? origEndMs : kept.last;
  var gone = 0;
  for (var i = 1; i < kept.length; i++) {
    final a = kept[i - 1], b = kept[i];
    if (edits.any((e) => e.deletes && e.fromMs > a && e.toMs < b)) {
      gone += b - a;
    }
  }
  return (
    startMs: startMs,
    duration: Duration(milliseconds: math.max(0, endMs - startMs - gone)),
  );
}

/// Übernimmt gekürzte Skitag-Dauern aus `takt_ski_edits` in die Anzeige-Liste
/// („Heute", Verlauf), ohne die Originalspalte in `sessions` anzufassen (K4).
Future<void> applyEditedSkiDurations(
    List<Map<String, dynamic>> workouts) async {
  final ski = [
    for (final w in workouts)
      if (w['status'] != 'live' &&
          w['id'] is String &&
          isSkiSport(w['type'] as String?))
        w,
  ];
  if (ski.isEmpty) return;
  try {
    final db = await LocalDb.instance;
    final ids = [for (final w in ski) w['id'] as String];
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await db.query(
      'takt_ski_edits',
      columns: ['session_id', 'payload_json'],
      where: 'session_id IN ($marks)',
      whereArgs: ids,
    );
    if (rows.isEmpty) return;
    final byId = {
      for (final r in rows)
        r['session_id'] as String: SkiEdit.decode(r['payload_json'] as String?),
    };
    for (final w in ski) {
      final id = w['id'] as String;
      final edits = byId[id];
      if (edits == null || !edits.any((e) => e.deletes)) continue;
      final startSec = (w['start_ts'] as num?)?.toInt();
      final endSec = (w['end_ts'] as num?)?.toInt();
      if (startSec == null || endSec == null) continue;
      final pts = await db.query(
        'workout_route',
        columns: ['ts_ms'],
        where: 'session_id = ? AND ts_ms >= ? AND ts_ms <= ?',
        whereArgs: [
          id,
          startSec * 1000 - kSkiClipPadMs,
          endSec * 1000 + kSkiClipPadMs,
        ],
        orderBy: 'seq',
      );
      final ts = [for (final p in pts) (p['ts_ms'] as num).toInt()];
      final span = trimmedSkiSpan(ts, startSec * 1000, endSec * 1000, edits);
      if (span != null) w['duration_min'] = span.duration.inMinutes;
    }
  } catch (_) {
    // Anzeige bleibt bei der gespeicherten Dauer.
  }
}

abstract final class SkiEditStore {
  static const _table = 'takt_ski_edits';

  static Future<String?> _raw(String sessionId) async => (await (await LocalDb
              .instance)
          .query(_table, where: 'session_id = ?', whereArgs: [sessionId]))
      .firstOrNull?['payload_json'] as String?;

  static Future<List<SkiEdit>> load(String sessionId) async =>
      SkiEdit.decode(await _raw(sessionId));

  /// Ersetzt alle Korrekturen. Keine heißt: wieder die Originalaufnahme.
  /// Danach stimmt auch das Sammelheft wieder.
  static Future<void> save(String sessionId, List<SkiEdit> edits) async {
    final db = await LocalDb.instance;
    await db.transaction((txn) async {
      if (edits.isEmpty) {
        await txn
            .delete(_table, where: 'session_id = ?', whereArgs: [sessionId]);
      } else {
        await txn.insert(
          _table,
          {
            'session_id': sessionId,
            'payload_json': SkiEdit.encode(edits),
            'updated_ts': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await txn.delete('takt_ski_day_stats',
          where: 'session_id = ?', whereArgs: [sessionId]);
    });
    await BookletStore.matchSession(sessionId);
  }
}
