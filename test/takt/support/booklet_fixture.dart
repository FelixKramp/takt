// Feature 22: ein kleines, erfundenes Skigebiet in Metern statt Grad, dazu
// simulierte Abfahrten und Liftfahrten mit GPS-Zittern und Schwüngen.
import 'dart:math' as math;

import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';

const double kLat0 = 47.30, kLng0 = 13.40;

/// Meter ostwärts/nordwärts vom Bezugspunkt → Koordinate.
GeoPt at(double x, double y) => (
      lat: kLat0 + y / kMetersPerDegree,
      lng: kLng0 + x / (kMetersPerDegree * math.cos(kLat0 * math.pi / 180)),
    );

List<GeoPt> lineOf(List<(double, double)> pts) =>
    [for (final p in pts) at(p.$1, p.$2)];

List<Map<String, Object?>> _geom(List<(double, double)> pts) => [
      for (final p in lineOf(pts)) {'lat': p.lat, 'lon': p.lng},
    ];

Map<String, Object?> way(int id, List<(double, double)> pts,
        Map<String, String> tags) =>
    {'type': 'way', 'id': id, 'tags': tags, 'geometry': _geom(pts)};

Map<String, Object?> piste(
  int id,
  List<(double, double)> pts, {
  String? ref,
  String? name,
  String? difficulty = 'easy',
  Map<String, String> extra = const {},
}) =>
    way(id, pts, {
      'piste:type': 'downhill',
      'piste:difficulty': ?difficulty,
      'ref': ?ref,
      'name': ?name,
      ...extra,
    });

/// Fläche des Gebiets: Quadrat um den Bezugspunkt.
Map<String, Object?> area(int id, String name, {double half = 3000}) => way(
      id,
      [
        (-half, -half),
        (half, -half),
        (half, half),
        (-half, half),
        (-half, -half),
      ],
      {'landuse': 'winter_sports', 'name': name},
    );

/// Fährt [line] (Meter) mit [speed] m/s ab, 1 Punkt pro Sekunde, mit
/// Schwüngen und reproduzierbarem GPS-Zittern. [altTop] fällt bzw. steigt
/// linear bis [altEnd].
List<RoutePoint> ride(
  List<(double, double)> line, {
  required int startMs,
  double speed = 12,
  double altTop = 2000,
  double altEnd = 1800,
  double noise = 3,
  double carve = 0,
  int seed = 1,
  int seq0 = 0,
}) {
  final rnd = math.Random(seed);
  final cum = <double>[0];
  for (var i = 1; i < line.length; i++) {
    final dx = line[i].$1 - line[i - 1].$1, dy = line[i].$2 - line[i - 1].$2;
    cum.add(cum.last + math.sqrt(dx * dx + dy * dy));
  }
  final total = cum.last;
  final n = (total / speed).ceil();
  final out = <RoutePoint>[];
  for (var k = 0; k <= n; k++) {
    final s = math.min(total, k * speed);
    var i = 1;
    while (i < line.length - 1 && cum[i] < s) {
      i++;
    }
    final len = cum[i] - cum[i - 1];
    final f = len == 0 ? 0.0 : (s - cum[i - 1]) / len;
    final dx = line[i].$1 - line[i - 1].$1, dy = line[i].$2 - line[i - 1].$2;
    final nx = len == 0 ? 0.0 : -dy / len, ny = len == 0 ? 0.0 : dx / len;
    final sway = carve * math.sin(k * 2 * math.pi / 6);
    final x = line[i - 1].$1 + dx * f + nx * sway + (rnd.nextDouble() - .5) * 2 * noise;
    final y = line[i - 1].$2 + dy * f + ny * sway + (rnd.nextDouble() - .5) * 2 * noise;
    final p = at(x, y);
    out.add(RoutePoint(
      seq: seq0 + k,
      tsMs: startMs + k * 1000,
      lat: p.lat,
      lng: p.lng,
      alt: altTop + (altEnd - altTop) * (total == 0 ? 0 : s / total),
      accuracy: 5,
      speed: speed,
    ));
  }
  return out;
}

/// Hängt Strecken aneinander und nummeriert neu. [gapSec] Pause dazwischen.
List<RoutePoint> chainRides(
    List<List<RoutePoint> Function(int startMs)> parts, int t0,
    {int gapSec = 30}) {
  final out = <RoutePoint>[];
  var t = t0;
  for (final part in parts) {
    for (final p in part(t)) {
      out.add(RoutePoint(
        seq: out.length,
        tsMs: p.tsMs,
        lat: p.lat,
        lng: p.lng,
        alt: p.alt,
        accuracy: p.accuracy,
        speed: p.speed,
      ));
    }
    t = out.last.tsMs + gapSec * 1000;
  }
  return out;
}
