// Feature 22 – Gebietskarte ohne Netz (A6): Pisten in ihrer Farbe, gefahrene
// kräftig, offene blass, Lifte gestrichelt. Die App malt bewusst keine Zahlen
// darauf: Gemalter Text kann dem Displaystreifen nicht ausweichen.
// Feature 23 (B3): darunter das Kartenbild, wenn es geladen ist.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import 'basemap_layer.dart';
import 'basemap_tiles.dart';
import 'booklet_models.dart';

/// Tinte einer Pistenfarbe für Linien und Punkte auf der Karte.
Color pisteInk(PisteDifficulty d, P p) => switch (d) {
      PisteDifficulty.blue => p.dark ? Pult.blueOnDark : Pult.blue,
      PisteDifficulty.red => p.on(C.red),
      PisteDifficulty.black => p.ink,
      PisteDifficulty.other => p.ink3,
    };

class _Shape {
  _Shape(this.item, this.pts, this.path, this.dashed);
  final BookletItem item;
  final List<List<Offset>> pts;
  final Path path;

  /// Gestrichelt vorgerechnet, nur für Lifte.
  final Path? dashed;
}

/// Geometrie eines Gebiets, einmal auf eine Kartengröße gerechnet.
class BookletMapLayout {
  BookletMapLayout._(this.size, this._shapes, this.box, this.frame);

  factory BookletMapLayout(SkiResort r, Size size, {double pad = S.x3}) {
    final items = <BookletItem>[...r.lifts, ...r.pistes];
    final box = resortLinesBox(r);
    if (box == null || size.isEmpty) {
      return BookletMapLayout._(size, const [], null, null);
    }
    final frame = MercatorFrame.fit(box, size, pad: pad);
    return BookletMapLayout._(size, [
      for (final i in items)
        () {
          final pts = [
            for (final l in i.lines) [for (final p in l) frame.at(p)],
          ];
          final path = Path();
          for (final l in pts) {
            path.addPolygon(l, false);
          }
          return _Shape(
              i, pts, path, i.kind == BookletKind.lift ? _dash(path) : null);
        }(),
    ], box, frame);
  }

  final Size size;
  final List<_Shape> _shapes;

  /// Umriss des Gebiets und seine Lage auf der Fläche, `null` ohne Linien.
  final GeoBox? box;
  final MercatorFrame? frame;

  /// Höhe zur Breite, passend zum Umriss des Gebiets.
  static double aspectOf(SkiResort r) {
    final box = resortLinesBox(r);
    if (box == null) return 1;
    final k = math.cos(box.center.lat * math.pi / 180);
    final w = (box.maxLng - box.minLng) * k, h = box.maxLat - box.minLat;
    return w <= 0 ? 1.1 : (h / w).clamp(.6, 1.1).toDouble();
  }

  static Path _dash(Path src) {
    final out = Path();
    for (final m in src.computeMetrics()) {
      for (var s = 0.0; s < m.length; s += 7) {
        out.addPath(m.extractPath(s, math.min(s + 4, m.length)), Offset.zero);
      }
    }
    return out;
  }

  Offset? centerOf(BookletItem? i) {
    for (final s in _shapes) {
      if (i != null && s.item.kind == i.kind && s.item.id == i.id) {
        return s.path.getBounds().center;
      }
    }
    return null;
  }

  /// Nächster Eintrag zu [p], höchstens [slop] entfernt.
  BookletItem? hit(Offset p, double slop) {
    BookletItem? best;
    var bestD = slop;
    for (final s in _shapes) {
      for (final l in s.pts) {
        for (var i = 1; i < l.length; i++) {
          final d = _segDist(p, l[i - 1], l[i]);
          if (d < bestD) {
            bestD = d;
            best = s.item;
          }
        }
      }
    }
    return best;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a, len2 = ab.distanceSquared;
    final t = len2 == 0
        ? 0.0
        : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - a - ab * t).distance;
  }
}

class BookletMapPainter extends CustomPainter {
  BookletMapPainter({
    required this.layout,
    required this.progress,
    required this.p,
    this.selected,
    this.zoom,
    this.onMap = false,
  }) : super(repaint: zoom);

  final BookletMapLayout layout;
  final ResortProgress progress;
  final P p;
  final BookletItem? selected;

  /// Beim Zoomen bleiben die Linien gleich dünn.
  final TransformationController? zoom;

  /// Auf dem Kartenbild stehen auch offene Pisten kräftiger da, und alle
  /// Linien bekommen einen Saum, damit sie sich vom Untergrund abheben.
  final bool onMap;

  @override
  void paint(Canvas canvas, Size size) {
    final z = zoom?.value.getMaxScaleOnAxis() ?? 1;
    Paint pen(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w / z
      ..color = c;

    bool isSel(_Shape s) =>
        selected != null &&
        s.item.kind == selected!.kind &&
        s.item.id == selected!.id;

    if (onMap) {
      final seam = p.card.withValues(alpha: .6);
      for (final s in layout._shapes) {
        final done = progress.of(s.item).done;
        canvas.drawPath(
            s.path, pen(seam, s.dashed != null ? 2.8 : (done ? 5.6 : 3.8)));
      }
    }
    // Erst Lifte, dann offene, dann gefahrene Pisten: Was zählt, liegt oben.
    for (final done in const [false, true]) {
      for (final s in layout._shapes) {
        if (s.dashed == null || progress.of(s.item).done != done) continue;
        canvas.drawPath(
            s.dashed!,
            pen(p.ink2.withValues(alpha: done ? .95 : (onMap ? .8 : .4)), 1.4));
      }
    }
    for (final done in const [false, true]) {
      for (final s in layout._shapes) {
        final i = s.item;
        if (i is! ResortPiste || progress.of(i).done != done) continue;
        final ink = pisteInk(i.difficulty, p);
        canvas.drawPath(s.path,
            done
                ? pen(ink, 3.2)
                : pen(ink.withValues(alpha: onMap ? .85 : .38), 1.6));
      }
    }
    for (final s in layout._shapes) {
      if (!isSel(s)) continue;
      final i = s.item;
      canvas.drawPath(
          s.path, pen(Pult.orangeFor(p.dark).withValues(alpha: .45), 11));
      canvas.drawPath(s.path,
          pen(i is ResortPiste ? pisteInk(i.difficulty, p) : p.ink, 3.6));
      if (i is ResortPiste) _arrow(canvas, s, z);
    }
  }

  /// Punkt am Start der ausgewählten Piste, damit oben und unten klar sind.
  void _arrow(Canvas canvas, _Shape s, double z) {
    final i = s.item as ResortPiste;
    final first = i.paths.isEmpty ? 0 : i.paths.first.first;
    final at = s.pts[first].first;
    canvas
      ..drawCircle(at, 6 / z, Paint()..color = p.card)
      ..drawCircle(at, 4 / z, Paint()..color = Pult.orangeFor(p.dark));
  }

  @override
  bool shouldRepaint(BookletMapPainter o) =>
      o.layout != layout ||
      o.progress != progress ||
      o.selected != selected ||
      o.onMap != onMap ||
      o.p.dark != p.dark;
}

/// Karte zum Antippen. Mit [zoom] lässt sie sich vergrößern und schieben.
class BookletMap extends StatefulWidget {
  const BookletMap({
    super.key,
    required this.resort,
    required this.progress,
    required this.onSelect,
    required this.semanticLabel,
    this.selected,
    this.zoomable = false,
  });

  final SkiResort resort;
  final ResortProgress progress;
  final BookletItem? selected;
  final ValueChanged<BookletItem?> onSelect;
  final String semanticLabel;
  final bool zoomable;

  @override
  State<BookletMap> createState() => _BookletMapState();
}

class _BookletMapState extends State<BookletMap> {
  final _zoom = TransformationController();
  BookletMapLayout? _layout;
  SkiResort? _of;
  bool _placed = false;

  /// Breite Gebiete lassen im Hochformat viel leer. Die große Karte startet
  /// deshalb näher dran, mit der ausgewählten Piste in der Mitte.
  void _place(BookletMapLayout l) {
    if (_placed || !widget.zoomable) return;
    _placed = true;
    final z = (l.size.height / l.size.width /
            BookletMapLayout.aspectOf(widget.resort))
        .clamp(1.0, 2.2)
        .toDouble();
    if (z == 1) return;
    final at = l.centerOf(widget.selected) ?? l.size.center(Offset.zero);
    double shift(double focus, double extent) =>
        (extent / 2 - focus * z).clamp(extent * (1 - z), 0.0).toDouble();
    _zoom.value = Matrix4.identity()
      ..translateByDouble(
          shift(at.dx, l.size.width), shift(at.dy, l.size.height), 0, 1)
      ..scaleByDouble(z, z, 1, 1);
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  BookletMapLayout _layoutFor(Size size) {
    if (_layout?.size != size || !identical(_of, widget.resort)) {
      _layout = BookletMapLayout(widget.resort, size);
      _of = widget.resort;
    }
    return _layout!;
  }

  @override
  Widget build(BuildContext c) => BasemapBuilder(
        builder: (c, store) => LayoutBuilder(builder: (c, box) {
          final size = box.biggest;
          final layout = _layoutFor(size);
          _place(layout);
          final frame = layout.frame;
          final onMap = frame != null && store.covers(layout.box!);
          final zoom = widget.zoomable ? _zoom : null;
          final lines = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.onSelect(layout.hit(
                d.localPosition, 24 / _zoom.value.getMaxScaleOnAxis())),
            child: CustomPaint(
              size: size,
              painter: BookletMapPainter(
                layout: layout,
                progress: widget.progress,
                p: P.of(c),
                selected: widget.selected,
                zoom: zoom,
                onMap: onMap,
              ),
            ),
          );
          final map = onMap
              ? Stack(children: [
                  RepaintBoundary(child: BasemapLayer(frame: frame, zoom: zoom)),
                  lines,
                ])
              : lines;
          return Semantics(
            label: widget.semanticLabel,
            image: true,
            child: RepaintBoundary(
              child: Stack(children: [
                widget.zoomable
                    ? InteractiveViewer(
                        transformationController: _zoom,
                        maxScale: 14,
                        child: map,
                      )
                    : map,
                if (onMap)
                  const Positioned(right: 0, bottom: 0, child: BasemapCredit()),
              ]),
            ),
          );
        }),
      );
}
