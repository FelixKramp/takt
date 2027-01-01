// Feature 25, A6 – Einen Skitag aus einer Datei übernehmen. Die Datei bleibt,
// wo sie ist; gespeichert wird nur auf dem Handy.

import 'dart:io';

import '../../../data/db.dart';
import '../../../sync/reset_gate.dart';
import '../booklet/booklet_store.dart';
import '../booklet/off_main.dart';
import '../ski_models.dart';
import 'gpx_read.dart';

sealed class GpxOutcome {
  const GpxOutcome();
}

class GpxImported extends GpxOutcome {
  const GpxImported(this.sessionId, this.day);
  final String sessionId;
  final GpxDay day;
}

/// Diese Aufzeichnung ist schon da.
class GpxKnown extends GpxOutcome {
  const GpxKnown(this.sessionId, this.startMs);
  final String sessionId;
  final int startMs;
}

/// Zur selben Zeit gibt es schon einen Skitag. Erst fragen.
class GpxOverlap extends GpxOutcome {
  const GpxOverlap(this.startMs, this.endMs);
  final int startMs, endMs;
}

class GpxFailed extends GpxOutcome {
  const GpxFailed(this.problem);
  final GpxProblem problem;
}

/// Liest [path] und legt den Skitag an. Mit [keepBoth] auch dann, wenn zur
/// selben Zeit schon einer gespeichert ist.
Future<GpxOutcome> importGpx(String path, {bool keepBoth = false}) async {
  final gate = ResetGate.generation;
  final GpxDay day;
  try {
    final file = File(path);
    if (await file.length() > kMaxGpxBytes) {
      return const GpxFailed(GpxProblem.tooBig);
    }
    final bytes = await file.readAsBytes();
    day = await offMain(() => readGpxDay(bytes));
  } on GpxException catch (e) {
    return GpxFailed(e.problem);
  } on FileSystemException {
    return const GpxFailed(GpxProblem.broken);
  }

  final start = day.startMs ~/ 1000, end = (day.endMs / 1000).ceil();
  final id = 'gpx:$start';
  final own = await LocalDb.session(id);
  if (own != null) return GpxKnown(id, day.startMs);

  if (!keepBoth) {
    for (final s in await LocalDb.sessionsInRange(start - 86400, end)) {
      if (!isSkiSport(s['type'] as String?)) continue;
      final from = (s['start_ts'] as num).toInt();
      final to = (s['end_ts'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (from < end && start < to) return GpxOverlap(from * 1000, to * 1000);
    }
  }
  if (ResetGate.changedSince(gate)) return const GpxFailed(GpxProblem.broken);

  final added = await LocalDb.importRouteSession({
    'id': id,
    'start_ts': start,
    'end_ts': end,
    'type': 'skiing',
    'status': 'done',
    'duration_min': (end - start) ~/ 60,
    'source': '$kGpxSource${day.app ?? ''}',
    'created_at': DateTime.now().millisecondsSinceEpoch,
  }, [
    for (final p in day.points) p.toRow(id),
  ]);
  if (!added) return GpxKnown(id, day.startMs);
  await BookletStore.matchSession(id);
  return GpxImported(id, day);
}
