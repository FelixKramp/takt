// Feature 22 – Linien in lokalen Metern: Abstand, Projektion, Vereinfachung.
// Gemeinsam für Karten-Aufbereitung und GPS-Abgleich.

import 'dart:math' as math;
import 'dart:typed_data';

import 'booklet_models.dart';

/// Rechnet Koordinaten rund um [ref] in Meter um. Für ein Skigebiet genügt
/// die flache Näherung (Fehler unter 0,1 %).
class MeterPlane {
  MeterPlane(this.ref)
      : _k = math.cos(ref.lat * math.pi / 180) * kMetersPerDegree;

  final GeoPt ref;
  final double _k;

  double x(double lng) => (lng - ref.lng) * _k;
  double y(double lat) => (lat - ref.lat) * kMetersPerDegree;
}

/// Lage eines Punktes auf einer Linie: [s] Meter vom Anfang, [d] daneben.
typedef OnLine = ({double s, double d});

class MeterLine {
  MeterLine._(this.xs, this.ys, this.cum);

  factory MeterLine(List<GeoPt> pts, MeterPlane plane) {
    final n = pts.length;
    final xs = Float64List(n), ys = Float64List(n), cum = Float64List(n);
    for (var i = 0; i < n; i++) {
      xs[i] = plane.x(pts[i].lng);
      ys[i] = plane.y(pts[i].lat);
      if (i > 0) {
        cum[i] = cum[i - 1] + _hyp(xs[i] - xs[i - 1], ys[i] - ys[i - 1]);
      }
    }
    return MeterLine._(xs, ys, cum);
  }

  final Float64List xs, ys, cum;

  double get length => cum.last;

  late final double _loX = xs.reduce(math.min), _hiX = xs.reduce(math.max);
  late final double _loY = ys.reduce(math.min), _hiY = ys.reduce(math.max);

  bool near(double x, double y, double r) =>
      x >= _loX - r && x <= _hiX + r && y >= _loY - r && y <= _hiY + r;

  /// Nächste Stelle auf der Linie im Umkreis [r], sonst `null`.
  ///
  /// Liegen mehrere Abschnitte in Reichweite (Serpentinen), gewinnt der, der
  /// zur erwarteten Stelle [hint] passt. So springt die Spur nicht zwischen
  /// zwei Kehren hin und her.
  OnLine? locate(double x, double y, double r, {double? hint}) {
    if (!near(x, y, r)) return null;
    OnLine? best;
    var bestCost = double.infinity;
    for (var i = 1; i < xs.length; i++) {
      final ax = xs[i - 1], ay = ys[i - 1];
      final dx = xs[i] - ax, dy = ys[i] - ay;
      final len2 = dx * dx + dy * dy;
      final t = len2 == 0
          ? 0.0
          : (((x - ax) * dx + (y - ay) * dy) / len2).clamp(0.0, 1.0);
      final d = _hyp(x - ax - dx * t, y - ay - dy * t);
      if (d > r) continue;
      final s = cum[i - 1] + (cum[i] - cum[i - 1]) * t;
      final off = hint == null ? 0.0 : math.max(0.0, (s - hint).abs() - 15);
      final cost = d + off * 0.5;
      if (cost < bestCost) {
        bestCost = cost;
        best = (s: s, d: d);
      }
    }
    return best;
  }

  double distanceTo(double x, double y) {
    var best = double.infinity;
    for (var i = 1; i < xs.length; i++) {
      final ax = xs[i - 1], ay = ys[i - 1];
      final dx = xs[i] - ax, dy = ys[i] - ay;
      final len2 = dx * dx + dy * dy;
      final t = len2 == 0
          ? 0.0
          : (((x - ax) * dx + (y - ay) * dy) / len2).clamp(0.0, 1.0);
      best = math.min(best, _hyp(x - ax - dx * t, y - ay - dy * t));
    }
    return best;
  }

  /// Kleinster Abstand zweier Linien, gemessen an deren Endpunkten.
  double endDistanceTo(MeterLine o) => [
        distanceTo(o.xs.first, o.ys.first),
        distanceTo(o.xs.last, o.ys.last),
        o.distanceTo(xs.first, ys.first),
        o.distanceTo(xs.last, ys.last),
      ].reduce(math.min);
}

double _hyp(double a, double b) => math.sqrt(a * a + b * b);

/// Douglas-Peucker: lässt Punkte weg, die höchstens [tolM] neben der Linie
/// liegen. Anfang und Ende bleiben.
List<GeoPt> simplify(List<GeoPt> pts, double tolM) {
  if (pts.length < 3) return pts;
  final plane = MeterPlane(pts.first);
  final keep = List<bool>.filled(pts.length, false);
  keep.first = keep.last = true;
  final stack = <(int, int)>[(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    if (b - a < 2) continue;
    final seg = MeterLine([pts[a], pts[b]], plane);
    var worst = 0.0, at = -1;
    for (var i = a + 1; i < b; i++) {
      final d = seg.distanceTo(plane.x(pts[i].lng), plane.y(pts[i].lat));
      if (d > worst) {
        worst = d;
        at = i;
      }
    }
    if (worst > tolM) {
      keep[at] = true;
      stack
        ..add((a, at))
        ..add((at, b));
    }
  }
  return [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
}
