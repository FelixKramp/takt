// Feature 25, B2 – Korrekturen an einem Skitag: laden, speichern, anwenden.
//
// Die Aufnahme selbst fasst niemand an. Jeder, der einen Skitag auswertet,
// holt sich hier die Sensorwerte samt Korrekturen und die Punkte ohne das, was
// gelöscht ist. So rechnen Zusammenfassung, Abfahrts-Seite, Sammelheft und
// Saison immer dasselbe.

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
