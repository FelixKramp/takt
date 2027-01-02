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

import 'package:collection/collection.dart' show IterableExtension;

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

/// Erst so viele Höhenmeter in die andere Richtung machen aus einer Abfahrt
/// eine Bergfahrt und umgekehrt.
const double kTurnM = 25;

/// Oben und unten ragen die Abschnitte über den Umkehrpunkt hinaus, solange
/// die Höhe so nah an ihm bleibt. Auf einer Rast am Gipfel lässt sich nicht
/// sagen, wo genau die Abfahrt beginnt.
const double _kTurnFlatM = 10;
const int _kCalmMs = 3000;

/// Wer in so langer Zeit nicht weiter kommt, steht.
const int _kStandMs = 20000;
const double _kStandM = 15;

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
  final edits = telemetry?.edits ?? const <SkiEdit>[];
  final track = _Track(points, ski.profile, plane, edits);
  final legs = _legsWithEdits(points, ski, edits);
  final out = <BookletCheckin>[];

  for (final leg in legs) {
    final samples = leg.lift
        ? track.resample(leg.start, leg.end, _kMaxLiftGapM, _kMaxLiftGapMs,
            SkiSegmentKind.lift)
        : track.resample(leg.start, leg.end, _kMaxPisteGapM, _kMaxPisteGapMs,
            SkiSegmentKind.downhill);
    if (samples.length < 2) continue;
    if (leg.lift) {
      for (final l in resort.lifts) {
        final c = _matchLift(l, samples, track, plane, forced: leg.forced);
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
        final time = _time(p, samples, track, plane, leg, pausesMs, hit.back);
        out.add(BookletCheckin(
          kind: BookletKind.piste,
          itemId: p.id,
          sessionId: sessionId,
          runIndex: leg.index,
          tsMs: _departure(samples, hit.first, time?.startMs),
          maxSpeedMps: hit.maxSpeed,
          durationMs: time?.ms,
        ));
      }
    }
  }
  return out;
}

// ── Abschnitte ─────────────────────────────────────────────────────────────

class _Leg {
  _Leg(this.lift, this.index, this.start, this.end, {this.forced = false});
  final bool lift;
  final int index; // 1-basiert, getrennt für Abfahrten und Lifte
  final bool forced;
  int start, end;
}

/// Feature 25 (K1): Wurde ein Abschnitt von Hand auf Abfahrt oder Lift
/// umgestellt, gilt er im Sammelheft statt der durch Höhenumkehr zerstückelten
/// Auto-Abschnitte (und auch für flache Verbindungsgondeln).
List<_Leg> _legsWithEdits(
    List<RoutePoint> pts, SkiAnalysis ski, List<SkiEdit> edits) {
  final auto = _legs(pts, ski.profile);
  if (edits.every((e) => e.deletes)) return auto;
  final forced = <_Leg>[];
  for (final s in ski.segments) {
    if (s.kind != SkiSegmentKind.downhill && s.kind != SkiSegmentKind.lift) {
      continue;
    }
    final touched = edits.any((e) =>
        !e.deletes &&
        e.kind == s.kind &&
        e.fromMs <= s.endTsMs &&
        e.toMs >= s.startTsMs);
    if (touched) {
      forced.add(_Leg(s.kind == SkiSegmentKind.lift, 0, s.startPointIndex,
          s.endPointIndex,
          forced: true));
    }
  }
  if (forced.isEmpty) return auto;
  // Unberührte Teile eines Auto-Legs behalten (N2): nur der von einem
  // erzwungenen Abschnitt derselben Art abgedeckte Bereich wird ausgeschnitten.
  final merged = <_Leg>[...forced];
  for (final l in auto) {
    var pieces = <(int, int)>[(l.start, l.end)];
    for (final f in forced) {
      if (f.lift != l.lift) continue;
      pieces = [
        for (final (a, b) in pieces)
          if (b < f.start || a > f.end)
            (a, b)
          else ...[
            if (a < f.start - 1) (a, f.start - 1),
            if (b > f.end + 1) (f.end + 1, b),
          ],
      ];
    }
    for (final (a, b) in pieces) {
      merged.add(_Leg(l.lift, 0, a, b));
    }
  }
  merged.sort((a, b) => a.start.compareTo(b.start));
  var ups = 0, downs = 0;
  return [
    for (final l in merged)
      _Leg(l.lift, l.lift ? ++ups : ++downs, l.start, l.end, forced: l.forced),
  ];
}

/// Zerlegt den Tag an den Umkehrpunkten der Höhe in Berg- und Abfahrten.
///
/// Nur die Höhe entscheidet, nicht Tempo oder Pausen: Eine Rast, ein Lift, der
/// stehen bleibt, oder ein kurzer Gegenanstieg teilen einen Abschnitt nicht.
/// Zwei Lifte hintereinander stecken im selben Abschnitt, jeder wird trotzdem
/// für sich an seiner Linie geprüft.
List<_Leg> _legs(List<RoutePoint> pts, List<SkiProfilePoint> profile) {
  final alt = _calmAltitudes(pts, profile);
  if (alt == null) return const [];
  // Umkehrpunkte: abwechselnd Tal und Gipfel. [dir] > 0 heißt bergauf.
  final turns = <int>[];
  var lo = 0, hi = 0, dir = 0;
  for (var i = 1; i < alt.length; i++) {
    if (dir >= 0 && alt[i] > alt[hi]) hi = i;
    if (dir <= 0 && alt[i] < alt[lo]) lo = i;
    if (dir >= 0 && alt[hi] - alt[i] >= kTurnM) {
      turns.add(hi);
      dir = -1;
      lo = i;
    } else if (dir <= 0 && alt[i] - alt[lo] >= kTurnM) {
      turns.add(lo);
      dir = 1;
      hi = i;
    }
  }
  if (dir == 0) return const [];
  turns.add(dir > 0 ? hi : lo);

  final out = <_Leg>[];
  var ups = 0, downs = 0;
  for (var k = 1; k < turns.length; k++) {
    final a = turns[k - 1], b = turns[k];
    var start = k > 1 ? turns[k - 2] : 0;
    while ((alt[start] - alt[a]).abs() > _kTurnFlatM) {
      start++;
    }
    var end = k + 1 < turns.length ? turns[k + 1] : alt.length - 1;
    while ((alt[end] - alt[b]).abs() > _kTurnFlatM) {
      end--;
    }
    final lift = alt[b] > alt[a];
    out.add(_Leg(lift, lift ? ++ups : ++downs, start, end));
  }
  return out;
}

/// Höhe, über ein paar Sekunden gemittelt, gegen das Zittern der GPS-Höhe.
/// Mehr würde die Spitzen kurzer Pisten kappen.
List<double>? _calmAltitudes(
    List<RoutePoint> pts, List<SkiProfilePoint> profile) {
  final raw = <double>[];
  for (final p in profile) {
    final a = p.altM;
    if (a == null) return null;
    raw.add(a);
  }
  final out = <double>[];
  var from = 0, to = 0;
  var sum = 0.0;
  for (var i = 0; i < raw.length; i++) {
    while (to < raw.length && pts[to].tsMs <= pts[i].tsMs + _kCalmMs) {
      sum += raw[to++];
    }
    while (pts[from].tsMs < pts[i].tsMs - _kCalmMs) {
      sum -= raw[from++];
    }
    out.add(sum / (to - from));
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
  _Track(this.pts, this.profile, MeterPlane plane, this.edits)
      : xs = [for (final p in pts) plane.x(p.lng)],
        ys = [for (final p in pts) plane.y(p.lat)];

  final List<RoutePoint> pts;
  final List<SkiProfilePoint> profile;
  final List<double> xs, ys;
  final List<SkiEdit> edits;

  /// Feature 25 (B2): Von Hand zu etwas anderem erklärt, zählt hier nicht.
  bool _out(int i, SkiSegmentKind as) =>
      (edits.lastWhereOrNull((e) => e.covers(pts[i].tsMs))?.kind ?? as) != as;

  /// Zwischen den beiden Punkten wurde etwas gelöscht.
  bool _cut(int a, int b) => edits.any(
      (e) => e.deletes && e.fromMs > pts[a].tsMs && e.toMs < pts[b].tsMs);

  double dist(int i, int j) {
    final dx = xs[j] - xs[i], dy = ys[j] - ys[i];
    return math.sqrt(dx * dx + dy * dy);
  }

  List<_Sample> resample(
      int start, int end, double maxGapM, int maxGapMs, SkiSegmentKind as) {
    final out = <_Sample>[];
    var fresh = true;
    for (var i = start; i <= end; i++) {
      if (edits.isNotEmpty && _out(i, as)) {
        fresh = true;
        continue;
      }
      final dt = i == start ? 1 : pts[i].tsMs - pts[i - 1].tsMs;
      if (dt <= 0) continue;
      final d = fresh ? 0.0 : dist(i - 1, i);
      // Im Stand kommen keine Punkte: lange Zeit bei wenig Weg ist keine Lücke.
      if (fresh ||
          d > maxGapM ||
          (dt > maxGapMs && d > 60) ||
          edits.isNotEmpty && _cut(i - 1, i)) {
        fresh = false;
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

/// Was die Spur in einer Richtung von einer Linie abgefahren hat.
class _Way {
  _Way(double length) : bins = _Bins(length);
  final _Bins bins;

  /// Schritt (Index der Spur) und Weg auf der Linie in Fahrtrichtung.
  final steps = <(int, double)>[];

  /// Wo es wirklich losging. Wer lange an der Talstation steht, zittert im GPS
  /// am Anfang der Linie herum; das ist noch keine Fahrt.
  int? get first {
    if (steps.isEmpty) return null;
    final low = steps.map((e) => e.$2).reduce(math.min);
    final goal = low + math.min(100, bins.length * .3);
    var k = steps.indexWhere((e) => e.$2 >= goal);
    if (k < 0) k = 0;
    while (k > 0 && steps[k].$2 > low + 25) {
      k--;
    }
    return math.max(0, steps[k].$1 - 1);
  }

  int? get last => steps.isEmpty ? null : steps.last.$1;
}

class _Cover {
  _Cover(double length)
      : forward = _Way(length),
        backward = _Way(length);
  final _Way forward, backward;
  _Way way(bool back) => back ? backward : forward;
}

/// Fährt die Spur an der Linie entlang und ruft [onStep] für jedes Stück, das
/// im Korridor in einer Richtung vorankommt.
void _follow(
  MeterLine line,
  List<_Sample> samples,
  double corridor,
  void Function(int i, double from, double to, double beside) onStep,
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
      if (ds != 0 && ds.abs() <= a.step * 2.5 + 8) {
        onStep(i, prev.s, cur.s, cur.d);
      }
    }
    prev = cur;
    if (cur != null) hint = cur.s;
  }
}

/// Gleicht alle [lines] einer Piste oder eines Lifts ab. [nearest] bekommt
/// zusätzlich jeden Schritt nur für die Linie, der er am nächsten kam: So
/// lassen sich Teilstücke addieren, ohne parallele doppelt zu zählen.
({List<_Cover> all, List<_Cover> nearest}) _cover(
    List<MeterLine> lines, List<_Sample> samples, double corridor) {
  final all = [for (final l in lines) _Cover(l.length)];
  final nearest = [for (final l in lines) _Cover(l.length)];
  final best =
      List<(double, int, double, double)?>.filled(samples.length, null);
  for (var k = 0; k < lines.length; k++) {
    final len = lines[k].length;
    _follow(lines[k], samples, corridor, (i, from, to, beside) {
      final back = to < from;
      all[k].way(back)
        ..bins.add(math.min(from, to), math.max(from, to))
        ..steps.add((i, back ? len - to : to));
      final b = best[i];
      if (b == null || beside < b.$1) best[i] = (beside, k, from, to);
    });
  }
  for (final b in best) {
    if (b == null) continue;
    final (_, k, from, to) = b;
    nearest[k]
        .way(to < from)
        .bins
        .add(math.min(from, to), math.max(from, to));
  }
  return (all: all, nearest: nearest);
}

(int, int)? _span(List<_Cover> cover, bool back) {
  int? first, last;
  for (final c in cover) {
    final w = c.way(back), a = w.first, b = w.last;
    if (a == null || b == null) continue;
    first = first == null ? a : math.min(first, a);
    last = last == null ? b : math.max(last, b);
  }
  return first == null || last == null ? null : (first, last);
}

double? _altAt(_Track t, int point) => t.profile[point].altM;

/// Abgefahrene Meter im Verhältnis zum Hauptweg ([ResortPiste.paths] beginnt
/// mit ihm). Es zählt, was auf der ganzen Piste zusammenkommt, also auch auf
/// einer Variante. Der Hauptweg bleibt das Maß, damit eine kurze Abzweigung
/// allein nicht reicht.
double _pisteShare(ResortPiste p, List<MeterLine> lines,
    ({List<_Cover> all, List<_Cover> nearest}) cover, bool back) {
  double sum(Iterable<int> path, double Function(int) f) =>
      path.fold(0, (a, i) => a + f(i));
  final main = sum(p.paths.first, (i) => lines[i].length);
  if (main <= 0) return 0;
  return p.paths.fold(
      sum(Iterable.generate(lines.length),
              (i) => cover.nearest[i].way(back).bins.covered()) /
          main,
      (best, path) => math.max(
          best, sum(path, (i) => cover.all[i].way(back).bins.covered()) / main));
}

({int first, double? maxSpeed, bool back})? _matchPiste(ResortPiste p,
    List<_Sample> samples, _Track track, MeterPlane plane) {
  final lines = [for (final l in p.lines) MeterLine(l, plane)];
  if (!lines.any((l) => samples.any((s) => l.near(s.x, s.y, kPisteCorridorM)))) {
    return null;
  }
  final cover = _cover(lines, samples, kPisteCorridorM);
  final back = _pisteShare(p, lines, cover, false) < kMinPisteCoverage;
  if (back && _pisteShare(p, lines, cover, true) < kMinPisteCoverage) {
    return null;
  }
  final span = _span(cover.all, back);
  if (span == null) return null;
  final (first, last) = span;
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
  final peak = HeldPeak();
  var prevPoint = -1;
  for (var i = first; i <= last; i++) {
    final s = samples[i];
    if (s.point == prevPoint) continue;
    prevPoint = s.point;
    final x = track.xs[s.point], y = track.ys[s.point];
    final v = track.profile[s.point].speedMps;
    if (v != null &&
        lines.any((l) => l.locate(x, y, kPisteCorridorM) != null)) {
      peak.add(track.pts[s.point].tsMs, v);
    } else {
      peak.cut();
    }
  }
  return (first: first, maxSpeed: peak.best, back: back);
}

/// Wann es wirklich losging: nach dem letzten Stehen vor der Startlinie
/// ([gateMs]). Manche Piste beginnt in der Karte schon vor der Bergstation oder
/// vor einem Abzweig, dann läge die Uhrzeit sonst vor der Rast. Ohne
/// Zeitmessung gilt das auf den ersten 150 m.
int _departure(List<_Sample> s, int first, double? gateMs) {
  double dist(int a, int b) =>
      math.sqrt(math.pow(s[a].x - s[b].x, 2) + math.pow(s[a].y - s[b].y, 2));
  var start = first, from = first;
  for (var i = first + 1; i < s.length; i++) {
    if (gateMs == null ? dist(first, i) > 150 : s[i].tMs > gateMs) break;
    while (s[i].tMs - s[from + 1].tMs >= _kStandMs) {
      from++;
    }
    if (s[i].tMs - s[from].tMs >= _kStandMs && dist(from, i) <= _kStandM) {
      start = i;
    }
  }
  return s[start].tMs.round();
}

int? _matchLift(
    ResortLift l, List<_Sample> samples, _Track track, MeterPlane plane,
    {bool forced = false}) {
  final lines = [for (final e in l.lines) MeterLine(e, plane)];
  final cover = _cover(lines, samples, kLiftCorridorM).all;
  final total = lines.fold<double>(0, (a, e) => a + e.length);
  for (final back in [false, true]) {
    final got =
        cover.fold<double>(0, (a, c) => a + c.way(back).bins.covered());
    final span = _span(cover, back);
    if (span == null || got < total * kMinLiftCoverage) continue;
    if (forced) return samples[span.$1].tMs.round();
    final a = _altAt(track, samples[span.$1].point);
    final b = _altAt(track, samples[span.$2].point);
    if (a != null && b != null && b - a >= 5) {
      return samples[span.$1].tMs.round();
    }
  }
  return null;
}

// ── Bestzeit ───────────────────────────────────────────────────────────────

/// Zeit von der Start- bis zur Ziellinie in Millisekunden und wann sie begann,
/// `null` wenn die Messstrecke nicht komplett und lückenlos gefahren wurde (A9).
({int ms, double startMs})? _time(
    ResortPiste p,
    List<_Sample> samples,
    _Track track,
    MeterPlane plane,
    _Leg leg,
    List<(int, int)> pauses,
    bool back) {
  final geo = p.timedLine;
  if (geo == null) return null;
  final line = MeterLine(geo, plane);
  final len = line.length;
  ({int ms, double startMs})? best;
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

  _follow(line, samples, kPisteCorridorM, (i, sa, sb, _) {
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
        if (ms > 0 && plausible && (best == null || ms < best!.ms)) {
          best = (ms: ms, startMs: start!);
        }
      }
      start = null;
    }
  });
  return best;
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
