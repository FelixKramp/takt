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
  final origStartMs = r.start.millisecondsSinceEpoch;
  // Idempotent, auch wenn r.duration aus der gekürzten Liste kommt (Mitte
  // gelöscht): das unveränderte Ende der Originalspur liefert die obere Grenze.
  final origEndMs = math.max(
      r.start.add(r.duration).millisecondsSinceEpoch, route.points.last.tsMs);
  final span = trimmedSkiSpan(
    [for (final p in route.points) p.tsMs],
    origStartMs,
    origEndMs,
    extras!.edits,
  )!;
  final start = DateTime.fromMillisecondsSinceEpoch(span.startMs);
  final end = kept.points.last.tsMs == route.points.last.tsMs
      ? DateTime.fromMillisecondsSinceEpoch(origEndMs)
      : DateTime.fromMillisecondsSinceEpoch(kept.points.last.tsMs);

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
      duration: span.duration,
      clearHr: true,
      hr: [
        for (final i in slots)
          extras.deleted(minute(i).millisecondsSinceEpoch + 30000)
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
          ? const []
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
