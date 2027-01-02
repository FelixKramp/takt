// Feature 25, B3 – Kennzahlen je Skitag, gerechnet wie in der Zusammenfassung
// und gemerkt, damit die Saison nicht jedes Mal alle Wege neu auswertet.

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../data/db.dart';
import '../../../gps/route_models.dart';
import '../../../sync/reset_gate.dart';
import '../booklet/booklet_models.dart' show SkiSeason;
import '../booklet/off_main.dart';
import '../edit/ski_edits.dart';
import '../ski_analyzer.dart';
import '../ski_models.dart';

const _kStats = 'takt_ski_day_stats';

/// Erhöhen, sobald die Auswertung andere Zahlen liefert.
const int kSkiStatsVersion = 2;

class SkiDayStats {
  const SkiDayStats({
    required this.runs,
    required this.lifts,
    required this.downhillM,
    this.dropM,
    this.topMps,
  });

  factory SkiDayStats.of(SkiAnalysis a) => SkiDayStats(
        runs: a.runCount,
        lifts: a.liftCount,
        downhillM: a.downhillDistanceM,
        dropM: a.totalVerticalDropM,
        topMps: a.maxSpeedMps,
      );

  final int runs, lifts;
  final double downhillM;
  final double? dropM, topMps;
}

/// Ein Skitag in der Liste. Ohne aufgezeichneten Weg bleibt [stats] leer.
class SkiDay {
  const SkiDay({
    required this.sessionId,
    required this.startMs,
    required this.endMs,
    this.source,
    this.stats,
    this.pending = false,
  });

  final String sessionId;
  final int startMs, endMs;
  final String? source;
  final SkiDayStats? stats;

  /// Wird gerade noch gerechnet.
  final bool pending;

  SkiSeason get season => SkiSeason.ofMs(startMs);

  SkiDay _with(SkiDayStats? stats) => SkiDay(
      sessionId: sessionId,
      startMs: startMs,
      endMs: endMs,
      source: source,
      stats: stats);
}

/// Summe über mehrere Skitage. Zwei Aufnahmen am selben Datum sind ein Skitag.
class SkiTotals {
  SkiTotals.of(Iterable<SkiDay> all) {
    final dates = <(int, int, int)>{},
        known = <(int, int, int)>{},
        vert = <(int, int, int)>{};
    for (final d in all) {
      final t = DateTime.fromMillisecondsSinceEpoch(d.startMs);
      final date = (t.year, t.month, t.day);
      dates.add(date);
      final s = d.stats;
      if (s == null) continue;
      known.add(date);
      runs += s.runs;
      lifts += s.lifts;
      downhillM += s.downhillM;
      if (s.dropM != null) {
        dropM = (dropM ?? 0) + s.dropM!;
        vert.add(date);
      }
      if (s.topMps != null && s.topMps! > (topMps ?? 0)) {
        topMps = s.topMps;
        topDay = d;
      }
    }
    days = dates.length;
    timed = known.length;
    vertDays = vert.length;
  }

  int days = 0, runs = 0, lifts = 0;

  /// Tage mit Zahlen (bzw. mit Höhe). Nur über die wird gemittelt.
  int timed = 0, vertDays = 0;
  double downhillM = 0;
  double? dropM, topMps;
  SkiDay? topDay;
}

abstract final class SeasonStore {
  /// Ski oder Snowboard, je nachdem, was zuletzt gefahren wurde.
  static Future<String?> lastSport() async {
    final rows = await (await LocalDb.instance).query('sessions',
        columns: ['type'],
        where: "type IN ('skiing', 'snowboarding') AND status = 'done'",
        orderBy: 'start_ts DESC',
        limit: 1);
    return rows.firstOrNull?['type'] as String?;
  }

  /// Alle fertigen Skitage, neuester zuerst. [onUpdate] bekommt die Liste
  /// sofort und danach jedes Mal, wenn ein fehlender Tag gerechnet ist.
  static Future<List<SkiDay>> load(
      {void Function(List<SkiDay>)? onUpdate}) async {
    final gate = ResetGate.generation;
    final db = await LocalDb.instance;
    final days = <SkiDay>[];
    for (final r in await db.rawQuery(
        'SELECT s.id, s.start_ts, s.end_ts, s.type, s.source, '
        'd.payload_json AS stats, e.payload_json AS edits FROM sessions s '
        'LEFT JOIN $_kStats d ON d.session_id = s.id '
        'LEFT JOIN takt_ski_edits e ON e.session_id = s.id '
        "WHERE s.status = 'done' AND s.start_ts IS NOT NULL "
        'AND s.end_ts IS NOT NULL ORDER BY s.start_ts DESC')) {
      if (!isSkiSport(r['type'] as String?)) continue;
      final from = (r['start_ts'] as num).toInt() * 1000;
      final to = (r['end_ts'] as num).toInt() * 1000;
      final known =
          _decode(r['stats'] as String?, from, to, r['edits'] as String?);
      days.add(SkiDay(
        sessionId: r['id'] as String,
        startMs: from,
        endMs: to,
        source: r['source'] as String?,
        stats: known,
        pending: known == null,
      ));
    }
    onUpdate?.call(List.of(days));
    for (var i = 0; i < days.length; i++) {
      if (!days[i].pending) continue;
      days[i] = days[i]._with(await _compute(days[i], gate));
      onUpdate?.call(List.of(days));
    }
    return days;
  }

  static Future<SkiDayStats?> _compute(SkiDay d, int gate) async {
    final rows = await skiRouteRows(
        d.sessionId, d.startMs - kSkiClipPadMs, d.endMs + kSkiClipPadMs);
    if (rows.length < 2) return null;
    final raw = await skiExtrasRaw(d.sessionId);
    final stats = await offMain(() {
      final extras = decodeSkiExtras(raw);
      final a = analyzeSkiSession(
        points:
            keptPoints([for (final r in rows) RoutePoint.fromRow(r)], extras),
        telemetry: extras,
      );
      return a == null ? null : SkiDayStats.of(a);
    });
    if (stats == null) return null;
    await (await LocalDb.instance).transaction((txn) async {
      if (ResetGate.changedSince(gate)) return;
      // Inzwischen gelöscht oder korrigiert? Dann ist die Rechnung überholt.
      final there = await txn.rawQuery(
          'SELECT e.payload_json AS edits FROM sessions s '
          'LEFT JOIN takt_ski_edits e ON e.session_id = s.id WHERE s.id = ?',
          [d.sessionId]);
      if (there.isEmpty || there.first['edits'] != raw.edits) return;
      await txn.insert(
        _kStats,
        {
          'session_id': d.sessionId,
          'payload_json': _encode(stats, d.startMs, d.endMs, raw.edits),
          'updated_ts': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    return stats;
  }

  static String _encode(SkiDayStats s, int from, int to, String? edits) =>
      jsonEncode({
        'v': kSkiStatsVersion,
        'from': from,
        'to': to,
        'edits': edits,
        'runs': s.runs,
        'lifts': s.lifts,
        'km': s.downhillM,
        'drop': s.dropM,
        'top': s.topMps,
      });

  /// Gilt nur für dieselbe Auswertung, dasselbe Zeitfenster und dieselben
  /// Korrekturen (M6: überlebt auch Backup-Restore).
  static SkiDayStats? _decode(String? raw, int from, int to, String? edits) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map;
      if (m['v'] != kSkiStatsVersion ||
          m['from'] != from ||
          m['to'] != to ||
          m['edits'] != edits) {
        return null;
      }
      return SkiDayStats(
        runs: m['runs'] as int,
        lifts: m['lifts'] as int,
        downhillM: (m['km'] as num).toDouble(),
        dropM: (m['drop'] as num?)?.toDouble(),
        topMps: (m['top'] as num?)?.toDouble(),
      );
    } catch (_) {
      return null;
    }
  }
}
