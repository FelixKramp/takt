// Ein Ring als Drehregler: Teilstriche statt Bogen.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../ui2/screens/home_screen.dart' show RingView;
import '../../ui2/ui2.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'visibility.dart';

const kDialTicks = 48;

/// Wie viele Teilstriche leuchten. Ohne Füllstand bleibt der Ring leer.
int dialLitTicks(double? frac, {int total = kDialTicks}) {
  if (frac == null) return 0;
  return (frac.clamp(0.0, 1.0) * total).round();
}

/// Was in der Mitte steht. Eine Kalibrierung ist Fortschritt, kein Messwert.
String dialCenter(RingView v) {
  if (v.calibrating && v.have != null && v.need != null) {
    return '${v.have}/${v.need}';
  }
  return v.measured ? v.value : '–';
}

class DialRing extends StatelessWidget {
  const DialRing(
    this.view, {
    super.key,
    required this.color,
    this.onTap,
    this.size = 108,
    this.liquidFrac,
    this.peakFrac,
    this.extraSemantics,
    this.liquidTilt = 0.0,
    this.liquidSlosh = 0.0,
    this.liquidPhase = 0.0,
  });

  final RingView view;
  final Color color;
  final VoidCallback? onTap;
  final double size;

  /// Optionaler Füllstand (0…1) im Inneren des Rings (Batterie-Flüssigkeit).
  final double? liquidFrac;

  /// Optionaler Ausgangsstand (0…1, z. B. Morgenladung) als dezente Marke auf
  /// Skala und Innenfläche.
  final double? peakFrac;

  /// Zusätzlicher Text nur für Screenreader (z. B. „von 38 %“).
  final String? extraSemantics;

  /// Neigungswinkel (Radiant), Schwapp-Stärke (0…1) und Wellenphase für die
  /// gyroskop-/sensorgetriebene Flüssigkeit.
  final double liquidTilt, liquidSlosh, liquidPhase;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final muted = view.calibrating || view.provisional;
    return Pressable(
      onTap: onTap,
      semanticLabel: [
        view.label,
        view.value,
        if (view.sub.isNotEmpty) view.sub,
        if (extraSemantics != null && extraSemantics!.isNotEmpty) extraSemantics!,
      ].join('. '),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: DialPainter(
              lit: dialLitTicks(view.frac),
              peakLit: peakFrac == null ? null : dialLitTicks(peakFrac),
              liquidFrac: muted ? null : liquidFrac,
              peakFrac: muted ? null : peakFrac,
              liquidTilt: liquidTilt,
              liquidSlosh: liquidSlosh,
              liquidPhase: liquidPhase,
              litColor: muted ? p.ink3 : color,
              track: p.track,
              knob: p.card,
              line: p.line,
            ),
            child: Padding(
              padding: EdgeInsets.all(size * 0.24),
              child: Center(
                child: StripeDodge(
                  align: 0.5,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(dialCenter(view),
                        style: Pult.digits(size * 0.26, muted ? p.ink3 : p.ink)),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: S.x2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(view.label, style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
        ),
        if (view.sub.isNotEmpty)
          StripeDodge(
            line: true,
            child: Text(view.sub,
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink3)),
          ),
      ]),
    );
  }
}

class DialPainter extends CustomPainter {
  DialPainter({
    required this.lit,
    required this.litColor,
    required this.track,
    required this.knob,
    required this.line,
    this.peakLit,
    this.liquidFrac,
    this.peakFrac,
    this.liquidTilt = 0.0,
    this.liquidSlosh = 0.0,
    this.liquidPhase = 0.0,
  });

  final int lit;
  final int? peakLit;
  final double? liquidFrac, peakFrac;
  final double liquidTilt, liquidSlosh, liquidPhase;
  final Color litColor, track, knob, line;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    final inner = outer * 0.8;
    final knobRadius = outer * 0.68;
    final paint = Paint()
      ..strokeWidth = size.width * 0.024
      ..strokeCap = StrokeCap.butt;
    final peak = peakLit ?? 0;
    for (var i = 0; i < kDialTicks; i++) {
      final a = -math.pi / 2 + i / kDialTicks * 2 * math.pi;
      final d = Offset(math.cos(a), math.sin(a));
      if (i < lit) {
        paint.color = litColor;
      } else if (i < peak) {
        paint.color = litColor.withValues(alpha: 0.34);
      } else {
        paint.color = track;
      }
      canvas.drawLine(center + d * inner, center + d * outer, paint);
    }
    // Prägnante Morgen-Marke auf der äußeren Skala (Peak-Hold-Zeiger).
    if (peak > lit && peak <= kDialTicks) {
      final a = -math.pi / 2 + (peak - 0.5) / kDialTicks * 2 * math.pi;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + d * (inner - outer * 0.05),
        center + d * (outer + outer * 0.02),
        Paint()
          ..color = litColor
          ..strokeWidth = size.width * 0.036
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(center, knobRadius, Paint()..color = knob);

    if (liquidFrac != null) {
      final f = liquidFrac!.clamp(0.0, 1.0);
      final knobRect = Rect.fromCircle(center: center, radius: knobRadius);
      canvas.save();
      canvas.clipPath(Path()..addOval(knobRect));
      final leftX = center.dx - knobRadius;
      final rightX = center.dx + knobRadius;
      final fillTop = center.dy + knobRadius - (2 * knobRadius * f);

      // Verbrauchte Zone zwischen Morgenstand und aktuellem Flüssigkeitsstand.
      if (peakFrac != null) {
        final pf = peakFrac!.clamp(0.0, 1.0);
        if (pf > f + 0.015 && pf < 0.99) {
          final py = center.dy + knobRadius - (2 * knobRadius * pf);
          canvas.drawRect(
            Rect.fromLTRB(leftX, py, rightX, fillTop),
            Paint()..color = litColor.withValues(alpha: 0.09),
          );
          canvas.drawLine(
            Offset(leftX, py),
            Offset(rightX, py),
            Paint()
              ..color = litColor.withValues(alpha: 0.78)
              ..strokeWidth = 1.6,
          );
        }
      }

      if (f > 0) {
        canvas.save();
        if (liquidTilt.abs() > 0.002) {
          canvas.translate(center.dx, center.dy);
          canvas.rotate(liquidTilt);
          canvas.translate(-center.dx, -center.dy);
        }
        // Überbreite für schräge Neigung, damit beim Kippen keine Kante sichtbar wird.
        final extL = center.dx - knobRadius * 1.5;
        final extR = center.dx + knobRadius * 1.5;
        final extB = center.dy + knobRadius * 1.5;
        final span = extR - extL;
        final canWave = f > 0.04 && f < 0.96;
        final slosh = liquidSlosh.clamp(0.0, 1.0);
        final amp = canWave ? knobRadius * (0.055 + 0.115 * slosh) : 0.0;

        Path buildWave(double freq1, double freq2, double p1, double p2, double scale) {
          const steps = 28;
          final path = Path();
          for (var i = 0; i <= steps; i++) {
            final u = i / steps;
            final x = extL + span * u;
            final y = fillTop +
                (canWave
                    ? amp *
                        scale *
                        (math.sin(u * math.pi * freq1 + p1) +
                            0.38 * math.sin(u * math.pi * freq2 + p2))
                    : 0.0);
            if (i == 0) {
              path.moveTo(x, y);
            } else {
              path.lineTo(x, y);
            }
          }
          return path;
        }

        // Hintere Welle (tiefer, langsamer, leicht versetzt für räumliche Tiefe).
        if (canWave) {
          final backWave = buildWave(2.2, 3.8, -liquidPhase * 0.75 + 1.6, liquidPhase * 0.5, 0.85);
          final backFill = Path.from(backWave)
            ..lineTo(extR, extB)
            ..lineTo(extL, extB)
            ..close();
          canvas.drawPath(backFill, Paint()..color = litColor.withValues(alpha: 0.18));
        }

        // Vordere Hauptwelle mit öligem Verlauf und weicher Oberflächenkante.
        final frontWave = buildWave(2.6, 4.4, liquidPhase, -liquidPhase * 1.15 + 0.7, 1.0);
        final frontFill = Path.from(frontWave)
          ..lineTo(extR, extB)
          ..lineTo(extL, extB)
          ..close();
        canvas.drawPath(
          frontFill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                litColor.withValues(alpha: 0.42),
                litColor.withValues(alpha: 0.17),
              ],
            ).createShader(Rect.fromLTRB(extL, fillTop - amp * 1.5, extR, extB)),
        );
        if (f < 0.99) {
          canvas.drawPath(
            frontWave,
            Paint()
              ..color = litColor.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..strokeJoin = StrokeJoin.round,
          );
        }
        canvas.restore();
      }
      canvas.restore();
    }

    canvas.drawCircle(
        center,
        knobRadius,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(DialPainter o) =>
      o.lit != lit ||
      o.peakLit != peakLit ||
      o.liquidFrac != liquidFrac ||
      o.peakFrac != peakFrac ||
      o.liquidTilt != liquidTilt ||
      o.liquidSlosh != liquidSlosh ||
      o.liquidPhase != liquidPhase ||
      o.litColor != litColor ||
      o.track != track ||
      o.knob != knob ||
      o.line != line;
}

/// Wrapper für den Batterie-Ring: abonniert den nativen Neigungs-Stream
/// (`takt/tilt`), solange Heute sichtbar ist, und bewegt die Flüssigkeit träge
/// wie Öl mit laufenden Oberflächenwellen.
class TaktLiquidDialRing extends StatefulWidget {
  const TaktLiquidDialRing(
    this.view, {
    super.key,
    required this.color,
    this.onTap,
    this.size = 108,
    this.liquidFrac,
    this.peakFrac,
    this.extraSemantics,
  });

  final RingView view;
  final Color color;
  final VoidCallback? onTap;
  final double size;
  final double? liquidFrac, peakFrac;
  final String? extraSemantics;

  @override
  State<TaktLiquidDialRing> createState() => _TaktLiquidDialRingState();
}

class _TaktLiquidDialRingState extends State<TaktLiquidDialRing>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _channel = EventChannel('takt/tilt');
  StreamSubscription<dynamic>? _sub;
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;

  double _rawTarget = 0.0;
  double _smoothTarget = 0.0;
  double _tilt = 0.0;
  double _vel = 0.0;
  double _slosh = 0.0;
  double _phase = 0.0;
  double _prevAx = 0.0;
  bool _hasPrev = false;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    taktTodayVisible.addListener(_syncSub);
    _syncSub();
  }

  @override
  void didUpdateWidget(TaktLiquidDialRing old) {
    super.didUpdateWidget(old);
    if ((old.liquidFrac == null) != (widget.liquidFrac == null)) _syncSub();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncSub();
  }

  void _syncSub() {
    final want = widget.liquidFrac != null && taktTodayVisible.value && _resumed;
    if (want && _sub == null) {
      try {
        _sub = _channel.receiveBroadcastStream().listen(
          _onSample,
          onError: (_) => _stopSub(),
          cancelOnError: true,
        );
      } catch (_) {
        _sub = null;
      }
    } else if (!want && _sub != null) {
      _stopSub();
    }
  }

  void _ensureTicker() {
    if (_ticker != null) {
      if (!_ticker!.isActive) {
        _lastTick = Duration.zero;
        _ticker!.start();
      }
      return;
    }
    _ticker = createTicker(_onTick)..start();
  }

  void _stopSub() {
    _sub?.cancel();
    _sub = null;
    _ticker?.stop();
    _lastTick = Duration.zero;
    _hasPrev = false;
  }

  void _onSample(dynamic event) {
    if (!mounted || event is! List || event.length < 2) return;
    final ax = (event[0] as num).toDouble();
    final ay = (event[1] as num).toDouble();
    final rawAngle = math.atan2(ax, ay.abs() < 1.2 ? 9.81 : ay);
    _rawTarget = rawAngle.clamp(-0.48, 0.48);

    if (_hasPrev) {
      final deltaAx = (ax - _prevAx).abs();
      // Impuls beim Kippen/Schütteln, sanft gedämpft für ölige Trägheit.
      final impulse = ((deltaAx - 0.35) / 11.0).clamp(0.0, 1.0);
      if (impulse > 0) {
        _slosh = (_slosh + impulse * 0.45).clamp(0.0, 1.0);
      }
    }
    _prevAx = ax;
    _hasPrev = true;
    _ensureTicker();
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.004, 0.05);
    _lastTick = elapsed;
    final step = dt * 60.0;

    // Stark geglättetes Ziel + träge Feder mit hoher Viskosität (wie Öl).
    _smoothTarget += (_rawTarget - _smoothTarget) * (0.055 * step).clamp(0.0, 0.25);
    final force = (_smoothTarget - _tilt) * 0.038 * step;
    _vel = (_vel + force) * math.pow(0.86, step).toDouble();
    _tilt = (_tilt + _vel).clamp(-0.52, 0.52);

    // Auch Neigungsbewegung selbst erzeugt leichte Wellen.
    final motionWave = (_vel.abs() * 6.0).clamp(0.0, 0.55);
    _slosh = math.max(_slosh * math.pow(0.965, step).toDouble(), motionWave).clamp(0.0, 1.0);
    // Kontinuierliche, ruhige Grundbewegung der Wellen.
    _phase += (0.045 + _slosh * 0.14) * step;

    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    taktTodayVisible.removeListener(_syncSub);
    _stopSub();
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DialRing(
        widget.view,
        color: widget.color,
        onTap: widget.onTap,
        size: widget.size,
        liquidFrac: widget.liquidFrac,
        peakFrac: widget.peakFrac,
        extraSemantics: widget.extraSemantics,
        liquidTilt: _tilt,
        liquidSlosh: _slosh,
        liquidPhase: _phase,
      );
}
