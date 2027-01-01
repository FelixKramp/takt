// Feature 25 – Baukasten für Skitage in Tests.
import 'dart:math' as math;

import 'package:openstrap_edge/gps/route_models.dart';

const _t0 = 1798790400000;
const metersPerDegree = 111195.0;

/// Baut einen Skitag Schritt für Schritt. Nach Süden ist vorwärts.
class Day {
  Day({this.stepMs = 1000});
  final int stepMs;
  final pts = <RoutePoint>[];
  double lat = 47.3, lng = 13.4, alt = 2000;
  int ts = _t0;

  void add(double v, {double? alt, double? speed}) => pts.add(RoutePoint(
      seq: pts.length,
      tsMs: ts,
      lat: lat,
      lng: lng,
      alt: alt ?? this.alt,
      accuracy: 4,
      speed: speed ?? v));

  /// [kmh] je Sekunde, [grade] = Höhe je waagerechtem Meter (bergab positiv).
  /// [weave] schwingt quer, wie ein Skifahrer.
  void ride(List<double> kmh, {double grade = .25, double weave = 0}) {
    final dt = stepMs / 1000;
    for (var i = 0; i < kmh.length; i++) {
      final m = kmh[i] / 3.6 * dt;
      final side = weave * math.sin(i * dt * 2 * math.pi / 8);
      ts += stepMs;
      lat -= m * math.sqrt(1 - side * side) / metersPerDegree;
      lng += m * side / (metersPerDegree * math.cos(lat * math.pi / 180));
      alt -= m * grade;
      add(kmh[i] / 3.6);
    }
  }

  void run(double sec, {double kmh = 36, double grade = .25}) => ride([
        for (var i = 0; i < sec * 1000 / stepMs; i++)
          kmh * (1 + .25 * math.sin(i / 5))
      ], grade: grade, weave: .5);

  void lift(double sec, {double grade = .35}) {
    final dt = stepMs / 1000;
    for (var i = 0; i < sec / dt; i++) {
      ts += stepMs;
      lat += 5 * dt / metersPerDegree;
      alt += 5 * dt * grade;
      add(5);
    }
  }

  /// Steht: kein neuer Punkt, bis es weitergeht.
  void stand(int sec) => ts += sec * 1000;

  /// Kein GPS: am Ende steht man [m] weiter und [up] höher.
  void blind(int sec, double m, {double up = 0}) {
    ts += sec * 1000;
    lat -= m / metersPerDegree;
    alt += up;
    add(0);
  }
}

/// Ein Schuss von [base] auf [top] km/h, [hold] Sekunden gehalten.
List<double> dash(double base, double top, int hold) => [
      for (var i = 0; i < 60; i++) base,
      for (var i = 1; i < 5; i++) base + (top - base) * i / 5,
      for (var i = 0; i < hold; i++) top,
      for (var i = 4; i > 0; i--) base + (top - base) * i / 5,
      for (var i = 0; i < 60; i++) base,
    ];
