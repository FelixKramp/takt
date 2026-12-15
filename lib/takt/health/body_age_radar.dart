// Feature 19: Faktoren-Radar (7 Tage vs. 30 Tage in Prozent vom Ziel) im
// Körperalter-Screen (WO1–WO3, WO9).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui2/grammar.dart' show Surface;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'week_overview.dart';

/// Karte mit dem Faktoren-Radar (WO1–WO3, WO9).
/// Zeigt 7 Tage (orange gefüllt) und 30 Tage (blau gestrichelt) rund um den
/// 100-%-Zielring. Ein Tipp auf eine Achse ruft [onSelectFactor] mit dem
/// Faktorschlüssel auf.
class TaktBodyAgeRadarCard extends StatelessWidget {
  const TaktBodyAgeRadarCard({
    super.key,
    required this.data,
    this.onSelectFactor,
  });

  final RadarData data;
  final ValueChanged<String>? onSelectFactor;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final orange = Pult.orangeFor(p.dark);
    final blue = p.dark ? Pult.blueOnDark : Pult.blue;

    return Surface(
      key: const ValueKey('takt-body-age-radar-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            de ? 'Faktoren-Radar' : 'Factor radar',
            style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: S.x2),
          Wrap(
            spacing: S.x3,
            runSpacing: S.x1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (data.hasAnyRecent)
                _LegendItem(
                  swatch: _LegendSwatch.filled(orange),
                  label: de ? '7 Tage' : '7 days',
                  color: p.ink2,
                ),
              _LegendItem(
                swatch: _LegendSwatch.dashed(blue),
                label: de ? '30 Tage' : '30 days',
                color: p.ink2,
              ),
              _LegendItem(
                swatch: _LegendSwatch.ring(p.ink2.withValues(alpha: 0.55)),
                label: de ? 'Ring = 100 % Ziel' : 'Ring = 100% target',
                color: p.ink3,
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          _RadarCanvas(
            data: data,
            de: de,
            orange: orange,
            blue: blue,
            p: p,
            onSelectFactor: onSelectFactor,
          ),
          const SizedBox(height: S.x2),
          Text(
            de
                ? 'Faktor antippen, um zur Zeile zu springen'
                : 'Tap a factor to jump to its row',
            style: F.over.copyWith(color: p.ink3),
          ),
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch._({required this.color, required this.kind});

  const _LegendSwatch.filled(Color color) : this._(color: color, kind: 0);
  const _LegendSwatch.dashed(Color color) : this._(color: color, kind: 1);
  const _LegendSwatch.ring(Color color) : this._(color: color, kind: 2);

  final Color color;
  final int kind;

  @override
  Widget build(BuildContext c) {
    if (kind == 0) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.30),
          border: Border.all(color: color, width: 1.8),
          shape: BoxShape.circle,
        ),
      );
    }
    if (kind == 1) {
      return SizedBox(
        width: 16,
        height: 6,
        child: CustomPaint(painter: _DashSwatchPainter(color)),
      );
    }
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.5),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _DashSwatchPainter extends CustomPainter {
  const _DashSwatchPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    canvas.drawLine(Offset(0, y), Offset(5, y), paint);
    canvas.drawLine(Offset(9, y), Offset(15, y), paint);
  }

  @override
  bool shouldRepaint(_DashSwatchPainter old) => old.color != color;
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.swatch,
    required this.label,
    required this.color,
  });

  final Widget swatch;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          swatch,
          const SizedBox(width: S.x1),
          Flexible(
            child: StripeDodge(
              line: true,
              child: Text(label, style: F.over.copyWith(color: color)),
            ),
          ),
        ],
      );
}

class _RadarCanvas extends StatelessWidget {
  const _RadarCanvas({
    required this.data,
    required this.de,
    required this.orange,
    required this.blue,
    required this.p,
    this.onSelectFactor,
  });

  final RadarData data;
  final bool de;
  final Color orange;
  final Color blue;
  final P p;
  final ValueChanged<String>? onSelectFactor;

  double _angleFor(int i, int count) =>
      -math.pi / 2 + i * (2 * math.pi / count);

  @override
  Widget build(BuildContext c) {
    final scale = MediaQuery.textScalerOf(c).scale(1.0).clamp(1.0, 2.2);
    final axes = data.axes;
    final count = axes.length;

    return LayoutBuilder(
      builder: (c, box) {
        final width = box.maxWidth;
        final labelW = (width * 0.25).clamp(62.0, 88.0);
        final labelH = (24.0 * scale).clamp(24.0, 52.0);
        const labelGap = 10.0;
        final padY = labelH + labelGap;
        final radius = math.max(
          40.0,
          math.min(width / 2 - labelW - labelGap, 88.0),
        );
        final height = radius * 2 + padY * 2;
        final center = Offset(width / 2, height / 2);

        return SizedBox(
          width: width,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapUp: onSelectFactor == null
                      ? null
                      : (details) {
                          final local = details.localPosition - center;
                          if (local.distance < 8 || local.distance > radius * 1.25) {
                            return;
                          }
                          var bestIdx = 0;
                          var bestDiff = double.infinity;
                          final tapAngle = math.atan2(local.dy, local.dx);
                          for (var i = 0; i < count; i++) {
                            var diff = (tapAngle - _angleFor(i, count)).abs();
                            if (diff > math.pi) diff = 2 * math.pi - diff;
                            if (diff < bestDiff) {
                              bestDiff = diff;
                              bestIdx = i;
                            }
                          }
                          onSelectFactor!(axes[bestIdx].key);
                        },
                  child: CustomPaint(
                    key: const ValueKey('takt-radar-paint'),
                    painter: _RadarPainter(
                      data: data,
                      center: center,
                      radius: radius,
                      orange: orange,
                      blue: blue,
                      lineColor: p.line,
                      ring100Color: p.ink2.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < count; i++)
                _buildAxisLabel(
                  axis: axes[i],
                  angle: _angleFor(i, count),
                  center: center,
                  radius: radius,
                  width: width,
                  height: height,
                  labelW: labelW,
                  labelH: labelH,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAxisLabel({
    required RadarAxis axis,
    required double angle,
    required Offset center,
    required double radius,
    required double width,
    required double height,
    required double labelW,
    required double labelH,
  }) {
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    final anchorX = center.dx + (radius + 10) * cosA;
    final anchorY = center.dy + (radius + 10) * sinA;

    final double left;
    final TextAlign align;
    if (cosA.abs() < 0.22) {
      left = (anchorX - labelW / 2).clamp(0.0, math.max(0.0, width - labelW));
      align = TextAlign.center;
    } else if (cosA > 0) {
      left = anchorX.clamp(0.0, math.max(0.0, width - labelW));
      align = TextAlign.left;
    } else {
      left = (anchorX - labelW).clamp(0.0, math.max(0.0, width - labelW));
      align = TextAlign.right;
    }

    final double top;
    if (sinA < -0.55) {
      top = (anchorY - labelH).clamp(0.0, math.max(0.0, height - labelH));
    } else if (sinA > 0.55) {
      top = anchorY.clamp(0.0, math.max(0.0, height - labelH));
    } else {
      top = (anchorY - labelH / 2).clamp(0.0, math.max(0.0, height - labelH));
    }

    final semantic = de
        ? '${axis.factor.label(true)}: 30 Tage ${axis.percent30} Prozent'
            '${axis.percent7 != null ? ', 7 Tage ${axis.percent7} Prozent' : ''}'
        : '${axis.factor.label(false)}: 30 days ${axis.percent30} percent'
            '${axis.percent7 != null ? ', 7 days ${axis.percent7} percent' : ''}';

    return Positioned(
      left: left,
      top: top,
      width: labelW,
      height: labelH,
      child: Semantics(
        button: onSelectFactor != null,
        label: semantic,
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('takt-radar-axis-${axis.key}'),
          behavior: HitTestBehavior.opaque,
          onTap: onSelectFactor == null ? null : () => onSelectFactor!(axis.key),
          child: Align(
            alignment: align == TextAlign.center
                ? Alignment.center
                : (align == TextAlign.left
                    ? Alignment.centerLeft
                    : Alignment.centerRight),
            child: Text(
              axis.shortLabel(de),
              textAlign: align,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.over.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({
    required this.data,
    required this.center,
    required this.radius,
    required this.orange,
    required this.blue,
    required this.lineColor,
    required this.ring100Color,
  });

  final RadarData data;
  final Offset center;
  final double radius;
  final Color orange;
  final Color blue;
  final Color lineColor;
  final Color ring100Color;

  Offset _point(int i, int count, double ratio) {
    final angle = -math.pi / 2 + i * (2 * math.pi / count);
    final r = (ratio / kRadarMaxRatio).clamp(0.0, 1.0) * radius;
    return Offset(
      center.dx + r * math.cos(angle),
      center.dy + r * math.sin(angle),
    );
  }

  void _drawDashedPath(Canvas canvas, Path path, Paint paint) {
    const dashLen = 5.0;
    const gapLen = 4.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist = next + gapLen;
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final axes = data.axes;
    final count = axes.length;
    if (count < 3) return;

    // Hilfsringe: 50 %, 100 % (betont), 150 % Außenrand
    final guidePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final ring100Paint = Paint()
      ..color = ring100Color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(center, radius * (0.5 / kRadarMaxRatio), guidePaint);
    canvas.drawCircle(center, radius * (1.0 / kRadarMaxRatio), ring100Paint);
    canvas.drawCircle(center, radius, guidePaint);

    // Achsen-Speichen
    for (var i = 0; i < count; i++) {
      canvas.drawLine(center, _point(i, count, kRadarMaxRatio), guidePaint);
    }

    // 30-Tage-Polygon (blau gestrichelt)
    final path30 = Path();
    for (var i = 0; i < count; i++) {
      final pt = _point(i, count, axes[i].ratio30);
      if (i == 0) {
        path30.moveTo(pt.dx, pt.dy);
      } else {
        path30.lineTo(pt.dx, pt.dy);
      }
    }
    path30.close();

    canvas.drawPath(
      path30,
      Paint()
        ..color = blue.withValues(alpha: 0.07)
        ..style = PaintingStyle.fill,
    );
    _drawDashedPath(
      canvas,
      path30,
      Paint()
        ..color = blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // 7-Tage-Polygon (orange gefüllt) — nur gemessene Punkte, nie 0 erfinden
    final recentPts = <Offset>[
      for (var i = 0; i < count; i++)
        if (axes[i].ratio7 != null) _point(i, count, axes[i].ratio7!),
    ];
    if (recentPts.length >= 3) {
      final path7 = Path()..moveTo(recentPts.first.dx, recentPts.first.dy);
      for (var i = 1; i < recentPts.length; i++) {
        path7.lineTo(recentPts[i].dx, recentPts[i].dy);
      }
      path7.close();
      canvas.drawPath(
        path7,
        Paint()
          ..color = orange.withValues(alpha: 0.22)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        path7,
        Paint()
          ..color = orange
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final dotPaint = Paint()
      ..color = orange
      ..style = PaintingStyle.fill;
    for (final pt in recentPts) {
      canvas.drawCircle(pt, 3.0, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.data != data ||
      old.center != center ||
      old.radius != radius ||
      old.orange != orange ||
      old.blue != blue ||
      old.lineColor != lineColor ||
      old.ring100Color != ring100Color;
}
