// Feature 23 – Verlauf einer einzelnen Abfahrt (B5–B7). Rein gerechnet aus der
// Auswertung des Skitags, ohne Netz, Datenbank und Oberfläche.

import 'dart:math' as math;

import '../booklet/booklet_models.dart'
    show BookletCheckin, GeoPt, ResortPiste, geoDist;
import '../booklet/geo_line.dart';
import '../booklet/piste_matcher.dart' show kPisteCorridorM, kTurnM;
import '../ski_analyzer.dart' show skiSlopeWindows;
import '../ski_models.dart';

/// Ein Stopp: wo und wie lange.
class RunHalt {
  const RunHalt(this.index, this.sec);
  final int index, sec;
}

class RunTrack {
  RunTrack._(this.run, this.pts, this.distM, this.playS, this.altM,
      this.speedMps, this.slopeDeg, this.hr, this.gap, this._dtMs,
      {this.fastest, this.steepest, this.halt});

  factory RunTrack.of(SkiAnalysis day, SkiRun run) {
    final s = [
      for (var i = run.startPointIndex; i <= run.endPointIndex; i++)
        day.profile[i],
    ];
    final n = s.length;
    final pts = <GeoPt>[for (final p in s) (lat: p.lat ?? 0, lng: p.lng ?? 0)];
    final distM = List.filled(n, 0.0), playS = List.filled(n, 0.0);
    final gap = List.filled(n, false), dtMs = List.filled(n, 0);
    final part = List.filled(n, 0); // zählt die Stücke zwischen den Lücken
    for (var i = 1; i < n; i++) {
      dtMs[i] = math.max(0, s[i].tsMs - s[i - 1].tsMs);
      gap[i] = s[i].gap;
      part[i] = part[i - 1] + (gap[i] ? 1 : 0);
      distM[i] = distM[i - 1] + s[i].lengthM;
      // Lange Stopps spult das Abspielen vor.
      final ms = _stood(i, distM, dtMs, gap) ? math.min(dtMs[i], 20000) : dtMs[i];
      playS[i] = playS[i - 1] + (gap[i] ? .02 : math.max(1, ms) / 1000);
    }

    // Was der Analyzer als Ausreißer aussortiert hat, taucht nirgends auf.
    // Gibt es kein gehaltenes Höchsttempo, gibt es auch keine schnellste Stelle.
    final top = run.maxSpeedMps;
    final speed = <double?>[
      for (final p in s)
        top == null || p.speedMps == null || p.speedMps! > top
            ? null
            : p.speedMps,
    ];
    // Beim Stehen kommt kein neuer Punkt, der letzte trägt noch das Tempo vom
    // Anbremsen.
    for (var i = 1; i < n; i++) {
      if (_stood(i, distM, dtMs, gap)) speed[i - 1] = 0;
    }
    final halt = _longestHalt(pts, dtMs, gap);
    if (halt != null) speed[halt.index] = 0;
    int? fastest;
    if (top != null) {
      for (var i = 0; i < n; i++) {
        final v = speed[i] ?? 0;
        if (v > (fastest == null ? 0 : speed[fastest]!)) fastest = i;
      }
    }

    final slope = List<double?>.filled(n, null);
    int? steepest;
    if (s.every((p) => p.altM != null)) {
      final win =
          skiSlopeWindows(0, n - 1, (i) => s[i].stepM, (i) => s[i].altM!,
                  (i) => s[i].gap)
              .toList();
      double mid(int w) => (distM[win[w].from] + distM[win[w].to]) / 2;
      var w = 0;
      for (var i = 0; i < n && win.isNotEmpty; i++) {
        while (w + 1 < win.length &&
            (mid(w + 1) - distM[i]).abs() <= (mid(w) - distM[i]).abs()) {
          w++;
        }
        if (part[win[w].from] == part[i]) slope[i] = win[w].deg;
      }
      final k = win.indexWhere((x) => x.deg == run.maxSlopeDeg);
      if (k >= 0) {
        steepest = _nearest(distM, mid(k));
        slope[steepest] = win[k].deg;
      }
    }

    return RunTrack._(
      run,
      pts,
      distM,
      playS,
      [for (final p in s) p.altM],
      speed,
      slope,
      [for (final p in s) p.hr],
      gap,
      dtMs,
      fastest: fastest,
      steepest: steepest,
      halt: halt,
    );
  }

  final SkiRun run;

  /// Alles je Punkt. [distM] zählt ab dem Start, [playS] ist die Uhr beim
  /// Abspielen: Fahrzeit ohne die Lücken.
  final List<GeoPt> pts;
  final List<double> distM, playS;
  final List<double?> altM, speedMps, slopeDeg;
  final List<int?> hr;

  /// Zwischen diesem Punkt und dem davor fehlt das GPS.
  final List<bool> gap;
  final List<int> _dtMs;

  /// Punkte zum Anspringen.
  final int? fastest, steepest;
  final RunHalt? halt;

  double get playEnd => playS.last;

  /// Tiefste und höchste Stelle.
  late final (double, double) altRange = altM.whereType<double>().fold(
      (double.infinity, double.negativeInfinity),
      (r, a) => (math.min(r.$1, a), math.max(r.$2, a)));

  /// Der Messpunkt, dessen Werte zur Zeit [s] gezeigt werden.
  int nearest(double s) {
    final i = _nearest(playS, s);
    return s < playS[i] && _stood(i, distM, _dtMs, gap) ? i - 1 : i;
  }

  int indexAtDist(double m) => _nearest(distM, m);

  /// Ort des Punktes auf der Karte, zwischen zwei Messungen gleitend.
  GeoPt placeAt(double s) {
    final (i, f) = _between(s);
    if (f == 0) return pts[i];
    final a = pts[i], b = pts[i + 1];
    return (
      lat: a.lat + (b.lat - a.lat) * f,
      lng: a.lng + (b.lng - a.lng) * f,
    );
  }

  double distAt(double s) {
    final (i, f) = _between(s);
    return f == 0 ? distM[i] : distM[i] + (distM[i + 1] - distM[i]) * f;
  }

  (int, double) _between(double s) {
    final near = nearest(s);
    if (s <= 0 || s >= playEnd) return (near, 0);
    final i = playS[near] > s ? near - 1 : near;
    if (gap[i + 1]) return (near, 0);
    return (i, (s - playS[i]) / (playS[i + 1] - playS[i]));
  }

  /// Zeit je Tempobereich in Millisekunden, einer mehr als [limitsMps].
  List<int> msIn(List<double> limitsMps) {
    final out = List.filled(limitsMps.length + 1, 0);
    final top = run.maxSpeedMps ?? double.infinity;
    for (var i = 1; i < pts.length; i++) {
      if (gap[i] || _dtMs[i] == 0) continue;
      final mean = (distM[i] - distM[i - 1]) / (_dtMs[i] / 1000);
      // Nach langem Stehen hängt das gemeldete Tempo hinterher, da zählt der
      // Weg. Sonst ist das gemeldete Tempo genauer.
      final v = _dtMs[i] > 5000 ? mean : speedMps[i] ?? mean;
      if (v > top) continue;
      var k = 0;
      while (k < limitsMps.length && v >= limitsMps[k]) {
        k++;
      }
      out[k] += _dtMs[i];
    }
    return out;
  }

  /// Stand man zwischen dem Punkt [i] und dem davor?
  static bool _stood(
          int i, List<double> distM, List<int> dtMs, List<bool> gap) =>
      i > 0 &&
      !gap[i] &&
      dtMs[i] > 5000 &&
      distM[i] - distM[i - 1] < 1.2 * dtMs[i] / 1000;

  static RunHalt? _longestHalt(
      List<GeoPt> pts, List<int> dtMs, List<bool> gap) {
    RunHalt? best;
    double step(int i) =>
        dtMs[i] == 0 ? 0 : geoDist(pts[i - 1], pts[i]) / dtMs[i] * 1000;
    for (var i = 0; i < pts.length - 1; i++) {
      var a = i, b = i;
      while (b + 1 < pts.length &&
          !gap[b + 1] &&
          geoDist(pts[i], pts[b + 1]) <= 15) {
        b++;
      }
      // Anbremsen und Losfahren gehören nicht dazu.
      while (a < b && step(a + 1) > 1.5) {
        a++;
      }
      while (b > a && step(b) > 1.5) {
        b--;
      }
      var ms = 0, at = a;
      for (var k = a + 1; k <= b; k++) {
        ms += dtMs[k];
        if (dtMs[k] > dtMs[at] || at == a) at = k;
      }
      if (ms < 10000 || geoDist(pts[a], pts[b]) > 1.2 * ms / 1000) continue;
      if (best == null || ms > best.sec * 1000 + 500) {
        best = RunHalt(at - 1, (ms / 1000).round());
      }
    }
    return best;
  }
}

int _nearest(List<double> sorted, double v) {
  var lo = 0, hi = sorted.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (sorted[mid] < v) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo > 0 && v - sorted[lo - 1] <= sorted[lo] - v ? lo - 1 : lo;
}

/// Ganze Prozente, die zusammen genau 100 ergeben. Leer ohne Zeit.
List<int> percentOf(List<int> parts) {
  final sum = parts.fold<int>(0, (a, b) => a + b);
  if (sum == 0) return const [];
  final out = [for (final p in parts) p * 100 ~/ sum];
  final order = [for (var i = 0; i < parts.length; i++) i]
    ..sort((a, b) => (parts[b] * 100 % sum).compareTo(parts[a] * 100 % sum));
  final left = 100 - out.fold<int>(0, (a, b) => a + b);
  for (final i in order.take(left)) {
    out[i]++;
  }
  return out;
}

/// Die Abfahrt, in der eine Fahrt aus dem Sammelheft liegt. Heft und Skitag
/// zählen getrennt, die Uhrzeit ist das Gemeinsame. Liegt die Fahrt in zwei
/// Abfahrten, gewinnt der längere Teil. Liegt sie noch in der Rast davor, ist es
/// die nächste, solange es bis dahin nicht wieder bergauf geht.
SkiRun? runForRide(SkiAnalysis day, int tsMs, int? durationMs) {
  final end = tsMs + math.max<int>(60000, durationMs ?? 0);
  SkiRun? best;
  var most = 0;
  for (final r in day.runs) {
    final both = math.min<int>(end, r.endTsMs) - math.max<int>(tsMs, r.startTsMs);
    if (both > most) {
      most = both;
      best = r;
    }
  }
  final next = day.runs.where((r) => r.startTsMs >= end).firstOrNull;
  if (best != null || next == null) return best;
  return _climbs(day, tsMs, next) ? null : next;
}

/// Ging es zwischen der Uhrzeit und dem Start von [run] wieder bergauf?
bool _climbs(SkiAnalysis day, int tsMs, SkiRun run) {
  var high = double.negativeInfinity;
  for (var i = run.startPointIndex;
      i >= 0 && day.profile[i].tsMs >= tsMs;
      i--) {
    final a = day.profile[i].altM;
    if (a == null) return true;
    high = math.max(high, a);
    if (high - a >= kTurnM) return true;
  }
  return false;
}

/// Steckt die Fahrt [ride] auf [piste] in dieser Abfahrt? Eine Rast ab einer
/// Viertelstunde teilt eine Abfahrt in zwei. Dann gehört die Fahrt auch zu dem Teil,
/// der überwiegend auf ihrer Piste liegt.
bool rideOnRun(
    SkiAnalysis day, SkiRun run, BookletCheckin ride, ResortPiste piste) {
  if (runForRide(day, ride.tsMs, ride.durationMs)?.index == run.index) {
    return true;
  }
  if (ride.tsMs >= run.endTsMs || _climbs(day, ride.tsMs, run)) return false;
  final plane = MeterPlane(piste.lines.first.first);
  final lines = [for (final l in piste.lines) MeterLine(l, plane)];
  var on = 0;
  for (var i = run.startPointIndex; i <= run.endPointIndex; i++) {
    final p = day.profile[i];
    final x = plane.x(p.lng!), y = plane.y(p.lat!);
    if (lines.any((l) => l.distanceTo(x, y) <= kPisteCorridorM)) on++;
  }
  return on * 2 > run.endPointIndex - run.startPointIndex + 1;
}
