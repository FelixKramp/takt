// Feature 21 – Reine Ski-/Snowboard-Analyse aus GPS-Punkten, Band-Puls und
// optionalen Handy-Bewegungssensoren (Gyroskop, Beschleunigung, Barometer).
//
// Strikte Ehrlichkeit:
//   - Ohne Höhe keine erfundenen Abfahrten / Höhenmeter.
//   - Ohne Bewegungssensoren keine Kurvenradien / G-Kräfte / Sprünge.
//   - Einzelne GPS-Ausreißer treiben nie die Höchstgeschwindigkeit nach oben.

import 'dart:math' as math;

import '../../gps/route_math.dart' as rmath;
import '../../gps/route_models.dart';
import 'ski_models.dart';

/// Analysiert eine Ski-/Snowboard-Route rein funktional.
/// Gibt `null` zurück, wenn weniger als 2 GPS-Punkte vorliegen.
SkiAnalysis? analyzeSkiSession({
  required List<RoutePoint> points,
  List<HrSample> hr = const [],
  SkiTelemetryData? telemetry,
}) {
  if (points.length < 2) return null;

  // 1) Gesamtdistanz mit Ski-Tempo-Limit (45 m/s) und GPS-Lücken.
  var totalDist = 0.0;
  final segDists = List<double>.filled(points.length, 0.0);
  final gaps = List<bool>.filled(points.length, false);
  for (var i = 1; i < points.length; i++) {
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
      totalDist += d;
    }
  }
  for (var i = 1; i < points.length; i++) {
    final dt = points[i].tsMs - points[i - 1].tsMs;
    if (dt > 10000 && segDists[i] > 60) {
      gaps[i] = dt > 3 * _usualStepMs(points, segDists, i);
    }
  }

  // 2) Höhenreihe auflösen (Barometer bevorzugt, sonst geglättete GPS-Höhe).
  // Lift und Abfahrt trennt die durchgehend geglättete Reihe: Setzt das GPS in
  // der Gondel immer wieder aus, wäre sonst jedes Stück ein eigener Lift. Alles
  // Gezeigte glättet nie über eine Lücke, sonst entstünde dort ein Steilstück.
  final (:raw, :window, :source) = _resolveAltitudes(points, telemetry);
  final flow = raw == null ? null : _smoothAltitudes(raw, window);
  final alts =
      raw == null ? null : _smoothAltitudes(raw, window, gaps: gaps);

  // 3) Geschwindigkeit pro Punkt (Doppler bevorzugt, sonst 2-Punkt-Fallback).
  final speeds = _resolveSpeeds(points);

  // 4) Segmentierung: Abfahrt / Lift / Pause.
  final pointKinds = _classifyPoints(points, flow, speeds, segDists);
  final rawSegments = _buildRawSegments(points, flow, segDists, pointKinds);
  final mergedSegments = _mergeSegments(points, flow, segDists, rawSegments);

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
  var pauseSec = 0;
  var totalVertDrop = 0.0;
  var totalAscent = 0.0;

  for (final seg in mergedSegments) {
    final durSec = _activeDurationSec(points, seg.start, seg.end);
    final drop = seg.elevDelta < 0 ? -seg.elevDelta : 0.0;
    final climb = seg.elevDelta > 0 ? seg.elevDelta : 0.0;

    final validRun = seg.kind == SkiSegmentKind.downhill &&
        alts != null &&
        drop >= 25.0 &&
        (seg.dist >= 100.0 || durSec >= 15);
    final validLift = seg.kind == SkiSegmentKind.lift &&
        alts != null &&
        climb >= 25.0;

    if (validRun) {
      final runIdx = runs.length + 1;
      final run = _buildRun(
        index: runIdx,
        start: seg.start,
        end: seg.end,
        points: points,
        alts: alts,
        speeds: speeds,
        segDists: segDists,
        gaps: gaps,
        hr: hr,
        telemetry: telemetry,
      );
      runs.add(run);
      downhillDist += run.distanceM;
      downhillSec += run.durationSec;
      totalVertDrop += run.verticalDropM;
      finalSegments.add(SkiSegment(
        kind: SkiSegmentKind.downhill,
        startPointIndex: seg.start,
        endPointIndex: seg.end,
        startTsMs: points[seg.start].tsMs,
        endTsMs: points[seg.end].tsMs,
        distanceM: run.distanceM,
        elevationDeltaM: -run.verticalDropM,
        runIndex: runIdx,
      ));
      for (var i = seg.start; i <= seg.end; i++) {
        pointRunIndex[i] = runIdx;
        finalPointKinds[i] = SkiSegmentKind.downhill;
      }
    } else if (validLift) {
      liftCount++;
      liftDist += seg.dist;
      liftSec += durSec;
      totalAscent += climb;
      finalSegments.add(SkiSegment(
        kind: SkiSegmentKind.lift,
        startPointIndex: seg.start,
        endPointIndex: seg.end,
        startTsMs: points[seg.start].tsMs,
        endTsMs: points[seg.end].tsMs,
        distanceM: seg.dist,
        elevationDeltaM: climb,
      ));
      for (var i = seg.start; i <= seg.end; i++) {
        finalPointKinds[i] = SkiSegmentKind.lift;
      }
    } else {
      pauseSec += durSec;
      finalSegments.add(SkiSegment(
        kind: SkiSegmentKind.pause,
        startPointIndex: seg.start,
        endPointIndex: seg.end,
        startTsMs: points[seg.start].tsMs,
        endTsMs: points[seg.end].tsMs,
        distanceM: seg.dist,
        elevationDeltaM: seg.elevDelta,
      ));
      for (var i = seg.start; i <= seg.end; i++) {
        finalPointKinds[i] = SkiSegmentKind.pause;
      }
    }
  }

  // 6) Gesamt-Geschwindigkeiten (nur aus Abfahrten; Fallback auf alle Punkte,
  // wenn noch keine Höhe für Run-Erkennung vorhanden war).
  double? maxSpeed;
  double? avgDownhillSpeed;
  if (runs.isNotEmpty) {
    final runSpeeds = <double>[];
    for (final r in runs) {
      for (var i = r.startPointIndex; i <= r.endPointIndex; i++) {
        final v = speeds[i];
        if (v != null && v > 0) runSpeeds.add(v);
      }
    }
    maxSpeed = robustPeakSpeed(runSpeeds);
    if (downhillSec > 0 && downhillDist > 0) {
      avgDownhillSpeed = downhillDist / downhillSec;
    }
    if (avgDownhillSpeed != null &&
        (maxSpeed == null || maxSpeed < avgDownhillSpeed)) {
      maxSpeed = avgDownhillSpeed;
    }
  } else if (alts == null) {
    // Keine Höheninfos: wir können Lifte nicht trennen, aber das gemessene
    // Tempo über die Strecke ehrlich ausweisen.
    final allSpeeds = [for (final v in speeds) if (v != null && v > 1.0) v];
    maxSpeed = robustPeakSpeed(allSpeeds);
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
    if (downhillDist > 0 && totalVertDrop > 0) {
      avgSlopeDeg =
          math.atan2(totalVertDrop, downhillDist) * 180.0 / math.pi;
    }
  }

  // 8) Profilreihe für die interaktive Grafik
  final pulse = _pulseAt(points, hr);
  final profile = <SkiProfilePoint>[
    for (var i = 0; i < points.length; i++)
      SkiProfilePoint(
        tsMs: points[i].tsMs,
        altM: alts?[i],
        speedMps: speeds[i],
        kind: finalPointKinds[i],
        runIndex: pointRunIndex[i],
        lat: points[i].lat,
        lng: points[i].lng,
        stepM: segDists[i],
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

/// Spike-robuste Höchstgeschwindigkeit: ein einzelner GPS-Ausreißer, der mehr
/// als 15 % über dem zweitschnellsten Punkt liegt, wird nicht als Rekord
/// verkauft.
double? robustPeakSpeed(List<double> values) {
  if (values.isEmpty) return null;
  if (values.length == 1) return values.first;
  final sorted = List<double>.of(values)..sort((a, b) => b.compareTo(a));
  final top1 = sorted[0];
  final top2 = sorted[1];
  if (top2 <= 0) return top1;
  return top1 > top2 * 1.15 ? top2 : top1;
}

// ── Segmentierung ──────────────────────────────────────────────────────────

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
    if (lo == i && i > 0 && pts[i].tsMs - pts[i - 1].tsMs <= 60000) {
      lo = i - 1;
    }
    var hi = i;
    while (hi + 1 < n && pts[hi + 1].tsMs - pts[i].tsMs <= 6000) {
      hi++;
    }
    if (hi == i && i + 1 < n && pts[i + 1].tsMs - pts[i].tsMs <= 60000) {
      hi = i + 1;
    }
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

class _RawSeg {
  SkiSegmentKind kind;
  int start;
  int end;
  double dist;
  double elevDelta;

  _RawSeg(this.kind, this.start, this.end, this.dist, this.elevDelta);
}

List<_RawSeg> _buildRawSegments(
  List<RoutePoint> pts,
  List<double>? alts,
  List<double> segDists,
  List<SkiSegmentKind> kinds,
) {
  final out = <_RawSeg>[];
  var start = 0;
  for (var i = 1; i <= pts.length; i++) {
    final split = i == pts.length ||
        kinds[i] != kinds[start] ||
        (pts[i].tsMs - pts[i - 1].tsMs > 60000);
    if (!split) continue;
    final end = i - 1;
    var d = 0.0;
    for (var k = start + 1; k <= end; k++) {
      d += segDists[k];
    }
    final de = alts == null ? 0.0 : alts[end] - alts[start];
    out.add(_RawSeg(kinds[start], start, end, d, de));
    start = i;
  }
  return out;
}

/// Überbrückt kurze Stopps/Ziehwege innerhalb einer Abfahrt (≤ 20 s, kein
/// echter Anstieg > 15 m) und kurze Lift-Stopps (≤ 25 s).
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
      if (prev.kind == SkiSegmentKind.lift &&
          cur.kind == SkiSegmentKind.pause &&
          gapSec <= 25.0 &&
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
        pts[s.start].tsMs - pts[collapsed.last.end].tsMs <= 60000) {
      collapsed[collapsed.length - 1] = _combine(
          pts, alts, segDists, s.kind, collapsed.last.start, s.end);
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
  int end,
) {
  var d = 0.0;
  for (var k = start + 1; k <= end; k++) {
    d += segDists[k];
  }
  final de = alts == null ? 0.0 : alts[end] - alts[start];
  return _RawSeg(kind, start, end, d, de);
}

int _activeDurationSec(List<RoutePoint> pts, int start, int end) {
  var ms = 0;
  for (var i = start + 1; i <= end; i++) {
    final dt = pts[i].tsMs - pts[i - 1].tsMs;
    if (dt > 0 && dt <= 60000) ms += dt;
  }
  return (ms / 1000.0).round();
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
  required List<RoutePoint> points,
  required List<double> alts,
  required List<double?> speeds,
  required List<double> segDists,
  required List<bool> gaps,
  required List<HrSample> hr,
  required SkiTelemetryData? telemetry,
}) {
  var dist = 0.0;
  for (var i = start + 1; i <= end; i++) {
    dist += segDists[i];
  }
  final durSec = math.max(1, _activeDurationSec(points, start, end));
  final startAlt = alts[start];
  final endAlt = alts[end];
  final vertDrop = math.max(0.0, startAlt - endAlt);

  final runSpeeds = <double>[
    for (var i = start; i <= end; i++)
      if (speeds[i] != null && speeds[i]! > 0) speeds[i]!,
  ];
  final avgSpeed = dist > 0 ? dist / durSec : null;
  final rawMaxSpeed = robustPeakSpeed(runSpeeds);
  final maxSpeed = (rawMaxSpeed != null && avgSpeed != null)
      ? math.max(rawMaxSpeed, avgSpeed)
      : (rawMaxSpeed ?? avgSpeed);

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
    distanceM: dist,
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
