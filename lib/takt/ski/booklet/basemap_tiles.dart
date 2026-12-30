// Feature 23 – Kartenkacheln: welche ein Skigebiet braucht (B1) und wie
// Koordinaten auf eine Kartenfläche kommen (B3). Rein, ohne Netz und Dateien.

import 'dart:math' as math;
import 'dart:ui';

import '../../../ui2/activity/tiles.dart' show tileXY;
import 'austria.dart';
import 'booklet_models.dart';

/// Eine Kachel im üblichen Web-Mercator-Raster.
typedef TileId = ({int z, int x, int y});

/// 12 zeigt ein ganzes Gebiet, 15 einzelne Hütten.
const int kBasemapMinZoom = 12, kBasemapMaxZoom = 15;

/// Bis hierhin gibt es die Karte rund um das ganze Gebiet. Feiner nur noch
/// nah an Pisten und Liften, sonst würde das Paket ein Vielfaches größer.
const int _kAreaZoom = 14;
const double _kNearM = 200;

/// Gemessene Größe einer Kachel je Stufe in Byte, für die Ansage vorher.
const _kTileBytes = {12: 53000, 13: 46000, 14: 48000, 15: 36000};

TileId tileAt(GeoPt p, int z) {
  final t = tileXY(p.lat, p.lng, z), n = 1 << z;
  return (
    z: z,
    x: t.x.floor().clamp(0, n - 1),
    y: t.y.floor().clamp(0, n - 1),
  );
}

/// Alle Kacheln der Stufe [z], die [box] berühren.
Iterable<TileId> tilesIn(GeoBox box, int z) sync* {
  final a = tileAt((lat: box.maxLat, lng: box.minLng), z);
  final b = tileAt((lat: box.minLat, lng: box.maxLng), z);
  for (var y = a.y; y <= b.y; y++) {
    for (var x = a.x; x <= b.x; x++) {
      yield (z: z, x: x, y: y);
    }
  }
}

/// Umriss aller Pisten und Lifte.
GeoBox? resortLinesBox(SkiResort r) => GeoBox.of([
      for (final i in <BookletItem>[...r.lifts, ...r.pistes])
        for (final l in i.lines) ...l,
    ]);

/// Die Kacheln für [r], grob zuerst: Bricht das Laden ab, liegt trotzdem
/// schon überall Karte. Leer außerhalb Österreichs.
List<TileId> basemapPlan(SkiResort r) {
  final tight = resortLinesBox(r);
  if (tight == null || !resortInAustria(r)) return const [];
  final box = tight.grow(300);
  final near = <TileId>{};
  for (final i in <BookletItem>[...r.pistes, ...r.lifts]) {
    for (final l in i.lines) {
      _along(l, (p) {
        final b = GeoBox(p.lat, p.lng, p.lat, p.lng).grow(_kNearM);
        near.addAll(tilesIn(b, kBasemapMaxZoom));
      });
    }
  }
  return [
    // Die gröbste Stufe trägt jede Ansicht, hochkant wie quer gehalten, samt
    // Rand um die Linien. Das sind nur wenige Kacheln mehr.
    ...{
      ...tilesIn(_filling(box, tall: 2.2, edge: 1.2), kBasemapMinZoom),
      ...tilesIn(_filling(box, wide: 5, edge: 1.2), kBasemapMinZoom),
    },
    ...tilesIn(_filling(box, tall: 1.9, wide: 1.35), kBasemapMinZoom + 1),
    ...tilesIn(box, _kAreaZoom),
    ...near,
  ];
}

/// So weit reicht der Blick, wenn das Gebiet auf einem hochkanten Bildschirm
/// ([tall]: Höhe zu Breite) oder in einer breiten Karte ([wide]: Breite zu
/// Höhe) liegt, mindestens aber [edge] mal so weit wie das Gebiet.
GeoBox _filling(GeoBox b, {double tall = 0, double wide = 0, double edge = 1}) {
  final k = math.cos(b.center.lat * math.pi / 180);
  final w = (b.maxLng - b.minLng) * k, h = b.maxLat - b.minLat;
  final dh = (math.max(h * edge, w * tall) - h) / 2;
  final dw = (math.max(w * edge, h * wide) - w) / 2 / k;
  return GeoBox(b.minLat - dh, b.minLng - dw, b.maxLat + dh, b.maxLng + dw);
}

/// Punkte höchstens 150 m auseinander: Ein Lift besteht oft nur aus zwei.
void _along(List<GeoPt> l, void Function(GeoPt) visit) {
  visit(l.first);
  for (var i = 1; i < l.length; i++) {
    final a = l[i - 1], b = l[i], n = math.max(1, (geoDist(a, b) / 150).ceil());
    for (var k = 1; k <= n; k++) {
      visit((
        lat: a.lat + (b.lat - a.lat) * k / n,
        lng: a.lng + (b.lng - a.lng) * k / n,
      ));
    }
  }
}

int basemapBytes(Iterable<TileId> tiles) =>
    tiles.fold(0, (sum, t) => sum + _kTileBytes[t.z]!);

/// Legt einen Kartenausschnitt mittig auf eine Fläche. Rechnet wie die
/// Kacheln in Web-Mercator, damit Linien und Kartenbild aufeinanderpassen.
class MercatorFrame {
  MercatorFrame._(this.size, this._x0, this._y0, this.scale);

  factory MercatorFrame.fit(GeoBox box, Size size, {double pad = 0}) {
    final a = tileXY(box.maxLat, box.minLng, 0);
    final b = tileXY(box.minLat, box.maxLng, 0);
    // Weniger als etwa 80 m Ausschnitt gäbe nur Matsch.
    const min = 3e-6;
    final w = math.max(min, b.x - a.x), h = math.max(min, b.y - a.y);
    final s = math.max(
        1.0,
        math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h));
    return MercatorFrame._(
      size,
      (a.x + b.x) / 2 - size.width / 2 / s,
      (a.y + b.y) / 2 - size.height / 2 / s,
      s,
    );
  }

  final Size size;
  final double _x0, _y0;

  /// Breite der ganzen Welt in logischen Pixeln.
  final double scale;

  Offset at(GeoPt p) {
    final m = tileXY(p.lat, p.lng, 0);
    return Offset((m.x - _x0) * scale, (m.y - _y0) * scale);
  }

  Rect rectOf(TileId t) {
    final n = scale / (1 << t.z);
    return Rect.fromLTWH(t.x * n - _x0 * scale, t.y * n - _y0 * scale, n, n);
  }

  /// Kacheln der Stufe [z] in [view] (Pixel dieser Fläche).
  Iterable<TileId> tilesFor(Rect view, int z) sync* {
    final n = scale / (1 << z), last = (1 << z) - 1;
    int at(double v, double origin) =>
        ((v + origin * scale) / n).floor().clamp(0, last);
    final x1 = at(view.right, _x0), y1 = at(view.bottom, _y0);
    for (var y = at(view.top, _y0); y <= y1; y++) {
      for (var x = at(view.left, _x0); x <= x1; x++) {
        yield (z: z, x: x, y: y);
      }
    }
  }
}
