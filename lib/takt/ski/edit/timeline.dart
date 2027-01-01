// Feature 25, B2 – Was die Zeitleiste zeigt: Abschnitte der Auswertung, lange
// Pausen und das, was von Hand gelöscht ist. Rein, ohne Oberfläche.

import '../../../gps/route_models.dart';
import '../ski_analyzer.dart';
import '../ski_models.dart';
import 'ski_edits.dart';

/// Kürzere Pausen muss niemand korrigieren, sie füllen nur die Liste.
const int kMinPauseMs = 60000;

enum SpanKind { downhill, lift, pause, lost, deleted }

class TimelineSpan {
  TimelineSpan(this.kind, this.fromMs, this.toMs,
      {this.segment, this.pickFrom, this.pickTo, this.byHand = false});

  final SpanKind kind;
  final int fromMs;
  int toMs;
  final SkiSegment? segment;

  /// Erster und letzter Punkt, der dazugehört. Ohne Punkte (Stehen, kein GPS)
  /// gibt es nichts umzustellen.
  int? pickFrom, pickTo;
  bool byHand;

  bool get editable => pickFrom != null && kind != SpanKind.deleted;
  int get durationMs => toMs - fromMs;
}

/// Ein Skitag zum Korrigieren: die Aufnahme, unverändert, und die Korrekturen.
class SkiTimeline {
  const SkiTimeline(this.points, this.sensors, this.edits);

  final List<RoutePoint> points;
  final SkiTelemetryData? sensors;
  final List<SkiEdit> edits;

  SkiTimeline withEdits(List<SkiEdit> edits) =>
      SkiTimeline(points, sensors, edits);

  SkiTelemetryData get _extras =>
      (sensors ?? const SkiTelemetryData()).withEdits(edits);

  /// `null`, wenn von dem Tag nichts übrig bliebe.
  SkiAnalysis? analyze() {
    final extras = _extras;
    return analyzeSkiSession(
        points: keptPoints(points, extras), telemetry: extras);
  }

  /// Gelöschte Zeiten, so wie sie in der Aufnahme am Stück liegen.
  List<(int, int)> get deleted {
    final extras = _extras, out = <(int, int)>[];
    var open = false;
    for (final p in points) {
      if (!extras.deleted(p.tsMs)) {
        open = false;
      } else if (open) {
        out.last = (out.last.$1, p.tsMs);
      } else {
        out.add((p.tsMs, p.tsMs));
        open = true;
      }
    }
    return out;
  }

  /// Korrekturen ohne die Löschungen, die [from]…[to] berühren.
  List<SkiEdit> undeleted(int from, int to) => [
        for (final e in edits)
          if (!e.deletes || e.toMs < from || e.fromMs > to) e,
      ];

  List<TimelineSpan> spans(SkiAnalysis a) {
    final gone = deleted, out = <TimelineSpan>[];
    bool cut(int from, int to) => gone.any((d) => d.$1 > from && d.$2 < to);

    void pause(int from, int to, {bool points = false, bool byHand = false}) {
      var s = out.lastOrNull;
      if (s == null || s.kind != SpanKind.pause || s.byHand != byHand || cut(s.toMs, from)) {
        out.add(s = TimelineSpan(SpanKind.pause, from, to, byHand: byHand));
      }
      s.toMs = to;
      if (points) {
        s.pickFrom ??= from;
        s.pickTo = to;
      }
    }

    SkiSegment? prev;
    for (final s in a.segments) {
      if (prev != null &&
          s.startTsMs - prev.endTsMs > kMinPauseMs &&
          !cut(prev.endTsMs, s.startTsMs)) {
        a.profile[s.startPointIndex].gap
            ? out.add(TimelineSpan(SpanKind.lost, prev.endTsMs, s.startTsMs))
            : pause(prev.endTsMs, s.startTsMs);
      }
      final hand = edits.any((e) =>
          !e.deletes && e.fromMs <= s.endTsMs && e.toMs >= s.startTsMs);
      if (s.kind == SkiSegmentKind.pause) {
        pause(s.startTsMs, s.endTsMs, points: true, byHand: hand);
      } else {
        out.add(TimelineSpan(
          s.kind == SkiSegmentKind.lift ? SpanKind.lift : SpanKind.downhill,
          s.startTsMs,
          s.endTsMs,
          segment: s,
          pickFrom: s.startTsMs,
          pickTo: s.endTsMs,
          byHand: hand,
        ));
      }
      prev = s;
    }
    return [
      for (final s in out)
        if (s.kind != SpanKind.pause || s.byHand || s.durationMs >= kMinPauseMs)
          s,
      for (final (from, to) in gone)
        TimelineSpan(SpanKind.deleted, from, to, byHand: true),
    ]..sort((a, b) => a.fromMs.compareTo(b.fromMs));
  }
}
