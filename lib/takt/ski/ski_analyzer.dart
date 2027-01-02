// Feature 21 – Reine Ski-/Snowboard-Analyse aus GPS-Punkten, Band-Puls und
// optionalen Handy-Bewegungssensoren (Gyroskop, Beschleunigung, Barometer).
//
// Strikte Ehrlichkeit:
//   - Ohne Höhe keine erfundenen Abfahrten / Höhenmeter.
//   - Ohne Bewegungssensoren keine Kurvenradien / G-Kräfte / Sprünge.
//   - Einzelne GPS-Ausreißer treiben nie die Höchstgeschwindigkeit nach oben.

import 'dart:math' as math;

import 'package:collection/collection.dart' show IterableExtension;

import '../../gps/route_math.dart' as rmath;
import '../../gps/route_models.dart';
import 'ski_models.dart';

/// Analysiert eine Ski-/Snowboard-Route rein funktional.
/// Gibt `null` zurück, wenn weniger als 2 GPS-Punkte vorliegen.
///
/// Stehen in [telemetry] Korrekturen (Feature 25, B2), dürfen gelöschte Zeiten
/// in [points] nicht mehr vorkommen, siehe `keptPoints`.
SkiAnalysis? analyzeSkiSession({
  required List<RoutePoint> points,
  List<HrSample> hr = const [],
  SkiTelemetryData? telemetry,
}) {
  if (points.length < 2) return null;
  final edits = telemetry?.edits ?? const <SkiEdit>[];
  assert(edits.isEmpty || !points.any((p) => telemetry!.deleted(p.tsMs)));

  // Hier wurde davor etwas gelöscht: Nichts reicht über die Stelle hinweg.
  final cuts = [
    for (var i = 0; i < points.length; i++)
      i > 0 &&
          edits.any((e) =>
              e.deletes &&
              e.fromMs > points[i - 1].tsMs &&
              e.toMs < points[i].tsMs),
  ];

  // 1) Schrittweiten mit Ski-Tempo-Limit (45 m/s) und GPS-Lücken.
  final (:segDists, :gaps) = _steps(points, cuts);

  // 2) Höhenreihe auflösen (Barometer bevorzugt, sonst geglättete GPS-Höhe).
  // Lift und Abfahrt trennt die durchgehend geglättete Reihe: Setzt das GPS in
  // der Gondel immer wieder aus, wäre sonst jedes Stück ein eigener Lift. Alles
  // Gezeigte glättet nie über eine Lücke, sonst entstünde dort ein Steilstück.
  final (:raw, :window, :source) = _resolveAltitudes(points, telemetry);
  final alts =
      raw == null ? null : _smoothAltitudes(raw, window, gaps: gaps);

  // 3) Geschwindigkeit pro Punkt (Doppler bevorzugt, sonst 2-Punkt-Fallback),
  // erst waagerecht, dann mit der Höhe (Feature 25, A2).
  final flat = _resolveSpeeds(points);
  final tilt = _tilts(points, alts, segDists, gaps);
  final speeds = [
    for (var i = 0; i < flat.length; i++)
      flat[i] == null ? null : flat[i]! * tilt[i],
  ];
  final lens = [
    for (var i = 0; i < segDists.length; i++) segDists[i] * tilt[i],
  ];
  final totalDist = lens.fold(0.0, (a, b) => a + b);

  // 4) Segmentierung: Abfahrt / Lift / Pause, jedes Stück zwischen zwei
  // gelöschten Zeiten für sich.
  final mergedSegments = <_RawSeg>[];
  for (var a = 0, b = 1; b <= points.length; b++) {
    if (b < points.length && !cuts[b]) continue;
    mergedSegments.addAll(_segmentsOf(
      points.sublist(a, b),
      raw == null ? null : _smoothAltitudes(raw.sublist(a, b), window),
      segDists.sublist(a, b),
      flat.sublist(a, b),
      edits,
    ).map((s) => s.shift(a)));
    a = b;
  }

  // 5) Gültige Abfahrten & Lifte zählen und Run-Objekte bauen.
  final runs = <SkiRun>[];
  final finalSegments = <SkiSegment>[];
  final pointRunIndex = List<int?>.filled(points.length, null);
  final finalPointKinds = List<SkiSegmentKind>.filled(
      points.length, SkiSegmentKind.pause);

  var liftCount = 0;
  var downhillDist = 0.0;
  var liftDist = 0.0;
  var downhillSec = 0;
  var liftSec = 0;
  var totalVertDrop = 0.0;
  var totalAscent = 0.0;
  int seconds(_RawSeg s) =>
      ((points[s.end].tsMs - points[s.start].tsMs) / 1000).round();

  for (final seg in mergedSegments) {
    for (var i = seg.start; i <= seg.end; i++) {
      finalPointKinds[i] = seg.kind;
    }
    var dist = 0.0;
    for (var i = seg.start + 1; i <= seg.end; i++) {
      dist += lens[i];
    }
    int? runIdx;
    var delta = seg.elevDelta;
    if (seg.kind == SkiSegmentKind.downhill && alts != null) {
      runIdx = runs.length + 1;
      final run = _buildRun(
        index: runIdx,
        start: seg.start,
        end: seg.end,
        pauseMs: seg.pauseMs,
        points: points,
        alts: alts,
        speeds: speeds,
        segDists: segDists,
        lengthM: dist,
        gaps: gaps,
        hr: hr,
        telemetry: telemetry,
      );
      runs.add(run);
      downhillDist += dist;
      downhillSec += run.durationSec;
      totalVertDrop += run.verticalDropM;
      delta = -run.verticalDropM;
      for (var i = seg.start; i <= seg.end; i++) {
        pointRunIndex[i] = runIdx;
      }
    } else if (seg.kind == SkiSegmentKind.lift) {
      liftCount++;
      liftDist += dist;
      liftSec += seconds(seg);
      totalAscent += math.max(0, seg.elevDelta);
    }
    finalSegments.add(SkiSegment(
      kind: seg.kind,
      startPointIndex: seg.start,
      endPointIndex: seg.end,
      startTsMs: points[seg.start].tsMs,
      endTsMs: points[seg.end].tsMs,
      distanceM: dist,
      elevationDeltaM: delta,
      runIndex: runIdx,
    ));
  }
  // Pause ist, was weder Fahrt noch Lift war. Fehlt das GPS, während man
  // weiterkam, weiß niemand, was das war: Diese Zeit zählt nirgends.
  var lostMs = 0;
  for (var i = 1; i < points.length; i++) {
    if (cuts[i] ||
        gaps[i] &&
            finalPointKinds[i] == SkiSegmentKind.pause &&
            points[i].tsMs - points[i - 1].tsMs > 60000) {
      lostMs += points[i].tsMs - points[i - 1].tsMs;
    }
  }
  final pauseSec = math.max(
      0,
      (points.last.tsMs - points.first.tsMs - lostMs) ~/ 1000 -
          downhillSec -
          liftSec);

  // 6) Gesamt-Geschwindigkeiten (nur aus Abfahrten; Fallback auf alle Punkte,
  // wenn noch keine Höhe für Run-Erkennung vorhanden war).
  double? maxSpeed;
  double? avgDownhillSpeed;
  if (runs.isNotEmpty) {
    // Die schnellste Abfahrt, nicht das Maximum über ihre Grenzen hinweg.
    final tops = [
      for (final r in runs)
        if (r.maxSpeedMps != null) r.maxSpeedMps!,
    ];
    if (tops.isNotEmpty) maxSpeed = tops.reduce(math.max);
    if (downhillSec > 0 && downhillDist > 0) {
      avgDownhillSpeed = downhillDist / downhillSec;
    }
  } else if (alts == null) {
    // Keine Höheninfos: wir können Lifte nicht trennen, aber das gemessene
    // Tempo über die Strecke ehrlich ausweisen.
    maxSpeed = _peak(points, speeds, 0, points.length - 1);
  }

  // 7) Gipfel / Tal & Gesamt-Gefälle
  double? maxAlt, minAlt;
  if (alts != null && alts.isNotEmpty) {
    maxAlt = alts.reduce(math.max);
    minAlt = alts.reduce(math.min);
  }

  double? avgSlopeDeg, maxSlopeDeg;
  if (runs.isNotEmpty) {
    final slopes = [for (final r in runs) if (r.maxSlopeDeg != null) r.maxSlopeDeg!];
    if (slopes.isNotEmpty) maxSlopeDeg = slopes.reduce(math.max);
    final flatDist = [
      for (var i = 1; i < points.length; i++)
        if (pointRunIndex[i] != null && pointRunIndex[i] == pointRunIndex[i - 1])
          segDists[i],
    ].fold(0.0, (a, b) => a + b);
    if (flatDist > 0 && totalVertDrop > 0) {
      avgSlopeDeg = math.atan2(totalVertDrop, flatDist) * 180.0 / math.pi;
    }
  }

  // 8) Profilreihe für die interaktive Grafik
  final pulse = _pulseAt(points, hr);
  // Kein Punkt zeigt mehr als das Höchsttempo seiner Abfahrt. Knapp darüber ist
  // es dieselbe Spitze, weit darüber ein GPS-Sprung. Gibt es für eine Abfahrt
  // gar kein gehaltenes Tempo (`top == null`), zählen ungehaltene Einzelwerte
  // dort ebenfalls nicht (N1).
  double? shown(int i) {
    final v = speeds[i], run = pointRunIndex[i];
    final top = run == null ? maxSpeed : runs[run - 1].maxSpeedMps;
    if (v == null) return null;
    if (top == null) {
      return run != null || alts == null ? null : v;
    }
    if (v <= top) return v;
    return v <= top * 1.15 ? top : null;
  }

  final profile = <SkiProfilePoint>[
    for (var i = 0; i < points.length; i++)
      SkiProfilePoint(
        tsMs: points[i].tsMs,
        altM: alts?[i],
        speedMps: shown(i),
        kind: finalPointKinds[i],
        runIndex: pointRunIndex[i],
        lat: points[i].lat,
        lng: points[i].lng,
        stepM: segDists[i],
        lengthM: lens[i],
        gap: gaps[i],
        hr: pulse[i],
      ),
  ];

  // 9) Bewegungssensor-Auswertung (nur wenn echte IMU-Daten vorliegen)
  final motion = _buildMotionSummary(
    telemetry,
    runs,
    startTsMs: points.first.tsMs,
    endTsMs: points.last.tsMs,
  );

  return SkiAnalysis(
    runs: List<SkiRun>.unmodifiable(runs),
    segments: List<SkiSegment>.unmodifiable(finalSegments),
    profile: List<SkiProfilePoint>.unmodifiable(profile),
    altitudeSource: source,
    liftCount: liftCount,
    totalVerticalDropM: alts == null ? null : totalVertDrop,
    totalAscentM: alts == null ? null : totalAscent,
    downhillDistanceM: downhillDist,
    liftDistanceM: liftDist,
    totalDistanceM: totalDist,
    maxSpeedMps: maxSpeed,
    avgDownhillSpeedMps: avgDownhillSpeed,
    maxAltM: maxAlt,
    minAltM: minAlt,
    avgSlopeDeg: avgSlopeDeg,
    maxSlopeDeg: maxSlopeDeg,
    downhillSec: downhillSec,
    liftSec: liftSec,
    pauseSec: pauseSec,
    motion: motion,
  );
}

// ── Höhen-Auflösung ────────────────────────────────────────────────────────

/// Höhe je Punkt, noch ungeglättet, und wie breit sie zu glätten ist.
({List<double>? raw, int window, SkiAltitudeSource source}) _resolveAltitudes(
  List<RoutePoint> pts,
  SkiTelemetryData? telemetry,
) {
  final gpsRaw = [for (final p in pts) p.alt];
  final validGps = [for (final a in gpsRaw) if (a != null && a.isFinite) a];

  // Barometer bevorzugen, wenn genügend Samples im Zeitfenster liegen.
  final baro = telemetry == null
      ? const <SkiSecondSample>[]
      : [
          for (final s in telemetry.samples)
            if (s.baroDeltaM != null && s.baroDeltaM!.isFinite) s,
        ];

  if (baro.length >= 2 && validGps.isNotEmpty) {
    final matched = <double?>[];
    final offsets = <double>[];
    var bi = 0;
    for (var i = 0; i < pts.length; i++) {
      final t = pts[i].tsMs;
      while (bi + 1 < baro.length &&
          (baro[bi + 1].tsMs - t).abs() <= (baro[bi].tsMs - t).abs()) {
        bi++;
      }
      if ((baro[bi].tsMs - t).abs() <= 15000) {
        final b = baro[bi].baroDeltaM!;
        matched.add(b);
        if (gpsRaw[i] != null && gpsRaw[i]!.isFinite) {
          offsets.add(gpsRaw[i]! - b);
        }
      } else {
        matched.add(null);
      }
    }
    final coverage =
        matched.where((e) => e != null).length / pts.length;
    // Plausibilitätsprüfung: ein eingefrorenes / dicht verpacktes / virtuelles
    // Barometer (Spanne < 3 m während GPS ≥ 20 m Höhenänderung zeigt) darf die
    // echte GPS-Höhe niemals plattbügeln.
    final baroVals = [for (final v in matched) ?v];
    final baroSpan = baroVals.length >= 2
        ? baroVals.reduce(math.max) - baroVals.reduce(math.min)
        : 0.0;
    final gpsSpan = validGps.length >= 2
        ? validGps.reduce(math.max) - validGps.reduce(math.min)
        : 0.0;
    final baroPlausible = !(gpsSpan >= 20.0 && baroSpan < 3.0);
    if (coverage >= 0.6 && offsets.isNotEmpty && baroPlausible) {
      offsets.sort();
      final anchor = offsets[offsets.length ~/ 2];
      final filled = _interpolateNulls([
        for (var i = 0; i < pts.length; i++)
          matched[i] != null ? anchor + matched[i]! : gpsRaw[i],
      ]);
      if (filled != null) {
        return (raw: filled, window: 3, source: SkiAltitudeSource.barometer);
      }
    }
  }

  // Fallback: GPS-Höhe (mindestens 50 % gültige Punkte).
  if (validGps.length * 2 < pts.length) {
    return (raw: null, window: 0, source: SkiAltitudeSource.none);
  }
  final filled = _interpolateNulls(gpsRaw);
  if (filled == null) {
    return (raw: null, window: 0, source: SkiAltitudeSource.none);
  }
  return (raw: filled, window: 5, source: SkiAltitudeSource.gps);
}

/// Üblicher Abstand der Punkte rund um den Schritt zu [i]. Kommt das GPS dort
/// ohnehin nur alle paar Sekunden, ist das noch keine Lücke. Es zählen die
/// nächsten Schritte in Bewegung: Im Stehen kommt selten ein Punkt, weil man
/// sich nicht bewegt. Je 15 davor und danach, damit ein paar Aussetzer
/// hintereinander nicht selbst als üblich gelten.
int _usualStepMs(List<RoutePoint> pts, List<double> stepM, int i) {
  final near = <int>[];
  for (final dir in [-1, 1]) {
    var left = 15;
    for (var k = i + dir; left > 0 && k > 0 && k < pts.length; k += dir) {
      final dt = pts[k].tsMs - pts[k - 1].tsMs;
      if (stepM[k] <= 1.5 * dt / 1000) continue;
      near.add(dt);
      left--;
    }
  }
  near.sort();
  return near.isEmpty ? 0 : near[near.length ~/ 2];
}

List<double>? _interpolateNulls(List<double?> raw) {
  final first = raw.indexWhere((e) => e != null && e.isFinite);
  if (first < 0) return null;
  final out = List<double>.filled(raw.length, raw[first]!);
  var prev = first;
  for (var i = first; i < raw.length; i++) {
    final v = raw[i];
    if (v != null && v.isFinite) {
      if (i > prev + 1) {
        final a = raw[prev]!;
        final span = i - prev;
        for (var k = prev + 1; k < i; k++) {
          out[k] = a + (v - a) * ((k - prev) / span);
        }
      }
      out[i] = v;
      prev = i;
    } else if (i > prev) {
      out[i] = raw[prev]!;
    }
  }
  return out;
}

/// Median- + sanfte Mittelwert-Glättung gegen GPS-Höhenrauschen, mit [gaps]
/// nie über eine GPS-Lücke hinweg.
List<double> _smoothAltitudes(List<double> raw, int window,
    {List<bool>? gaps}) {
  if (raw.length <= 2) return List<double>.of(raw);
  bool open(int i) => gaps != null && gaps[i];
  final half = window ~/ 2;
  final med = List<double>.filled(raw.length, 0);
  for (var i = 0; i < raw.length; i++) {
    var lo = i, hi = i;
    while (lo > 0 && i - lo < half && !open(lo)) {
      lo--;
    }
    while (hi < raw.length - 1 && hi - i < half && !open(hi + 1)) {
      hi++;
    }
    final slice = raw.sublist(lo, hi + 1)..sort();
    med[i] = slice[slice.length ~/ 2];
  }
  final out = List<double>.filled(raw.length, 0);
  out[0] = med[0];
  out[raw.length - 1] = med[raw.length - 1];
  for (var i = 1; i < raw.length - 1; i++) {
    out[i] = 0.25 * med[open(i) ? i : i - 1] +
        0.5 * med[i] +
        0.25 * med[open(i + 1) ? i : i + 1];
  }
  return out;
}

// ── Geschwindigkeit ────────────────────────────────────────────────────────

List<double?> _resolveSpeeds(List<RoutePoint> pts) {
  final out = List<double?>.filled(pts.length, null);
  for (var i = 0; i < pts.length; i++) {
    double? derived;
    if (i > 0) {
      final dt = (pts[i].tsMs - pts[i - 1].tsMs) / 1000.0;
      if (dt > 0.2 && dt <= 15.0) {
        final d = rmath.haversineMeters(
          pts[i - 1].lat,
          pts[i - 1].lng,
          pts[i].lat,
          pts[i].lng,
        );
        final v = d / dt;
        if (v.isFinite && v <= kSkiMaxPlausibleSpeedMps) {
          derived = v;
        }
      }
    }
    final s = pts[i].speed;
    // Manche Android-Geräte und der Emulator melden Position.speed == 0.0,
    // obwohl sich lat/lng schnell bewegen → dann auf echte Positionsdifferenz fallen.
    final usablePlatform = s != null &&
        s.isFinite &&
        s >= 0 &&
        s <= kSkiMaxPlausibleSpeedMps &&
        !(s < 0.2 && derived != null && derived >= 1.5);
    if (usablePlatform) {
      out[i] = s;
    } else if (derived != null) {
      out[i] = derived;
    }
  }
  return out;
}

/// So lange muss ein Tempo gehalten werden, damit es als Höchsttempo zählt.
const int kHoldPeakMs = 2000;

/// Höchstes Tempo, das [kHoldPeakMs] lang nie unterschritten wurde (Feature 25,
/// A1). Ein einzelner GPS-Sprung kommt so nie durch. Skitag, Abfahrt, Sammelheft
/// und Live-Anzeige zählen alle hiermit.
class HeldPeak {
  final _last = <(int, double)>[];
  double? best;

  void add(int tsMs, double v) {
    if (_last.isNotEmpty) {
      if (tsMs <= _last.last.$1) return;
      if (tsMs - _last.last.$1 > 15000) cut();
    }
    _last.add((tsMs, v));
    while (_last.length > 2 && tsMs - _last[1].$1 >= kHoldPeakMs) {
      _last.removeAt(0);
    }
    if (tsMs - _last.first.$1 < kHoldPeakMs) return;
    final low = _last.map((e) => e.$2).reduce(math.min);
    if (best == null || low > best!) best = low;
  }

  /// Ab hier beginnt etwas Neues, über die Grenze wird nichts gehalten.
  void cut() => _last.clear();
}

double? _peak(List<RoutePoint> pts, List<double?> speeds, int start, int end) {
  final p = HeldPeak();
  for (var i = start; i <= end; i++) {
    final v = speeds[i];
    v == null ? p.cut() : p.add(pts[i].tsMs, v);
  }
  return p.best;
}

({List<double> segDists, List<bool> gaps}) _steps(List<RoutePoint> points,
    [List<bool>? cuts]) {
  final segDists = List<double>.filled(points.length, 0.0);
  final gaps = cuts?.toList() ?? List<bool>.filled(points.length, false);
  for (var i = 1; i < points.length; i++) {
    if (gaps[i]) continue;
    final dt = points[i].tsMs - points[i - 1].tsMs;
    final d = rmath.haversineMeters(
      points[i - 1].lat,
      points[i - 1].lng,
      points[i].lat,
      points[i].lng,
    );
    if (rmath.isImplausibleSegment(d, dt,
        maxSpeedMps: kSkiMaxPlausibleSpeedMps)) {
      gaps[i] = d > 15;
    } else {
      segDists[i] = d;
    }
  }
  for (var i = 1; i < points.length; i++) {
    final dt = points[i].tsMs - points[i - 1].tsMs;
    if (dt > 10000 && segDists[i] > 60) {
      gaps[i] = dt > 3 * _usualStepMs(points, segDists, i);
    }
  }
  return (segDists: segDists, gaps: gaps);
}

/// Hangfaktor je Punkt, genau wie ihn [analyzeSkiSession] auf das Tempo
/// rechnet. Der Import nimmt ihn aus Dateien heraus, in denen er schon steckt.
List<double> skiTiltsOf(List<RoutePoint> points) {
  final (:segDists, :gaps) = _steps(points);
  final (:raw, :window, source: _) = _resolveAltitudes(points, null);
  return _tilts(
      points,
      raw == null ? null : _smoothAltitudes(raw, window, gaps: gaps),
      segDists,
      gaps);
}

/// Um wie viel länger der Weg am Hang ist als auf der Karte, je Punkt (A2).
/// Gefälle über rund acht Sekunden, nie über eine GPS-Lücke. Ohne Höhe oder bei
/// einem Sprung (steiler als jede Piste) bleibt es bei 1.
List<double> _tilts(List<RoutePoint> pts, List<double>? alts,
    List<double> segDists, List<bool> gaps) {
  final out = List.filled(pts.length, 1.0);
  if (alts == null) return out;
  bool open(int i, int from) =>
      !gaps[i] && (pts[i].tsMs - pts[i - 1].tsMs) <= 15000;
  for (var i = 0; i < pts.length; i++) {
    var lo = i, hi = i;
    while (lo > 0 &&
        open(lo, i) &&
        (lo == i || pts[i].tsMs - pts[lo - 1].tsMs <= 4000)) {
      lo--;
    }
    while (hi + 1 < pts.length &&
        open(hi + 1, i) &&
        (hi == i || pts[hi + 1].tsMs - pts[i].tsMs <= 4000)) {
      hi++;
    }
    var d = 0.0;
    for (var k = lo + 1; k <= hi; k++) {
      d += segDists[k];
    }
    if (d < 8) continue;
    out[i] = skiTilt((alts[hi] - alts[lo]) / d);
  }
  return out;
}

/// Hangfaktor zu einem Gefälle (Höhe je waagerechtem Meter).
double skiTilt(double grade) =>
    grade.abs() > .8 ? 1 : math.sqrt(1 + grade * grade);

// ── Segmentierung ──────────────────────────────────────────────────────────

List<_RawSeg> _segmentsOf(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double> segDists,
  List<double?> speeds,
  List<SkiEdit> edits,
) {
  final kinds = _classifyPoints(pts, alts, speeds, segDists);
  final cable = alts == null
      ? List.filled(pts.length, false)
      : _flatCables(pts, alts, speeds);
  for (var i = 0; i < pts.length; i++) {
    if (cable[i]) kinds[i] = SkiSegmentKind.lift;
  }
  final found = _mergeSegments(
      pts,
      alts,
      segDists,
      _blindLifts(pts, alts, segDists,
          _buildRawSegments(pts, alts, segDists, kinds, cable)));
  return _ridesBetweenLifts(pts, alts, segDists, speeds,
      _byHand(pts, alts, segDists, found, edits));
}

/// Setzt die von Hand gewählte Art ein (Feature 25, B2). Ein Abschnitt, der nur
/// zum Teil darin liegt, behält den Rest.
List<_RawSeg> _byHand(List<RoutePoint> pts, List<double>? alts,
    List<double> segDists, List<_RawSeg> segs, List<SkiEdit> edits) {
  if (edits.every((e) => e.deletes)) return segs;
  final out = <_RawSeg>[];
  var start = 0;
  SkiSegmentKind? forced(int i) => edits
      .lastWhereOrNull((e) => !e.deletes && e.covers(pts[i].tsMs))
      ?.kind;
  for (final s in segs) {
    start = s.start;
    var kind = forced(start);
    for (var i = s.start; i <= s.end; i++) {
      final next = i == s.end ? null : forced(i + 1);
      if (i < s.end && next == kind) continue;
      final last = out.lastOrNull;
      if (kind != null && last != null && last.forced && last.kind == kind) {
        out.last = _combine(pts, alts, segDists, kind, last.start, i,
            forced: true);
      } else {
        out.add(_combine(pts, alts, segDists, kind ?? s.kind, start, i,
            cable: kind == null && s.cable, forced: kind != null));
      }
      start = i + 1;
      kind = next;
    }
  }
  return out;
}

List<SkiSegmentKind> _classifyPoints(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double?> speeds,
  List<double> segDists,
) {
  final n = pts.length;
  final kinds = List<SkiSegmentKind>.filled(n, SkiSegmentKind.pause);
  if (alts == null) return kinds;

  // Gleitendes ~10-s-Fenster (±6 s) — bei spärlichen GPS-Fixes (> 6 s Abstand,
  // z. B. Android-Energiespar-Takt) immer mindestens die direkten Nachbarn
  // einbeziehen, solange keine Lücke > 60 s dazwischen liegt.
  for (var i = 0; i < n; i++) {
    if (i > 0 && pts[i].tsMs - pts[i - 1].tsMs > 60000) {
      kinds[i] = SkiSegmentKind.pause;
      continue;
    }
    var lo = i;
    while (lo > 0 && pts[i].tsMs - pts[lo - 1].tsMs <= 6000) {
      lo--;
    }
    var hi = i;
    while (hi + 1 < n && pts[hi + 1].tsMs - pts[i].tsMs <= 6000) {
      hi++;
    }
    // Der Schritt vom oder zum Stehen sagt nichts über die Fahrt daneben.
    bool useful(int k, bool alone) {
      final ms = pts[k].tsMs - pts[k - 1].tsMs;
      return ms <= 60000 && (alone || segDists[k] >= ms * .0008);
    }

    final noLo = lo == i, noHi = hi == i;
    if (noLo && i > 0 && useful(i, noHi)) lo = i - 1;
    if (noHi && i + 1 < n && useful(i + 1, noLo)) hi = i + 1;
    final dtSec = (pts[hi].tsMs - pts[lo].tsMs) / 1000.0;
    if (dtSec <= 0.5) {
      kinds[i] = i > 0 ? kinds[i - 1] : SkiSegmentKind.pause;
      continue;
    }
    var dist = 0.0;
    for (var k = lo + 1; k <= hi; k++) {
      dist += segDists[k];
    }
    final vh = math.max(dist / dtSec, speeds[i] ?? 0.0);
    final vz = (alts[hi] - alts[lo]) / dtSec;
    final instV = speeds[i];

    if (instV != null && instV < 0.8 && (i == 0 || segDists[i] < 1.5)) {
      kinds[i] = SkiSegmentKind.pause;
    } else if (vh < 1.2 && vz.abs() < 0.35) {
      kinds[i] = SkiSegmentKind.pause;
    } else if (vz < -0.35 && vh >= 2.0) {
      kinds[i] = SkiSegmentKind.downhill;
    } else if (vz > 0.30 && vh >= 0.7 && vh <= 11.5) {
      kinds[i] = SkiSegmentKind.lift;
    } else if (vh >= 4.0 && vz <= 0.15) {
      // Schneller Ziehweg mit minimalem Gefälle
      kinds[i] = SkiSegmentKind.downhill;
    } else {
      kinds[i] = i > 0 ? kinds[i - 1] : SkiSegmentKind.pause;
    }
  }
  return kinds;
}

/// Gerade Fahrt mit gleichbleibendem Tempo und kaum Höhenunterschied: eine
/// Verbindungsgondel (Feature 25, A7). So fährt niemand auf Skiern.
List<bool> _flatCables(
    List<RoutePoint> pts, List<double> alts, List<double?> speeds) {
  final out = List.filled(pts.length, false);
  bool fast(int i) => (speeds[i] ?? 0) >= 5 && speeds[i]! <= 15;
  bool near(int i) => pts[i].tsMs - pts[i - 1].tsMs <= 20000;
  var i = 0;
  while (i < pts.length) {
    if (!fast(i)) {
      i++;
      continue;
    }
    var j = i;
    while (j + 1 < pts.length && near(j + 1) && fast(j + 1)) {
      j++;
    }
    if (_isCable(pts, alts, speeds, i, j)) {
      // Anfahren und Abbremsen gehören dazu.
      bool slows(int from, int to, int end) =>
          (pts[from].tsMs - pts[to].tsMs).abs() <= 20000 &&
          (pts[end].tsMs - pts[to].tsMs).abs() <= 45000 &&
          (speeds[to] ?? 0) >= 1 &&
          speeds[to]! <= speeds[from]! * 1.1;
      var a = i, b = j;
      while (a > 0 && slows(a, a - 1, i)) {
        a--;
      }
      while (b + 1 < pts.length && slows(b, b + 1, j)) {
        b++;
      }
      out.fillRange(a, b + 1, true);
    }
    i = j + 1;
  }
  return out;
}

bool _isCable(List<RoutePoint> pts, List<double> alts, List<double?> speeds,
    int a, int b) {
  if (pts[b].tsMs - pts[a].tsMs < 90000) return false;
  final far = rmath.haversineMeters(
      pts[a].lat, pts[a].lng, pts[b].lat, pts[b].lng);
  if (far < 1000 || (alts[b] - alts[a]).abs() > far * .08) return false;
  final v = [for (var i = a; i <= b; i++) speeds[i]!]..sort();
  final mid = v[v.length ~/ 2];
  final steady = v.where((x) => (x - mid).abs() <= mid * .12).length;
  if (steady < v.length * .8) return false;
  // Höchstens 60 m neben der geraden Linie vom Anfang zum Ende.
  final k = math.cos(pts[a].lat * math.pi / 180);
  final dx = (pts[b].lng - pts[a].lng) * k, dy = pts[b].lat - pts[a].lat;
  final len = math.sqrt(dx * dx + dy * dy);
  for (var i = a; i <= b; i++) {
    final x = (pts[i].lng - pts[a].lng) * k, y = pts[i].lat - pts[a].lat;
    if ((x * dy - y * dx).abs() / len * 111195 > 60) return false;
  }
  return true;
}

class _RawSeg {
  _RawSeg(this.kind, this.start, this.end, this.dist, this.elevDelta,
      {this.cable = false, this.pauseMs = 0, this.forced = false});
  final SkiSegmentKind kind;
  final int start, end;
  final double dist, elevDelta;

  /// Ein Lift, auch ohne Höhengewinn.
  final bool cable;

  /// Lange Stopps innerhalb einer Abfahrt.
  final int pauseMs;

  /// Von Hand so gewählt: Das stellt keine Regel mehr in Frage.
  final bool forced;

  _RawSeg shift(int by) => _RawSeg(kind, start + by, end + by, dist, elevDelta,
      cable: cable, pauseMs: pauseMs, forced: forced);
}

List<_RawSeg> _buildRawSegments(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double> segDists,
  List<SkiSegmentKind> kinds,
  List<bool> cable,
) {
  final out = <_RawSeg>[];
  var start = 0;
  for (var i = 1; i <= pts.length; i++) {
    final split = i == pts.length ||
        kinds[i] != kinds[start] ||
        cable[i] != cable[start] ||
        (pts[i].tsMs - pts[i - 1].tsMs > 60000);
    if (!split) continue;
    out.add(_combine(pts, alts, segDists, kinds[start], start, i - 1,
        cable: cable[start]));
    start = i;
  }
  return out;
}

/// Ein Lift, in dem das GPS ganz oder teilweise fehlt (Feature 25, A7): Man ist
/// danach weit weg, aber nicht weiter unten. Ging es bergab, war es eine Fahrt
/// ohne Aufzeichnung.
List<_RawSeg> _blindLifts(List<RoutePoint> pts, List<double>? alts,
    List<double> segDists, List<_RawSeg> segs) {
  if (alts == null) return segs;
  final out = <_RawSeg>[];
  for (final s in segs) {
    if (out.isNotEmpty) {
      final a = out.last.end, b = s.start;
      final sec = (pts[b].tsMs - pts[a].tsMs) / 1000;
      final far = segDists[b], up = alts[b] - alts[a];
      if (sec > 60 &&
          (up >= 25 && far >= 200 && far / sec >= 1 ||
              up >= -20 && far >= 800 && far / sec >= 2)) {
        out.add(_combine(pts, alts, segDists, SkiSegmentKind.lift, a, b,
            cable: up < 25));
      }
    }
    out.add(s);
  }
  return out;
}

/// Steht man in der Bergstation, springt die GPS-Höhe um etliche Meter, ohne
/// dass man vom Fleck kommt. Ein Lift bringt einen auch weiter.
bool _isLift(_RawSeg s) =>
    s.kind == SkiSegmentKind.lift &&
    (s.forced || s.cable || s.elevDelta >= 25 && s.dist >= 100);

/// Ab so langer Pause am Stück beginnt eine neue Abfahrt.
const int _kNewRideMs = 15 * 60000;

/// Ab so langem Stehen zählt es nicht mehr als Fahrzeit.
const int _kLongStopMs = 60000;

/// Eine Abfahrt ist alles vom ersten bis zum letzten Fahren zwischen zwei
/// Liften, Stopps eingeschlossen (Feature 25, A7). So zählt auch Slopes.
List<_RawSeg> _ridesBetweenLifts(List<RoutePoint> pts, List<double>? alts,
    List<double> segDists, List<double?> speeds, List<_RawSeg> segs) {
  if (alts == null) return segs;
  final out = <_RawSeg>[];

  void ride(List<_RawSeg> part) {
    bool moves(_RawSeg s) =>
        s.kind == SkiSegmentKind.downhill &&
        (s.forced || s.elevDelta <= -5 || s.dist >= 50);
    final first = part.indexWhere(moves), last = part.lastIndexWhere(moves);
    _RawSeg calm(_RawSeg s) => _RawSeg(
        SkiSegmentKind.pause, s.start, s.end, s.dist, s.elevDelta);
    if (first < 0) return out.addAll(part.map(calm));
    final down = [
      for (final s in part.sublist(first, last + 1)) if (moves(s)) s,
    ];
    // Zum Lift vorrücken nach langem Stehen gehört nicht mehr dazu.
    bool shuffle(_RawSeg s, _RawSeg a, _RawSeg b) =>
        !s.forced &&
        s.elevDelta > -10 &&
        pts[b.start].tsMs - pts[a.end].tsMs >= _kLongStopMs;
    while (down.length > 1 && shuffle(down.last, down[down.length - 2], down.last)) {
      down.removeLast();
    }
    while (down.length > 1 && shuffle(down.first, down.first, down[1])) {
      down.removeAt(0);
    }
    var pauseMs = 0;
    for (var i = 1; i < down.length; i++) {
      final a = down[i - 1].end, b = down[i].start;
      final ms = pts[b].tsMs - pts[a].tsMs;
      var way = 0.0;
      for (var k = a + 1; k <= b; k++) {
        way += segDists[k];
      }
      if (ms >= _kLongStopMs && way < ms / 1000) pauseMs += ms;
    }
    final all = _combine(pts, alts, segDists, SkiSegmentKind.downhill,
        down.first.start, down.last.end,
        pauseMs: pauseMs);
    final valid = down.any((s) => s.forced) ||
        all.elevDelta <= -15 &&
            all.dist >= 100 &&
            (_peak(pts, speeds, all.start, all.end) ?? double.infinity) >= 3;
    out
      ..addAll(part.where((s) => s.end < all.start).map(calm))
      ..add(valid ? all : calm(all))
      ..addAll(part.where((s) => s.start > all.end).map(calm));
  }

  // Ein Lift über eine Kuppe oder ein flaches Stück läuft mit seinem Tempo
  // weiter. Wer aussteigt und fährt, hält das nicht.
  bool rollsOn(_RawSeg a, _RawSeg b) {
    if (a.cable || b.cable) return false;
    if (pts[b.start].tsMs - pts[a.end].tsMs > 180000) return false;
    if (alts[a.end] - alts[b.start] > 80) return false;
    final v = [
      for (var i = a.start; i <= a.end; i++)
        if ((speeds[i] ?? 0) > 1) speeds[i]!,
    ]..sort();
    if (v.isEmpty) return false;
    final usual = v[v.length ~/ 2];
    for (var i = a.end; i <= b.start; i++) {
      if (((speeds[i] ?? 0) - usual).abs() > usual * .25) return false;
      if (i > a.end && pts[i].tsMs - pts[i - 1].tsMs > 20000) return false;
    }
    return true;
  }

  // Ein Stück Lift von Hand ergänzt: Das gehört zu dem Lift daneben.
  bool touches(_RawSeg a, _RawSeg b) =>
      (a.forced || b.forced) &&
      b.start == a.end + 1 &&
      pts[b.start].tsMs - pts[a.end].tsMs <= 60000;

  var part = <_RawSeg>[];
  int? lastDown; // Ende des letzten Fahrens
  for (var s in segs) {
    if (s.forced && s.kind == SkiSegmentKind.pause) {
      ride(part);
      part = [];
      lastDown = null;
      out.add(s);
      continue;
    }
    if (_isLift(s)) {
      final last = out.lastOrNull;
      if (last != null &&
          _isLift(last) &&
          (touches(last, s) || rollsOn(last, s))) {
        out.removeLast();
        s = _combine(pts, alts, segDists, s.kind, last.start, s.end,
            cable: last.cable || s.cable, forced: last.forced || s.forced);
      } else {
        ride(part);
      }
      part = [];
      lastDown = null;
      out.add(s);
      continue;
    }
    if (s.kind == SkiSegmentKind.downhill) {
      if (lastDown != null &&
          pts[s.start].tsMs - pts[lastDown].tsMs >= _kNewRideMs) {
        ride(part);
        part = [];
      }
      lastDown = s.end;
    }
    part.add(s);
  }
  ride(part);
  return out;
}

/// Überbrückt kurze Stopps/Ziehwege innerhalb einer Abfahrt (≤ 20 s, kein
/// echter Anstieg > 15 m) und Lift-Stopps.
List<_RawSeg> _mergeSegments(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double> segDists,
  List<_RawSeg> raw,
) {
  if (raw.length <= 1) return raw;
  final segs = List<_RawSeg>.of(raw);

  // Kurze Lücken zwischen gleichen Phasen schließen.
  var changed = true;
  while (changed && segs.length >= 3) {
    changed = false;
    for (var i = 1; i < segs.length - 1; i++) {
      final prev = segs[i - 1];
      final cur = segs[i];
      final next = segs[i + 1];
      if (prev.kind != next.kind) continue;
      final gapSec = (pts[next.start].tsMs - pts[prev.end].tsMs) / 1000.0;
      if (prev.kind == SkiSegmentKind.downhill &&
          cur.kind == SkiSegmentKind.pause &&
          gapSec <= 20.0 &&
          cur.elevDelta <= 15.0) {
        segs[i - 1] = _combine(pts, alts, segDists, prev.kind, prev.start, next.end);
        segs.removeRange(i, i + 2);
        changed = true;
        break;
      }
      // Steht der Lift, bleibt man am selben Ort hängen, egal wie lange.
      final hangs = rmath.haversineMeters(pts[prev.end].lat, pts[prev.end].lng,
              pts[next.start].lat, pts[next.start].lng) <=
          20;
      if (prev.kind == SkiSegmentKind.lift &&
          !prev.cable &&
          !next.cable &&
          cur.kind == SkiSegmentKind.pause &&
          // An der Mittelstation hält die Gondel gern eine halbe Minute.
          (gapSec <= 45.0 || hangs && gapSec <= 900) &&
          cur.elevDelta >= -15.0) {
        segs[i - 1] = _combine(pts, alts, segDists, prev.kind, prev.start, next.end);
        segs.removeRange(i, i + 2);
        changed = true;
        break;
      }
    }
  }

  // Direkt angrenzende gleiche Phasen zusammenführen (z. B. nach Gap-Split).
  final collapsed = <_RawSeg>[];
  for (final s in segs) {
    if (collapsed.isNotEmpty &&
        collapsed.last.kind == s.kind &&
        collapsed.last.cable == s.cable &&
        pts[s.start].tsMs - pts[collapsed.last.end].tsMs <= 60000) {
      collapsed[collapsed.length - 1] = _combine(
          pts, alts, segDists, s.kind, collapsed.last.start, s.end,
          cable: s.cable);
    } else {
      collapsed.add(s);
    }
  }
  return collapsed;
}

_RawSeg _combine(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double> segDists,
  SkiSegmentKind kind,
  int start,
  int end, {
  bool cable = false,
  int pauseMs = 0,
  bool forced = false,
}) {
  var d = 0.0;
  for (var k = start + 1; k <= end; k++) {
    d += segDists[k];
  }
  final de = alts == null ? 0.0 : alts[end] - alts[start];
  return _RawSeg(kind, start, end, d, de,
      cable: cable, pauseMs: pauseMs, forced: forced);
}

/// Gefälle zwischen zwei Punkten, bergauf negativ.
typedef SkiSlopeWindow = ({int from, int to, double deg});

/// Gefälle über etwa 40 m Weg, ein Fenster je Punkt, nie über eine GPS-Lücke
/// hinweg. Liste und Abfahrts-Seite rechnen beide hiermit, damit
/// „Max. Gefälle" überall dasselbe ist.
Iterable<SkiSlopeWindow> skiSlopeWindows(
  int start,
  int end,
  double Function(int i) stepM,
  double Function(int i) altM,
  bool Function(int i) gap,
) sync* {
  var j = start;
  var dist = 0.0;
  for (var i = start + 1; i <= end; i++) {
    if (gap(i)) {
      j = i;
      dist = 0;
      continue;
    }
    dist += stepM(i);
    while (j < i - 1 && dist - stepM(j + 1) >= 40.0) {
      j++;
      dist -= stepM(j);
    }
    if (dist < 30.0) continue;
    final deg = math.atan2(altM(j) - altM(i), dist) * 180 / math.pi;
    yield (from: j, to: i, deg: deg.clamp(-60.0, 60.0));
  }
}

/// Puls je Punkt: die nächstgelegene Messung, höchstens fünf Sekunden weg.
List<int?> _pulseAt(List<RoutePoint> pts, List<HrSample> hr) {
  final all = [for (final s in hr) if (s.hr > 0) s];
  if (all.isEmpty) return List.filled(pts.length, null);
  var k = 0;
  return [
    for (final p in pts)
      () {
        while (k + 1 < all.length &&
            (all[k + 1].tsMs - p.tsMs).abs() <= (all[k].tsMs - p.tsMs).abs()) {
          k++;
        }
        return (all[k].tsMs - p.tsMs).abs() <= 5000 ? all[k].hr : null;
      }(),
  ];
}

// ── Einzelabfahrt bauen ────────────────────────────────────────────────────

SkiRun _buildRun({
  required int index,
  required int start,
  required int end,
  required int pauseMs,
  required List<RoutePoint> points,
  required List<double> alts,
  required List<double?> speeds,
  required List<double> segDists,
  required double lengthM,
  required List<bool> gaps,
  required List<HrSample> hr,
  required SkiTelemetryData? telemetry,
}) {
  var dist = 0.0;
  for (var i = start + 1; i <= end; i++) {
    dist += segDists[i];
  }
  final durSec = math.max(
      1,
      ((points[end].tsMs - points[start].tsMs - pauseMs) / 1000).round());
  final startAlt = alts[start];
  final endAlt = alts[end];
  final vertDrop = math.max(0.0, startAlt - endAlt);

  final avgSpeed = lengthM > 0 ? lengthM / durSec : null;
  // Feature 25, A1: nur gehaltenes Tempo zählt; nie aus dem Schnitt erfinden
  // oder bei GPS-Zittern aufblähen.
  final maxSpeed = _peak(points, speeds, start, end);

  // Gefälle: Gesamt & Maximum über ~40-m-Horizontal-Fenster
  final avgSlopeDeg =
      dist > 10 && vertDrop > 0 ? math.atan2(vertDrop, dist) * 180 / math.pi : null;
  double? maxSlopeDeg;
  for (final w in skiSlopeWindows(
      start, end, (i) => segDists[i], (i) => alts[i], (i) => gaps[i])) {
    if (w.deg > 0 && (maxSlopeDeg == null || w.deg > maxSlopeDeg)) {
      maxSlopeDeg = w.deg;
    }
  }

  // Band-Puls im Zeitfenster dieser Abfahrt
  final t0 = points[start].tsMs;
  final t1 = points[end].tsMs;
  var hrSum = 0;
  var hrN = 0;
  int? maxHr;
  for (final s in hr) {
    if (s.tsMs < t0) continue;
    if (s.tsMs > t1) break;
    if (s.hr <= 0) continue;
    hrSum += s.hr;
    hrN++;
    if (maxHr == null || s.hr > maxHr) maxHr = s.hr;
  }

  // Bewegungssensoren im Zeitfenster dieser Abfahrt
  int? turnCount, leftTurns, rightTurns, jumpCount;
  double? avgRadius, minRadius, maxG, avgLean, maxLean, maxAir;
  if (telemetry != null && (telemetry.hasGyro || telemetry.hasAccel)) {
    final runTurns = [
      for (final t in telemetry.turns)
        if (t.tsMs >= t0 && t.tsMs <= t1) t,
    ];
    if (runTurns.isNotEmpty) {
      turnCount = runTurns.length;
      leftTurns = runTurns.where((t) => t.direction == SkiTurnDirection.left).length;
      rightTurns = runTurns.length - leftTurns;
      final radii = [for (final t in runTurns) if (t.radiusM != null) t.radiusM!];
      if (radii.isNotEmpty) {
        avgRadius = radii.reduce((a, b) => a + b) / radii.length;
        minRadius = radii.reduce(math.min);
      }
      final leans = [for (final t in runTurns) if (t.leanDeg != null) t.leanDeg!];
      if (leans.isNotEmpty) {
        avgLean = leans.reduce((a, b) => a + b) / leans.length;
        maxLean = leans.reduce(math.max);
      }
      final gs = [for (final t in runTurns) if (t.peakG != null) t.peakG!];
      if (gs.isNotEmpty) maxG = gs.reduce(math.max);
    }
    for (final s in telemetry.samples) {
      if (s.tsMs < t0 || s.tsMs > t1 || s.peakG == null) continue;
      if (maxG == null || s.peakG! > maxG) maxG = s.peakG!;
    }
    if (maxG != null && maxG < 1.15) maxG = null;
    final runJumps = [
      for (final jp in telemetry.jumps)
        if (jp.tsMs >= t0 && jp.tsMs <= t1) jp,
    ];
    if (runJumps.isNotEmpty) {
      jumpCount = runJumps.length;
      maxAir = runJumps.map((e) => e.airtimeSec).reduce(math.max);
    }
  }

  return SkiRun(
    index: index,
    startPointIndex: start,
    endPointIndex: end,
    startTsMs: t0,
    endTsMs: t1,
    durationSec: durSec,
    pauseSec: (pauseMs / 1000).round(),
    distanceM: lengthM,
    verticalDropM: vertDrop,
    startAltM: startAlt,
    endAltM: endAlt,
    maxSpeedMps: maxSpeed,
    avgSpeedMps: avgSpeed,
    avgSlopeDeg: avgSlopeDeg,
    maxSlopeDeg: maxSlopeDeg,
    avgHr: hrN == 0 ? null : (hrSum / hrN).round(),
    maxHr: maxHr,
    turnCount: turnCount,
    leftTurns: leftTurns,
    rightTurns: rightTurns,
    avgTurnRadiusM: avgRadius,
    minTurnRadiusM: minRadius,
    maxG: maxG,
    avgLeanDeg: avgLean,
    maxLeanDeg: maxLean,
    jumpCount: jumpCount,
    maxAirtimeSec: maxAir,
  );
}

// ── Gesamt-Kurvendynamik ───────────────────────────────────────────────────

SkiMotionSummary? _buildMotionSummary(
  SkiTelemetryData? telemetry,
  List<SkiRun> runs, {
  required int startTsMs,
  required int endTsMs,
}) {
  if (telemetry == null || (!telemetry.hasGyro && !telemetry.hasAccel)) {
    return null;
  }
  final turns = telemetry.turns;
  final jumps = telemetry.jumps;
  final left = turns.where((t) => t.direction == SkiTurnDirection.left).length;
  final right = turns.length - left;

  double? symmetryPct;
  if (turns.length >= 4) {
    final diff = (left - right).abs();
    symmetryPct = ((1.0 - diff / turns.length) * 100.0).clamp(0.0, 100.0);
  }

  final radii = [for (final t in turns) if (t.radiusM != null) t.radiusM!];
  final leans = [for (final t in turns) if (t.leanDeg != null) t.leanDeg!];
  final turnGs = [for (final t in turns) if (t.peakG != null) t.peakG!];
  final sampleGs = [
    for (final s in telemetry.samples) if (s.peakG != null) s.peakG!,
  ];

  double? maxG;
  if (turnGs.isNotEmpty) maxG = turnGs.reduce(math.max);
  if (sampleGs.isNotEmpty) {
    final sg = sampleGs.reduce(math.max);
    if (maxG == null || sg > maxG) maxG = sg;
  }

  // Zeitachsentreue G-Reihe über [startTsMs, endTsMs], verdichtet auf max. 240
  // Bins (P2-3: keine Stauchung ohne Barometer, kein 21.000-Punkte-Chart).
  final gSeries = _downsampleGSeries(telemetry.samples, startTsMs, endTsMs);

  final summary = SkiMotionSummary(
    totalTurns: turns.length,
    leftTurns: left,
    rightTurns: right,
    symmetryPct: symmetryPct,
    avgTurnRadiusM:
        radii.isEmpty ? null : radii.reduce((a, b) => a + b) / radii.length,
    tightestTurnRadiusM: radii.isEmpty ? null : radii.reduce(math.min),
    maxG: maxG,
    avgTurnG:
        turnGs.isEmpty ? null : turnGs.reduce((a, b) => a + b) / turnGs.length,
    avgLeanDeg:
        leans.isEmpty ? null : leans.reduce((a, b) => a + b) / leans.length,
    maxLeanDeg: leans.isEmpty ? null : leans.reduce(math.max),
    jumpCount: jumps.length,
    maxAirtimeSec:
        jumps.isEmpty ? null : jumps.map((j) => j.airtimeSec).reduce(math.max),
    gSeries: gSeries,
  );
  return summary.hasAnyMetric ? summary : null;
}

List<double?> _downsampleGSeries(
  List<SkiSecondSample> samples,
  int startTsMs,
  int endTsMs,
) {
  final valid = [for (final s in samples) if (s.peakG != null) s];
  if (valid.length < 2) return const [];
  final spanMs = endTsMs - startTsMs;
  if (spanMs <= 0) return [for (final s in valid) s.peakG];
  final bins = (spanMs ~/ 1000).clamp(2, 240);
  final out = List<double?>.filled(bins, null);
  for (final s in valid) {
    final f = ((s.tsMs - startTsMs) / spanMs).clamp(0.0, 1.0);
    final idx = (f * (bins - 1)).round();
    final cur = out[idx];
    if (cur == null || s.peakG! > cur) out[idx] = s.peakG;
  }
  return out;
}
