// Feature 23: ein erfundener Skitag, bei dem Tempo, Gefälle, Halte und
// GPS-Lücken jeder Abfahrt vorgegeben sind.
import 'dart:math' as math;

import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';

import 'booklet_fixture.dart';

/// [sec] Sekunden mit [v] m/s bei [deg] Gefälle. Tempo 0 ist ein Halt.
/// [blind]: Das Handy hat so lange keinen GPS-Empfang.
class Leg {
  const Leg(this.sec, this.v, this.deg, {this.blind = false});
  final int sec;
  final double v, deg;
  final bool blind;
}

const kDayStart = 1798272000000; // 26.12.2026, 08:00 UTC

/// Wie im echten Betrieb kommt ein GPS-Punkt erst nach 5 m Bewegung, beim
/// Stehen also keiner. Zwischen den Abfahrten geht es mit dem Lift zurück, oben
/// ist [topRestSec] Rast.
List<RoutePoint> skiDayPoints(List<List<Leg>> runs,
    {int? startMs, int topRestSec = 90}) {
  final out = <RoutePoint>[];
  var t = startMs ?? kDayStart;
  var alt = 1500.0, x = 0.0;
  // Leicht geschwungen, damit die Karte kein Strich ist.
  (double, double) place(double x) => (x, 60 * math.sin(x / 160));
  void fix(double v) {
    final (px, py) = place(x);
    final g = at(px, py);
    out.add(RoutePoint(
      seq: out.length,
      tsMs: t,
      lat: g.lat,
      lng: g.lng,
      alt: alt,
      accuracy: 5,
      speed: v,
    ));
  }

  for (final legs in runs) {
    var drop = 0.0, len = 0.0;
    for (final l in legs) {
      final d = l.v * l.sec;
      len += d;
      drop += d * math.tan(l.deg * math.pi / 180);
    }
    // Lift zum Start: immer 5 m/s, die Höhe passt zur Abfahrt.
    x = len;
    final up = math.max(60, (len / 5).ceil());
    for (var i = 0; i <= up; i++) {
      x = len * (1 - i / up);
      fix(5);
      alt += i < up ? math.max(drop, 40) / up : 0;
      t += 1000;
    }
    t += topRestSec * 1000;
    var last = double.negativeInfinity;
    for (final l in legs) {
      for (var s = 0; s < l.sec; s++) {
        // Fahrt entlang der Kurve, nicht entlang der x-Achse.
        final slope = 60 / 160 * math.cos(x / 160);
        x += l.v / math.sqrt(1 + slope * slope);
        alt -= l.v * math.tan(l.deg * math.pi / 180);
        t += 1000;
        if (!l.blind && (x - last).abs() >= 4.6) {
          fix(l.v);
          last = x;
        }
      }
    }
    t += 90000;
  }
  return out;
}

/// Puls alle fünf Sekunden, steigt über den Tag.
List<HrSample> pulseFor(List<RoutePoint> pts) => [
      for (var t = pts.first.tsMs; t <= pts.last.tsMs; t += 5000)
        HrSample(tsMs: t, hr: 110 + (t - pts.first.tsMs) ~/ 20000),
    ];

SkiAnalysis skiDay(List<List<Leg>> runs,
    {bool pulse = true, int? startMs, int topRestSec = 90}) {
  final pts = skiDayPoints(runs, startMs: startMs, topRestSec: topRestSec);
  return analyzeSkiSession(points: pts, hr: pulse ? pulseFor(pts) : const [])!;
}
