// Feature 23 – Karte und Profil einer Abfahrt. Das Feste (Linien, Flächen)
// und der laufende Punkt sind getrennte Maler: Beim Abspielen wird nur der
// Punkt neu gezeichnet.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import '../booklet/basemap_tiles.dart';
import '../booklet/booklet_map.dart' show pisteInk;
import '../booklet/booklet_models.dart';
import '../ski_models.dart';
import 'run_track.dart';

/// Farbe eines Tempos: langsam blau, schnell orange, wie auf der Tageskarte.
Color speedInk(double mps, double topMps, P p) {
  final top = math.max(topMps, 8.0);
  return Color.lerp(p.dark ? Pult.blueOnDark : Pult.blue,
      Pult.orangeFor(p.dark), ((mps - 3) / (top - 3)).clamp(0.0, 1.0))!;
}

Color gradeInk(SkiSlopeGrade g, P p) => switch (g) {
      SkiSlopeGrade.blue => pisteInk(PisteDifficulty.blue, p),
      SkiSlopeGrade.red => pisteInk(PisteDifficulty.red, p),
      SkiSlopeGrade.black => pisteInk(PisteDifficulty.black, p),
    };

/// Lage der Abfahrt und ihrer Nachbarpisten auf der Kartenfläche.
class RunMapLayout {
  RunMapLayout._(this.track, this.size, this.box, this.frame, this.pts,
      this._others);

  factory RunMapLayout(RunTrack track, SkiResort? resort, Size size) {
    var box = GeoBox.of(track.pts)!;
    // Kurze Abfahrten nicht bis zur Unschärfe vergrößern.
    final span = geoDist((lat: box.minLat, lng: box.minLng),
        (lat: box.maxLat, lng: box.maxLng));
    if (span < 500) box = box.grow((500 - span) / 2);
    final frame = MercatorFrame.fit(box, size, pad: S.x6);
    final near = box.grow(1500);
    return RunMapLayout._(track, size, box, frame,
        [for (final p in track.pts) frame.at(p)], [
      if (resort != null)
        for (final i in <BookletItem>[...resort.lifts, ...resort.pistes])
          for (final l in i.lines)
            if (GeoBox.of(l)?.overlaps(near) ?? false)
              (i, [for (final p in l) frame.at(p)]),
    ]);
  }

  final RunTrack track;
  final Size size;
  final GeoBox box;
  final MercatorFrame frame;
  final List<Offset> pts;
  final List<(BookletItem, List<Offset>)> _others;

  /// Der Messpunkt, der [o] am nächsten liegt.
  int nearest(Offset o) {
    var best = 0;
    for (var i = 1; i < pts.length; i++) {
      if ((pts[i] - o).distanceSquared < (pts[best] - o).distanceSquared) {
        best = i;
      }
    }
    return best;
  }
}

class RunMapPainter extends CustomPainter {
  RunMapPainter(this.layout, this.p, {required this.onMap});
  final RunMapLayout layout;
  final P p;
  final bool onMap;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    Paint pen(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w
      ..color = c;
    for (final (item, line) in layout._others) {
      canvas.drawPath(
          Path()..addPolygon(line, false),
          item is ResortPiste
              ? pen(pisteInk(item.difficulty, p).withValues(alpha: .42), 1.6)
              : pen(p.ink2.withValues(alpha: .35), 1.2));
    }
    final t = layout.track, pts = layout.pts;
    final seam = Path();
    for (var i = 0; i < pts.length; i++) {
      i == 0 || t.gap[i]
          ? seam.moveTo(pts[i].dx, pts[i].dy)
          : seam.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(seam, pen(p.card.withValues(alpha: onMap ? .75 : 1), 8));
    final top = t.run.maxSpeedMps ?? 0;
    var ink = speedInk(t.speedMps.first ?? 0, top, p);
    for (var i = 1; i < pts.length; i++) {
      // Ohne Tempo (aussortierter Ausreißer) bleibt die Farbe von davor.
      if (t.speedMps[i] case final v?) ink = speedInk(v, top, p);
      if (!t.gap[i]) canvas.drawLine(pts[i - 1], pts[i], pen(ink, 5));
    }
    _pin(canvas, pts.first, p.on(C.green), false);
    _pin(canvas, pts.last, Pult.orangeFor(p.dark), true);
  }

  void _pin(Canvas canvas, Offset o, Color c, bool ring) {
    canvas
      ..drawCircle(o, 7.5, Paint()..color = p.card)
      ..drawCircle(o, 5.5, Paint()..color = c);
    if (ring) canvas.drawCircle(o, 2.5, Paint()..color = p.card);
  }

  @override
  bool shouldRepaint(RunMapPainter o) =>
      o.layout != layout || o.onMap != onMap || o.p.dark != p.dark;
}

/// Der laufende Punkt auf der Karte.
class RunDotPainter extends CustomPainter {
  RunDotPainter(this.layout, this.at, this.p) : super(repaint: at);
  final RunMapLayout layout;
  final ValueListenable<double> at;
  final P p;

  @override
  void paint(Canvas canvas, Size size) {
    final o = layout.frame.at(layout.track.placeAt(at.value));
    final accent = Pult.orangeFor(p.dark);
    canvas
      ..drawCircle(o, 14, Paint()..color = accent.withValues(alpha: .35))
      ..drawCircle(o, 9, Paint()..color = p.card)
      ..drawCircle(o, 7, Paint()..color = p.ink);
  }

  @override
  bool shouldRepaint(RunDotPainter o) =>
      o.layout != layout || o.p.dark != p.dark;
}

/// Wo ein Messpunkt im Profil sitzt.
class RunProfileFrame {
  RunProfileFrame(this.track, this.size);
  final RunTrack track;
  final Size size;

  double xOf(double distM) {
    final all = track.distM.last;
    return all <= 0 ? 0 : distM / all * size.width;
  }

  double distOf(double x) =>
      (x / size.width).clamp(0.0, 1.0) * track.distM.last;

  /// Unten bleibt Platz, damit auch am Ziel noch Farbe zu sehen ist.
  double yOf(double altM) {
    final (lo, hi) = track.altRange;
    return hi <= lo
        ? size.height * .4
        : 6 + (hi - altM) / (hi - lo) * (size.height * .8 - 6);
  }

  double speedY(double mps) {
    final top = math.max(1.0, track.run.maxSpeedMps ?? 1);
    return size.height - 6 - mps / top * (size.height - 18);
  }
}

class RunProfilePainter extends CustomPainter {
  RunProfilePainter(this.track, this.p);
  final RunTrack track;
  final P p;

  @override
  void paint(Canvas canvas, Size size) {
    final f = RunProfileFrame(track, size), n = track.pts.length;
    Offset? alt(int i) => track.altM[i] == null
        ? null
        : Offset(f.xOf(track.distM[i]), f.yOf(track.altM[i]!));
    SkiSlopeGrade? grade(int i) =>
        track.slopeDeg[i] == null ? null : slopeGradeForDeg(track.slopeDeg[i]!);

    // Flächen: je zusammenhängendem Stück gleicher Steilheit ein Vieleck.
    for (var i = 1; i < n;) {
      if (track.gap[i] || alt(i - 1) == null || alt(i) == null) {
        i++;
        continue;
      }
      final g = grade(i), first = i - 1;
      while (i < n && !track.gap[i] && alt(i) != null && grade(i) == g) {
        i++;
      }
      final area = Path()..moveTo(alt(first)!.dx, size.height);
      for (var k = first; k < i; k++) {
        area.lineTo(alt(k)!.dx, alt(k)!.dy);
      }
      area
        ..lineTo(alt(i - 1)!.dx, size.height)
        ..close();
      canvas.drawPath(
          area,
          Paint()
            ..color = (g == null ? p.ink3 : gradeInk(g, p))
                .withValues(alpha: g == null ? .2 : .5));
    }
    void open(double? Function(int) y, Color c, double w) {
      final path = Path();
      var down = false;
      for (var i = 0; i < n; i++) {
        final v = y(i), x = f.xOf(track.distM[i]);
        if (v == null || (track.gap[i] && down)) down = false;
        if (v == null) continue;
        down ? path.lineTo(x, v) : path.moveTo(x, v);
        down = true;
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..strokeWidth = w
            ..color = c);
    }

    open((i) => alt(i)?.dy, p.ink, 1.6);
    double? speed(int i) =>
        track.speedMps[i] == null ? null : f.speedY(track.speedMps[i]!);
    open(speed, p.card.withValues(alpha: .8), 5);
    open(speed, Pult.orangeFor(p.dark), 2.4);
  }

  @override
  bool shouldRepaint(RunProfilePainter o) =>
      o.track != track || o.p.dark != p.dark;
}

/// Strich und Punkt an der gezeigten Stelle.
class RunCursorPainter extends CustomPainter {
  RunCursorPainter(this.track, this.at, this.p) : super(repaint: at);
  final RunTrack track;
  final ValueListenable<double> at;
  final P p;

  @override
  void paint(Canvas canvas, Size size) {
    final f = RunProfileFrame(track, size);
    final x = f.xOf(track.distAt(at.value));
    canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..strokeWidth = 1.6
          ..color = p.ink);
    if (track.speedMps[track.nearest(at.value)] case final v?) {
      canvas
        ..drawCircle(Offset(x, f.speedY(v)), 6.5, Paint()..color = p.card)
        ..drawCircle(Offset(x, f.speedY(v)), 4.5,
            Paint()..color = Pult.orangeFor(p.dark));
    }
  }

  @override
  bool shouldRepaint(RunCursorPainter o) =>
      o.track != track || o.p.dark != p.dark;
}
