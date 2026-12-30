// Feature 23, B7: Eine GPS-Lücke bleibt auf jeder Zeichnung offen, und nur sie.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/ski/run/run_painters.dart';
import 'package:openstrap_edge/takt/ski/run/run_track.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/takt/ski/ski_painters.dart';
import 'package:openstrap_edge/ui2/theme.dart' show P;

import 'support/run_fixture.dart';

/// Malt [painter] und sagt, ob rund um einen Punkt etwas zu sehen ist.
Future<bool Function(Offset)> _drawn(CustomPainter painter, Size size) async {
  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), size);
  final w = size.width.toInt(), h = size.height.toInt();
  final img = await rec.endRecording().toImage(w, h);
  final ByteData px = (await img.toByteData())!;
  return (o) {
    for (var x = o.dx.round() - 1; x <= o.dx.round() + 1; x++) {
      for (var y = o.dy.round() - 1; y <= o.dy.round() + 1; y++) {
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        if (px.getUint8((y * w + x) * 4 + 3) > 40) return true;
      }
    }
    return false;
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = skiDay(const [
    [Leg(30, 12, 15), Leg(20, 12, 15, blind: true), Leg(30, 12, 15)],
  ]);
  final track = RunTrack.of(day, day.runs.single);
  final hole = track.gap.indexOf(true);
  const size = Size(360, 300), p = P(true);

  test('B7: die Karte der Abfahrt', () async {
    expect(track.gap.where((g) => g), hasLength(1));
    final l = RunMapLayout(track, null, size);
    final drawn = await _drawn(RunMapPainter(l, p, onMap: true), size);
    expect(drawn((l.pts[hole - 1] + l.pts[hole]) / 2), isFalse);
    for (final i in [5, hole - 1, hole, hole + 10]) {
      expect(drawn(l.pts[i]), isTrue, reason: 'Punkt $i');
    }
  });

  test('B7: das Profil mit Höhe, Tempo und Fläche', () async {
    final drawn = await _drawn(RunProfilePainter(track, p), size);
    final f = RunProfileFrame(track, size);
    double x(int i) => f.xOf(track.distM[i]);
    bool column(double x) => [
          for (var y = 0.0; y < size.height; y += 2) drawn(Offset(x, y)),
        ].contains(true);
    expect(x(hole) - x(hole - 1), greaterThan(40));
    expect(column((x(hole - 1) + x(hole)) / 2), isFalse);
    expect(column(x(hole - 1) - 4), isTrue);
    expect(column(x(hole) + 4), isTrue);
  });

  test('B7: die Karte des Tages, auch bei sehr vielen Punkten', () async {
    for (final kind in [SkiSegmentKind.downhill, SkiSegmentKind.lift]) {
      for (final n in [200, 22000]) {
        // Acht Fahrten untereinander, hin und her. Die Lücke liegt in der
        // fünften, die von links nach rechts geht.
        final lap = n ~/ 8, from = 4 * lap + lap ~/ 3, to = 4 * lap + 2 * lap ~/ 3;
        Offset at(int i) {
          final k = math.min(i ~/ lap, 7), s = (i - k * lap) / lap;
          return Offset(20 + (k.isEven ? s : 1 - s) * 320, 40.0 + k * 30);
        }

        final seen = [
          for (var i = 0; i < n; i++) if (i <= from || i >= to) i,
        ];
        final drawn = await _drawn(
            SkiRoutePainter(
              pts: [for (final i in seen) at(i)],
              absolute: true,
              gaps: [for (final i in seen) i >= to ? 1 : 0],
              seam: const Color(0xFF000000),
              profile: [
                for (final i in seen)
                  SkiProfilePoint(tsMs: i * 1000, kind: kind, speedMps: 12),
              ],
              maxSpeedMps: 20,
              slowColor: const Color(0xFF0000FF),
              fastColor: const Color(0xFFFF0000),
              liftColor: const Color(0xFF00FF00),
              pauseColor: const Color(0xFF888888),
              pinStart: const Color(0xFFFFFFFF),
              pinEnd: const Color(0xFFFFFFFF),
              pinInk: const Color(0xFF000000),
            ),
            size);
        // Die runden Enden ragen ein paar Bildpunkte ins Loch.
        final a = at(from), b = at(to), name = '$kind, $n Punkte';
        for (var x = a.dx + 6; x < b.dx - 6; x++) {
          expect(drawn(Offset(x, a.dy)), isFalse, reason: name);
        }
        for (final i in seen) {
          // Die Ecken beim Wenden rundet das Ausdünnen ab.
          if (math.min(i % lap, lap - i % lap) < n ~/ 400) continue;
          expect(drawn(at(i)), isTrue, reason: '$name, Punkt $i von $from–$to');
        }
      }
    }
  });
}
