// Feature 22 – GPS-Spur eines Skitags gegen Pisten und Lifte abgleichen.
//
// Rein und deterministisch: gleiche Eingabe, gleiche Treffer. Läuft im
// Hintergrund-Isolate, die Spur verlässt das Handy nie.
//
// So wird abgeglichen (A3): Die Spur wird auf Schritte von höchstens 10 m
// verfeinert und auf die Pistenlinie projiziert. Abgedeckt ist ein Stück
// Piste nur, wenn die Spur im Korridor liegt und dort in Pistenrichtung
// vorankommt. Kreuzen oder im Lift darüberfahren deckt deshalb nichts ab.

import 'dart:math' as math;

import '../../../gps/route_models.dart';
import '../ski_analyzer.dart';
import '../ski_models.dart';
import 'booklet_models.dart';
import 'geo_line.dart';

const double kPisteCorridorM = 35;
const double kLiftCorridorM = 40;

/// So viel vom Hauptweg einer Piste bzw. von einem Lift muss gefahren sein.
const double kMinPisteCoverage = 0.75;
const double kMinLiftCoverage = 0.6;

/// Start- und Ziellinie der Zeitmessung als Anteil der Messlinie (A9).
const double kTimeGateFrom = 0.05, kTimeGateTo = 0.95;
const double kMinTimedCoverage = 0.9;

/// Größte Lücke in der Spur, die noch als Strecke gilt.
const double _kMaxPisteGapM = 200;
const int _kMaxPisteGapMs = 60000;

/// Lifte fahren geradeaus und lassen sich unterwegs nicht verlassen. In der
/// Gondel fällt das GPS gern länger aus.
const double _kMaxLiftGapM = 600;
const int _kMaxLiftGapMs = 180000;

/// So lang ragt ein Abschnitt in den benachbarten hinein: Die Erkennung
/// von Abfahrt und Lift braucht am Übergang ein paar Sekunden.
const int _kLegPadMs = 20000;

const double _kStepM = 10;
const double _kBinM = 15;

/// Treffer aller Pisten und Lifte von [resort] an diesem Skitag.
/// [pausesMs]: vom Nutzer pausierte Zeiträume (Beginn, Ende).
List<BookletCheckin> matchSession({
  required SkiResort resort,
  required String sessionId,
  required List<RoutePoint> points,
  SkiTelemetryData? telemetry,
  List<(int, int)> pausesMs = const [],
}) {
  final ski = analyzeSkiSession(points: points, telemetry: telemetry);
  if (ski == null) return const [];
  final plane = MeterPlane(resort.box.center);
  final track = _Track(points, ski.profile, plane);
  final legs = _legs(ski, points);
  final out = <BookletCheckin>[];

  for (final leg in legs) {
    final samples = leg.lift
        ? track.resample(leg.start, leg.end, _kMaxLiftGapM, _kMaxLiftGapMs)
        : track.resample(leg.start, leg.end, _kMaxPisteGapM, _kMaxPisteGapMs);
    if (samples.length < 2) continue;
    if (leg.lift) {
      for (final l in resort.lifts) {
        final c = _matchLift(l, samples, track, plane);
        if (c == null) continue;
        out.add(BookletCheckin(
          kind: BookletKind.lift,
          itemId: l.id,
          sessionId: sessionId,
          runIndex: leg.index,
          tsMs: c,
        ));
      }
    } else {
      for (final p in resort.pistes) {
        final hit = _matchPiste(p, samples, track, plane);
        if (hit == null) continue;
        out.add(BookletCheckin(
          kind: BookletKind.piste,
          itemId: p.id,
          sessionId: sessionId,
          runIndex: leg.index,
          tsMs: hit.tsMs,
          maxSpeedMps: hit.maxSpeed,
          durationMs: _time(p, samples, track, plane, leg, pausesMs),
        ));
      }
    }
  }
  return out;
}

// ── Abschnitte ─────────────────────────────────────────────────────────────

class _Leg {
  _Leg(this.lift, this.index, this.start, this.end);
  final bool lift;
  final int index; // 1-basiert, getrennt für Abfahrten und Lifte
  int start, end;
}

/// Zerlegt den Tag in Liftfahrten und Abfahrten. Eine Abfahrt reicht von
/// Lift zu Lift: Eine Rast auf halber Strecke teilt sie nicht. Wurde ein Lift
/// nicht erkannt, trennt der Höhengewinn zwischen zwei Abfahrten.
///
/// Umgekehrt gehört alles zwischen zwei Abfahrten zu einer Bergfahrt: Bleibt
/// der Lift stehen, zerfällt er sonst in Stücke, die einzeln zu kurz sind.
/// Zwei Lifte hintereinander stecken dann im selben Abschnitt, jeder wird
/// trotzdem für sich an seiner Linie geprüft.
List<_Leg> _legs(SkiAnalysis ski, List<RoutePoint> pts) {
  final out = <_Leg>[];
  _Leg? down, up;
  var lastAlt = 0.0;
  var downs = 0, ups = 0, lastEnd = 0;
  for (final s in ski.segments) {
    if (s.kind == SkiSegmentKind.lift) {
      down = null;
      if (up == null) out.add(up = _Leg(true, ++ups, lastEnd, pts.length - 1));
    } else if (s.kind == SkiSegmentKind.downhill && s.runIndex != null) {
      final run = ski.runs[s.runIndex! - 1];
      up?.end = s.startPointIndex;
      up = null;
      if (down != null && run.startAltM < lastAlt + 25) {
        down.end = s.endPointIndex;
      } else {
        out.add(down = _Leg(false, ++downs, s.startPointIndex, s.endPointIndex));
      }
      lastAlt = run.endAltM;
      lastEnd = s.endPointIndex;
    }
  }
  for (final l in out) {
    final from = pts[l.start].tsMs - _kLegPadMs;
    final to = pts[l.end].tsMs + _kLegPadMs;
    while (l.start > 0 && pts[l.start - 1].tsMs >= from) {
      l.start--;
    }
    while (l.end + 1 < pts.length && pts[l.end + 1].tsMs <= to) {
      l.end++;
    }
  }
  return out;
}

// ── Spur ───────────────────────────────────────────────────────────────────

class _Sample {
  const _Sample(this.x, this.y, this.tMs, this.point, this.step);
  final double x, y;
  final double tMs;

  /// Index des GPS-Punkts, an dem dieser Schritt endet.
  final int point;

  /// Weg seit dem vorigen Schritt, negativ nach einer Lücke.
  final double step;
}

class _Track {
  _Track(this.pts, this.profile, MeterPlane plane)
      : xs = [for (final p in pts) plane.x(p.lng)],
        ys = [for (final p in pts) plane.y(p.lat)];

  final List<RoutePoint> pts;
  final List<SkiProfilePoint> profile;
  final List<double> xs, ys;

  double dist(int i, int j) {
    final dx = xs[j] - xs[i], dy = ys[j] - ys[i];
    return math.sqrt(dx * dx + dy * dy);
  }

  List<_Sample> resample(int start, int end, double maxGapM, int maxGapMs) {
    final out = <_Sample>[
      _Sample(xs[start], ys[start], pts[start].tsMs.toDouble(), start, -1),
    ];
    for (var i = start + 1; i <= end; i++) {
      final dt = pts[i].tsMs - pts[i - 1].tsMs;
      if (dt <= 0) continue;
      final d = dist(i - 1, i);
      // Im Stand kommen keine Punkte: lange Zeit bei wenig Weg ist keine Lücke.
      if (d > maxGapM || (dt > maxGapMs && d > 60)) {
        out.add(_Sample(xs[i], ys[i], pts[i].tsMs.toDouble(), i, -1));
        continue;
      }
      final n = math.max(1, (d / _kStepM).ceil());
      for (var k = 1; k <= n; k++) {
        final f = k / n;
        out.add(_Sample(
          xs[i - 1] + (xs[i] - xs[i - 1]) * f,
          ys[i - 1] + (ys[i] - ys[i - 1]) * f,
          pts[i - 1].tsMs + dt * f,
          i,
          d / n,
        ));
      }
    }
    return out;
  }
}

// ── Abdeckung einer Linie ──────────────────────────────────────────────────

/// Merkt sich, welche 15-m-Stücke einer Linie abgefahren wurden.
class _Bins {
  _Bins(this.length)
      : _hit = List<bool>.filled(math.max(1, (length / _kBinM).ceil()), false);
  final double length;
  final List<bool> _hit;

  void add(double from, double to) {
    final w = length / _hit.length;
    for (var i = math.max(0, (from / w - .5).ceil());
        i < _hit.length && (i + .5) * w <= to;
        i++) {
      _hit[i] = true;
    }
  }

  void clear() => _hit.fillRange(0, _hit.length, false);

  double covered([double from = 0, double? to]) {
    final w = length / _hit.length, hi = to ?? length;
    var n = 0;
    for (var i = 0; i < _hit.length; i++) {
      final m = (i + .5) * w;
      if (_hit[i] && m >= from && m <= hi) n++;
    }
    return n * w;
  }
}

class _Cover {
  _Cover(double length)
      : forward = _Bins(length),
        backward = _Bins(length);
  final _Bins forward, backward;
  int? firstF, lastF, firstB, lastB; // Index in samples
}

/// Fährt die Spur an der Linie entlang und ruft [onStep] für jedes Stück, das
/// im Korridor in einer Richtung vorankommt.
void _follow(
  MeterLine line,
  List<_Sample> samples,
  double corridor,
  void Function(int i, double from, double to) onStep,
) {
  OnLine? prev;
  double? hint;
  for (var i = 0; i < samples.length; i++) {
    final a = samples[i];
    if (a.step < 0) {
      prev = null;
      hint = null;
    }
    final cur = line.locate(a.x, a.y, corridor, hint: hint);
    if (cur != null && prev != null) {
      final ds = cur.s - prev.s;
      // Ein Schritt kann auf der Linie kaum weiter führen als auf dem Schnee.
      if (ds != 0 && ds.abs() <= a.step * 2.5 + 8) onStep(i, prev.s, cur.s);
    }
    prev = cur;
    if (cur != null) hint = cur.s;
  }
}

_Cover _cover(MeterLine line, List<_Sample> samples, double corridor) {
  final c = _Cover(line.length);
  _follow(line, samples, corridor, (i, from, to) {
    if (to > from) {
      c.forward.add(from, to);
      c.firstF ??= i - 1;
      c.lastF = i;
    } else {
      c.backward.add(to, from);
      c.firstB ??= i - 1;
      c.lastB = i;
    }
  });
  return c;
}

/// Abgedeckter Weg im Verhältnis zum Hauptweg ([paths] beginnt mit ihm). Es
/// zählt der beste durchgehende Weg, also auch eine Variante; der Hauptweg
/// bleibt aber das Maß, damit eine kurze Variante allein nicht reicht. Oder
/// alle Teilstücke zusammen im Verhältnis zur Gesamtlänge.
double _share(
    List<List<int>> paths, List<double> lengths, double Function(int) hit) {
  double len(Iterable<int> p) => p.fold(0, (a, i) => a + lengths[i]);
  double got(Iterable<int> p) => p.fold(0, (a, i) => a + hit(i));
  final all = [for (var i = 0; i < lengths.length; i++) i];
  final main = len(paths.first), total = len(all);
  if (main <= 0) return 0;
  return paths.fold(
      got(all) / total, (best, p) => math.max(best, got(p) / main));
}

double? _altAt(_Track t, int point) => t.profile[point].altM;

({int tsMs, double? maxSpeed})? _matchPiste(ResortPiste p,
    List<_Sample> samples, _Track track, MeterPlane plane) {
  final lines = [for (final l in p.lines) MeterLine(l, plane)];
  if (!lines.any((l) => samples.any((s) => l.near(s.x, s.y, kPisteCorridorM)))) {
    return null;
  }
  final cover = [for (final l in lines) _cover(l, samples, kPisteCorridorM)];
  final lengths = [for (final l in lines) l.length];
  var back = false;
  if (_share(p.paths, lengths, (i) => cover[i].forward.covered()) <
      kMinPisteCoverage) {
    if (_share(p.paths, lengths, (i) => cover[i].backward.covered()) <
        kMinPisteCoverage) {
      return null;
    }
    back = true;
  }
  int? first, last;
  for (final c in cover) {
    final a = back ? c.firstB : c.firstF, b = back ? c.lastB : c.lastF;
    if (a != null) first = first == null ? a : math.min(first, a);
    if (b != null) last = last == null ? b : math.max(last, b);
  }
  if (first == null || last == null) return null;
  if (back) {
    // Gegen die gezeichnete Richtung zählt nur, wenn es wirklich bergab ging:
    // Dann ist die Linie in der Karte verkehrt herum eingetragen.
    final a = _altAt(track, samples[first].point);
    final b = _altAt(track, samples[last].point);
    final way = samples
        .sublist(first + 1, last + 1)
        .fold<double>(0, (sum, s) => sum + math.max(0, s.step));
    if (a == null || b == null || a - b < math.max(5, way * 0.04)) return null;
  }

  // Tempo nur von Punkten, die auf dieser Piste liegen.
  final speeds = <double>[];
  var prevPoint = -1;
  for (var i = first; i <= last; i++) {
    final s = samples[i];
    if (s.point == prevPoint) continue;
    prevPoint = s.point;
    final x = track.xs[s.point], y = track.ys[s.point];
    final v = track.profile[s.point].speedMps;
    if (v == null || v <= 0) continue;
    if (lines.any((l) => l.locate(x, y, kPisteCorridorM) != null)) {
      speeds.add(v);
    }
  }
  return (tsMs: samples[first].tMs.round(), maxSpeed: robustPeakSpeed(speeds));
}

int? _matchLift(
    ResortLift l, List<_Sample> samples, _Track track, MeterPlane plane) {
  final lines = [for (final e in l.lines) MeterLine(e, plane)];
  final cover = [for (final e in lines) _cover(e, samples, kLiftCorridorM)];
  final lengths = [for (final e in lines) e.length];
  final all = [for (var i = 0; i < lines.length; i++) i];
  for (final back in [false, true]) {
    final share = _share([all], lengths,
        (i) => (back ? cover[i].backward : cover[i].forward).covered());
    if (share < kMinLiftCoverage) continue;
    int? first, last;
    for (final c in cover) {
      final a = back ? c.firstB : c.firstF, b = back ? c.lastB : c.lastF;
      if (a != null) first = first == null ? a : math.min(first, a);
      if (b != null) last = last == null ? b : math.max(last, b);
    }
    final a = _altAt(track, samples[first!].point);
    final b = _altAt(track, samples[last!].point);
    if (a != null && b != null && b - a >= 5) return samples[first].tMs.round();
  }
  return null;
}

// ── Bestzeit ───────────────────────────────────────────────────────────────

/// Zeit von der Start- bis zur Ziellinie in Millisekunden, `null` wenn die
/// Messstrecke nicht komplett und lückenlos gefahren wurde (A9).
int? _time(ResortPiste p, List<_Sample> samples, _Track track,
    MeterPlane plane, _Leg leg, List<(int, int)> pauses) {
  final geo = p.timedLine;
  if (geo == null) return null;
  final line = MeterLine(geo, plane);
  final len = line.length;
  int? best;
  for (final back in [false, true]) {
    // Bei verkehrt herum gezeichneter Linie laufen die Tore andersherum.
    final from = len * kTimeGateFrom, to = len * kTimeGateTo;
    final bins = _Bins(len);
    // Wer gleich hinter der Startlinie steht, zittert im GPS darüber hin und
    // her. Neu gestartet wird erst, wenn man wirklich wieder oben war.
    final rearm = from - math.min(15, from / 2);
    var ready = true;
    double? start;
    double cross(int i, double a, double b, double gate) {
      final t0 = samples[i - 1].tMs, t1 = samples[i].tMs;
      return t0 + (t1 - t0) * ((gate - a) / (b - a));
    }

    _follow(line, samples, kPisteCorridorM, (i, sa, sb) {
      final a = back ? len - sa : sa, b = back ? len - sb : sb;
      if (math.min(a, b) <= rearm || a > from + 50) ready = true;
      if (b <= a) return;
      if (a < from && b >= from && (ready || start == null)) {
        start = cross(i, a, b, from);
        ready = false;
        bins.clear();
      }
      if (start == null) return;
      bins.add(a, b);
      if (a < to && b >= to) {
        final end = cross(i, a, b, to);
        if (bins.covered(from, to) >= (to - from) * kMinTimedCoverage &&
            !_broken(track, leg, start!, end, pauses)) {
          final ms = (end - start!).round();
          final plausible = (to - from) / (ms / 1000) <= kSkiMaxPlausibleSpeedMps;
          if (ms > 0 && plausible && (best == null || ms < best!)) best = ms;
        }
        start = null;
      }
    });
    if (best != null) return best;
  }
  return null;
}

/// Fehlt zwischen Start und Ziel ein Stück Aufzeichnung? Eine Lücke hat mehr
/// als 10 s **und** mehr als 60 m; Stehenbleiben erzeugt nur Zeit ohne Weg.
bool _broken(_Track track, _Leg leg, double start, double end,
    List<(int, int)> pauses) {
  for (final (a, b) in pauses) {
    if (a < end && b > start) return true;
  }
  for (var i = leg.start + 1; i <= leg.end; i++) {
    final t0 = track.pts[i - 1].tsMs, t1 = track.pts[i].tsMs;
    if (t1 <= start || t0 >= end) continue;
    if (t1 - t0 > 10000 && track.dist(i - 1, i) > 60) return true;
  }
  return false;
}
