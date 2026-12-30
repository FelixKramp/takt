// Feature 21 – CustomPainter für die Ski-Pistenkarte und das Höhen-/Tempo-Profil.
//
// Alle Zeichenroutinen arbeiten rein auf normalisierten / vorbereiteten Daten
// ohne Zufallswerte oder erfundene Punkte.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui2/charts.dart' show AxisSpec;
import 'ski_models.dart';

/// Farbcodierte Ski-Pistenkarte:
///   - Liftabschnitte: dezent gestrichelt ([liftColor])
///   - Abfahrten: kräftig nach Tempo eingefärbt ([slowColor] → [fastColor])
///   - [focusedRunIndex]: hebt genau eine Abfahrt hervor und dimmt den Rest
class SkiRoutePainter extends CustomPainter {
  final List<Offset> pts;
  final List<SkiProfilePoint> profile;
  final double maxSpeedMps;
  final Color slowColor;
  final Color fastColor;
  final Color liftColor;
  final Color pauseColor;
  final Color pinStart;
  final Color pinEnd;
  final Color pinInk;
  final int? focusedRunIndex;

  /// Feature 23: [pts] sind schon Bildpunkte, zum Beispiel auf dem Kartenbild.
  final bool absolute;

  /// Heller oder dunkler Saum, damit sich die Linien vom Kartenbild abheben.
  final Color? seam;

  /// Zahl der GPS-Lücken bis zu jedem Punkt. Darüber wird nicht verbunden.
  final List<int>? gaps;

  const SkiRoutePainter({
    required this.pts,
    required this.profile,
    required this.maxSpeedMps,
    required this.slowColor,
    required this.fastColor,
    required this.liftColor,
    required this.pauseColor,
    required this.pinStart,
    required this.pinEnd,
    required this.pinInk,
    this.focusedRunIndex,
    this.absolute = false,
    this.seam,
    this.gaps,
  });

  /// Wo ein normalisierter Punkt auf der Fläche landet.
  static Offset place(Offset p, Size s) {
    const pad = 12.0;
    final k = math.max(1.0, math.min(s.width - pad * 2, s.height - pad * 2));
    return Offset(
        (s.width - k) / 2 + p.dx * k, (s.height - k) / 2 + p.dy * k);
  }

  @override
  void paint(Canvas cv, Size s) {
    final n = math.min(pts.length, profile.length);
    if (n < 2 || s.width <= 0 || s.height <= 0) return;

    Offset at(int i) => absolute ? pts[i] : place(pts[i], s);
    bool open(int a, int b) =>
        gaps != null && b < n && gaps![a] != gaps![b];

    final speedCeil = math.max(maxSpeedMps, 8.0);
    final stride = math.max(1, n ~/ (s.width * 1.5).round().clamp(60, 1200));
    // Beide Seiten einer GPS-Lücke gehören dazu, sonst fiele mit ihr auch das
    // gemessene Stück daneben weg.
    final drawn = [
      for (var i = 0; i < n; i++)
        if (i % stride == 0 ||
            i == n - 1 ||
            open(i, i + 1) ||
            (i > 0 && open(i - 1, i)))
          i,
    ];
    final steps = [
      for (var k = 1; k < drawn.length; k++) (drawn[k - 1], drawn[k]),
    ];

    if (seam case final c?) {
      final pen = Paint()
        ..strokeCap = StrokeCap.round
        ..color = c;
      for (final (prev, i) in steps) {
        final down = profile[i].kind == SkiSegmentKind.downhill;
        if (open(prev, i) || profile[i].kind == SkiSegmentKind.pause) {
          continue;
        }
        cv.drawLine(at(prev), at(i), pen..strokeWidth = down ? 6.4 : 3.4);
      }
    }

    // Durchgang 1: Lifte, Pausen und (bei Fokus) unbeteiligte Abfahrten im Hintergrund
    for (final (prev, i) in steps) {
      final a = at(prev);
      final b = at(i);
      if (!a.isFinite || !b.isFinite || open(prev, i)) continue;
      final pInfo = profile[i];
      if (pInfo.kind == SkiSegmentKind.lift) {
        _drawDashed(
          cv,
          a,
          b,
          Paint()
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round
            ..color = liftColor.withValues(
                alpha: focusedRunIndex == null
                    ? (seam == null ? 0.55 : 0.9)
                    : (seam == null ? 0.22 : 0.5)),
        );
      } else if (pInfo.kind == SkiSegmentKind.pause) {
        cv.drawLine(
          a,
          b,
          Paint()
            ..strokeWidth = 1.6
            ..color = pauseColor.withValues(alpha: 0.28),
        );
      } else if (focusedRunIndex != null && pInfo.runIndex != focusedRunIndex) {
        cv.drawLine(
          a,
          b,
          Paint()
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round
            ..color =
                fastColor.withValues(alpha: seam == null ? 0.16 : 0.4),
        );
      }
    }

    // Durchgang 2: Aktive Abfahrten im Vordergrund nach Geschwindigkeit gefärbt
    Offset? focusStart;
    Offset? focusEnd;
    for (final (prev, i) in steps) {
      final pInfo = profile[i];
      if (pInfo.kind != SkiSegmentKind.downhill) continue;
      if (focusedRunIndex != null && pInfo.runIndex != focusedRunIndex) continue;
      final a = at(prev);
      final b = at(i);
      if (!a.isFinite || !b.isFinite || open(prev, i)) continue;
      focusStart ??= a;
      focusEnd = b;
      final v = pInfo.speedMps ?? 0.0;
      final t = ((v - 3.0) / (speedCeil - 3.0)).clamp(0.0, 1.0);
      cv.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = focusedRunIndex != null ? 5.0 : 3.8
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(slowColor, fastColor, t)!,
      );
    }

    // Pins: Bei Fokus Start/Ziel der gewählten Abfahrt, sonst Gesamt-Start/Ziel
    final startPin = focusStart ?? at(0);
    final endPin = focusEnd ?? at(n - 1);
    _pin(cv, startPin, pinStart);
    _pin(cv, endPin, pinEnd, ring: true);
  }

  void _drawDashed(Canvas cv, Offset a, Offset b, Paint paint) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1.0) return;
    const dash = 5.0;
    const gap = 4.0;
    var cur = 0.0;
    while (cur < dist) {
      final next = math.min(cur + dash, dist);
      final f0 = cur / dist;
      final f1 = next / dist;
      cv.drawLine(
        Offset(a.dx + dx * f0, a.dy + dy * f0),
        Offset(a.dx + dx * f1, a.dy + dy * f1),
        paint,
      );
      cur += dash + gap;
    }
  }

  void _pin(Canvas cv, Offset o, Color c, {bool ring = false}) {
    if (!o.isFinite) return;
    cv.drawCircle(o, 6.5, Paint()..color = pinInk);
    cv.drawCircle(o, 4.5, Paint()..color = c);
    if (ring) cv.drawCircle(o, 2.2, Paint()..color = pinInk);
  }

  @override
  bool shouldRepaint(covariant SkiRoutePainter o) =>
      o.pts != pts ||
      o.profile != profile ||
      o.focusedRunIndex != focusedRunIndex ||
      o.seam != seam ||
      o.slowColor != slowColor ||
      o.fastColor != fastColor;
}

/// Höhen- & Phasen-Profil für Ski-Sessions mit optionalem Scrub-Marker.
/// Abfahrten werden warm gefüllt, Lifte dezent blau gestrichelt gezeichnet.
class SkiProfilePainter extends CustomPainter {
  final List<SkiProfilePoint> profile;
  final List<double?> displayAlts;
  final AxisSpec axis;
  final Color downhillColor;
  final Color liftColor;
  final Color pauseColor;
  final Color markerInk;
  final int? selectedIndex;
  final int? focusedRunIndex;

  const SkiProfilePainter({
    required this.profile,
    required this.displayAlts,
    required this.axis,
    required this.downhillColor,
    required this.liftColor,
    required this.pauseColor,
    required this.markerInk,
    this.selectedIndex,
    this.focusedRunIndex,
  });

  @override
  void paint(Canvas cv, Size s) {
    final n = math.min(profile.length, displayAlts.length);
    if (n < 2 || s.width <= 0 || s.height <= 0) return;

    double x(int i) => i / (n - 1) * s.width;
    double y(double v) => s.height - axis.t(v) * s.height;

    final stride = math.max(1, n ~/ (s.width * 1.5).round().clamp(60, 800));

    // Füllung unter Abfahrten
    final fillShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        downhillColor.withValues(alpha: 0.34),
        downhillColor.withValues(alpha: 0.03),
      ],
    ).createShader(Offset.zero & s);

    var i = 0;
    while (i < n) {
      if (profile[i].kind != SkiSegmentKind.downhill || displayAlts[i] == null) {
        i += stride;
        continue;
      }
      final runIdx = profile[i].runIndex;
      final isDimmed =
          focusedRunIndex != null && runIdx != focusedRunIndex;
      final start = i;
      var end = i;
      while (end + stride < n &&
          profile[end + stride].kind == SkiSegmentKind.downhill &&
          profile[end + stride].runIndex == runIdx &&
          displayAlts[end + stride] != null) {
        end += stride;
      }
      if (end > start) {
        final area = Path()..moveTo(x(start), s.height);
        for (var k = start; k <= end; k += stride) {
          final v = displayAlts[k];
          if (v != null) area.lineTo(x(k), y(v));
        }
        area
          ..lineTo(x(end), s.height)
          ..close();
        cv.drawPath(
          area,
          Paint()
            ..shader = isDimmed ? null : fillShader
            ..color = isDimmed
                ? downhillColor.withValues(alpha: 0.08)
                : downhillColor,
        );
      }
      i = end + stride;
    }

    // Linien je Segmenttyp
    for (var k = stride; k < n; k += stride) {
      final prev = k - stride;
      final v0 = displayAlts[prev];
      final v1 = displayAlts[k];
      if (v0 == null || v1 == null) continue;
      final p0 = Offset(x(prev), y(v0));
      final p1 = Offset(x(k), y(v1));
      final info = profile[k];
      final isDimmed =
          focusedRunIndex != null && info.runIndex != focusedRunIndex;

      if (info.kind == SkiSegmentKind.downhill) {
        cv.drawLine(
          p0,
          p1,
          Paint()
            ..strokeWidth = isDimmed ? 1.5 : 2.6
            ..strokeCap = StrokeCap.round
            ..color = downhillColor.withValues(alpha: isDimmed ? 0.25 : 1.0),
        );
      } else if (info.kind == SkiSegmentKind.lift) {
        cv.drawLine(
          p0,
          p1,
          Paint()
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round
            ..color = liftColor.withValues(alpha: focusedRunIndex == null ? 0.7 : 0.25),
        );
      } else {
        cv.drawLine(
          p0,
          p1,
          Paint()
            ..strokeWidth = 1.4
            ..color = pauseColor.withValues(alpha: 0.35),
        );
      }
    }

    // Scrub-Linie & Punkt
    final sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < n) {
      final sx = x(sel);
      cv.drawLine(
        Offset(sx, 0),
        Offset(sx, s.height),
        Paint()
          ..strokeWidth = 1.2
          ..color = downhillColor.withValues(alpha: 0.7),
      );
      final sv = displayAlts[sel];
      if (sv != null) {
        final pt = Offset(sx, y(sv));
        cv.drawCircle(pt, 5.5, Paint()..color = markerInk);
        cv.drawCircle(pt, 3.8, Paint()..color = downhillColor);
      }
    }
  }

  @override
  bool shouldRepaint(covariant SkiProfilePainter o) =>
      o.profile != profile ||
      o.displayAlts != displayAlts ||
      o.axis != axis ||
      o.selectedIndex != selectedIndex ||
      o.focusedRunIndex != focusedRunIndex;
}
