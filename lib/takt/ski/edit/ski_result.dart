// Feature 25, B2 – Ein Training ohne die Zeiten, die von Hand gelöscht sind:
// Dauer, Beginn, Puls und Pulsbereiche. Belastung und Kalorien bleiben, die hat
// der Körper ja gehabt.

import 'dart:math' as math;

import '../../../gps/route_models.dart';
import '../../../ui2/activity/summary.dart' show ActivityResult;
import '../ski_models.dart';
import 'ski_edits.dart';

(ActivityResult, WorkoutRoute) trimSkiResult(
    ActivityResult r, WorkoutRoute route, SkiTelemetryData? extras) {
  final kept = keptRoute(route, extras);
  if (identical(kept, route) || !kept.hasPath) return (r, route);
  final pts = kept.points;
  final start = pts.first.tsMs == route.points.first.tsMs
      ? r.start
      : DateTime.fromMillisecondsSinceEpoch(pts.first.tsMs);
  final end = pts.last.tsMs == route.points.last.tsMs
      ? r.start.add(r.duration)
      : DateTime.fromMillisecondsSinceEpoch(pts.last.tsMs);
  var gone = 0;
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1].tsMs, b = pts[i].tsMs;
    if (extras!.edits.any((e) => e.deletes && e.fromMs > a && e.toMs < b)) {
      gone += b - a;
    }
  }

  final from = r.hrFrom ?? r.start;
  DateTime minute(int i) => from.add(Duration(minutes: i));
  final slots = [
    for (var i = 0; i < r.hr.length; i++)
      if (minute(i + 1).isAfter(start) && !minute(i).isAfter(end)) i,
  ];

  final bpm = [for (final h in kept.hr) if (h.hr > 0) h.hr];
  final edges = r.zoneLowerBpm;
  return (
    r.copyWith(
      start: start,
      duration: end.difference(start) - Duration(milliseconds: gone),
      hr: [
        for (final i in slots)
          extras!.deleted(minute(i).millisecondsSinceEpoch + 30000)
              ? null
              : r.hr[i],
      ],
      hrFrom: slots.isEmpty ? null : minute(slots.first),
      avgHr: bpm.isEmpty || r.avgHr == null
          ? null
          : (bpm.reduce((a, b) => a + b) / bpm.length).round(),
      maxHr: bpm.isEmpty || r.maxHr == null
          ? null
          : math.min(r.maxHr!, bpm.reduce(math.max)),
      zoneMinutes: bpm.isEmpty || edges == null || edges.length != 5
          ? null
          : [
              for (var z = 0; z < 5; z++)
                bpm
                        .where((h) =>
                            h >= edges[z] && (z == 4 || h < edges[z + 1]))
                        .length /
                    60,
            ],
    ),
    kept,
  );
}
