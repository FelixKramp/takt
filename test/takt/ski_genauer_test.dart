// Feature 25 – Tempo, Hang und Abfahrten wie am echten Skitag (A1, A2, A7).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/gps/route_tracker.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_controller.dart';
import 'package:openstrap_edge/takt/ski/ski_imu.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';

const _t0 = 1798790400000;
const _mPerDeg = 111195.0;

/// Baut einen Skitag Schritt für Schritt. Nach Süden ist vorwärts.
class Day {
  Day({this.stepMs = 1000});
  final int stepMs;
  final pts = <RoutePoint>[];
  double lat = 47.3, lng = 13.4, alt = 2000;
  int ts = _t0;

  void _add(double v, {double? alt, double? speed}) => pts.add(RoutePoint(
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
      lat -= m * math.sqrt(1 - side * side) / _mPerDeg;
      lng += m * side / (_mPerDeg * math.cos(lat * math.pi / 180));
      alt -= m * grade;
      _add(kmh[i] / 3.6);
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
      lat += 5 * dt / _mPerDeg;
      alt += 5 * dt * grade;
      _add(5);
    }
  }

  /// Steht: kein neuer Punkt, bis es weitergeht.
  void stand(int sec) => ts += sec * 1000;

  /// Kein GPS: am Ende steht man [m] weiter und [up] höher.
  void blind(int sec, double m, {double up = 0}) {
    ts += sec * 1000;
    lat -= m / _mPerDeg;
    alt += up;
    _add(0);
  }
}

double _kmh(double? mps) => mps! * 3.6;

List<double> _dash(double base, double top, int hold) => [
      for (var i = 0; i < 60; i++) base,
      for (var i = 1; i < 5; i++) base + (top - base) * i / 5,
      for (var i = 0; i < hold; i++) top,
      for (var i = 4; i > 0; i--) base + (top - base) * i / 5,
      for (var i = 0; i < 60; i++) base,
    ];

void main() {
  test('A1: kurzer Schuss auf 70 km/h kommt durch Aufnahme und Auswertung an',
      () async {
    final day = Day()..ride(_dash(45, 70, 4), grade: .1);
    final stored = <RoutePoint>[];
    final gps = StreamController<GpsSample>();
    final t = RouteTracker(
        sink: (b) async => stored.addAll(b),
        maxSpeedMps: kSkiMaxPlausibleSpeedMps,
        rawSpeed: true);
    t.start(gps.stream);
    for (final p in day.pts) {
      gps.add(GpsSample(
          lat: p.lat,
          lng: p.lng,
          alt: p.alt,
          accuracy: p.accuracy,
          speed: p.speed,
          speedAccuracy: .3,
          tsMs: p.tsMs));
      await Future<void>.delayed(Duration.zero);
    }
    await t.stop();
    final a = analyzeSkiSession(points: stored)!;
    final want = 70 * math.sqrt(1 + .01);
    expect(_kmh(a.maxSpeedMps), closeTo(want, 2));
    expect(_kmh(a.runs.single.maxSpeedMps), closeTo(want, 2));
  });

  test('A1: ein GPS-Sprung für eine Sekunde zählt nie als Höchsttempo', () {
    final kmh = List.filled(120, 40.0)..[60] = 95;
    final day = Day()..ride(kmh, grade: .1);
    expect(_kmh(analyzeSkiSession(points: day.pts)!.maxSpeedMps), lessThan(42));
    // Auch nicht zwei davon direkt nacheinander.
    final two = List.filled(120, 40.0)
      ..[60] = 95
      ..[61] = 95;
    final d2 = Day()..ride(two, grade: .1);
    expect(_kmh(analyzeSkiSession(points: d2.pts)!.maxSpeedMps), lessThan(42));
  });

  test('A1: gehaltenes Tempo zählt auch bei einem Punkt alle 3 Sekunden', () {
    final day = Day(stepMs: 3000)
      ..ride([
        for (var i = 0; i < 20; i++) 40,
        60, 60, 60, //
        for (var i = 0; i < 20; i++) 40,
      ], grade: .1);
    expect(_kmh(analyzeSkiSession(points: day.pts)!.maxSpeedMps),
        closeTo(60.3, 1));
  });

  test('A2: bei 45 % Gefälle sind Tempo und Länge rund 10 % höher', () {
    final day = Day()..ride(List.filled(120, 36.0), grade: .45);
    final a = analyzeSkiSession(points: day.pts)!;
    final f = math.sqrt(1 + .45 * .45);
    expect(_kmh(a.maxSpeedMps), closeTo(36 * f, .8));
    expect(a.runs.single.distanceM, closeTo(1190 * f, 15));
    expect(a.downhillDistanceM, a.runs.single.distanceM);
    // Das Gefälle selbst rechnet weiter mit der waagerechten Strecke.
    expect(a.runs.single.avgSlopeDeg, closeTo(24.2, .4));
  });

  test('A2: springt die Höhe, bleibt es beim waagerechten Wert', () {
    final day = Day()..ride(List.filled(200, 36.0), grade: .1);
    final pts = [
      for (final (i, p) in day.pts.indexed)
        RoutePoint(
            seq: p.seq,
            tsMs: p.tsMs,
            lat: p.lat,
            lng: p.lng,
            alt: i >= 100 ? p.alt! - 120 : p.alt,
            accuracy: p.accuracy,
            speed: p.speed),
    ];
    expect(_kmh(analyzeSkiSession(points: pts)!.maxSpeedMps), lessThan(39));
  });

  test('A2: ohne Höhe bleibt das waagerechte Tempo', () {
    final day = Day()..ride(List.filled(60, 36.0));
    final a = analyzeSkiSession(points: [
      for (final p in day.pts)
        RoutePoint(
            seq: p.seq, tsMs: p.tsMs, lat: p.lat, lng: p.lng, speed: p.speed),
    ])!;
    expect(_kmh(a.maxSpeedMps), closeTo(36, .1));
  });

  group('A7: Abfahrten zählen wie Slopes', () {
    test('Stopps zwischen zwei Liften zerteilen die Abfahrt nicht', () {
      final day = Day()
        ..lift(200)
        ..stand(30)
        ..run(60)
        ..stand(45)
        ..run(60)
        ..stand(320)
        ..run(60)
        ..stand(40)
        ..lift(200)
        ..run(120);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 2);
      expect(a.runs, hasLength(2));
      final r = a.runs.first;
      expect(r.verticalDropM, closeTo(450, 15));
      // Die lange Pause zählt nicht als Fahrzeit, sonst wäre der Schnitt falsch.
      expect(r.durationSec, closeTo(225, 8));
      expect(r.pauseSec, closeTo(320, 5));
      expect(_kmh(r.avgSpeedMps), greaterThan(28));
      expect(a.downhillSec + a.liftSec + a.pauseSec,
          closeTo((day.pts.last.tsMs - day.pts.first.tsMs) / 1000, 3));
    });

    test('eine Hüttenpause ab 15 Minuten beginnt eine neue Abfahrt', () {
      final day = Day()
        ..lift(200)
        ..run(60)
        ..stand(3600)
        ..run(60);
      expect(analyzeSkiSession(points: day.pts)!.runs, hasLength(2));
    });

    test('die Verbindungsgondel ohne Höhengewinn ist ein Lift', () {
      final day = Day()
        ..lift(200)
        ..run(120)
        ..stand(120);
      // 2,3 km schnurgerade mit 43 km/h, erst hinunter, dann wieder hinauf.
      final rnd = math.Random(3);
      for (var i = 0; i < 190; i++) {
        final v = 12.0 + rnd.nextDouble() - .5;
        day
          ..ts += 1000
          ..lat -= v / _mPerDeg
          ..alt += i < 100 ? -1.2 : 1.0;
        day._add(v);
      }
      day
        ..stand(40)
        ..lift(200)
        ..run(120);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 3);
      expect(a.runs, hasLength(2));
    });

    test('ein Lift mit flachem Stück oder Kuppe bleibt ein Lift', () {
      final day = Day()
        ..lift(200)
        ..lift(30, grade: 0)
        ..lift(100)
        ..lift(20, grade: -.1)
        ..lift(100)
        ..run(120);
      expect(analyzeSkiSession(points: day.pts)!.liftCount, 1);
    });

    test('zwei Lifte mit Umsteigen dazwischen sind zwei', () {
      final day = Day()
        ..lift(200)
        ..stand(20)
        ..ride([for (var i = 0; i < 60; i++) 4], grade: 0)
        ..stand(30)
        ..lift(200)
        ..run(120);
      expect(analyzeSkiSession(points: day.pts)!.liftCount, 2);
    });

    test('ein langer gerader Ziehweg bleibt eine Abfahrt', () {
      final day = Day()
        ..lift(200)
        ..run(60)
        ..ride([for (var i = 0; i < 150; i++) 26 + 7 * math.sin(i / 9)],
            grade: .05, weave: .1)
        ..run(60);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 1);
      expect(a.runs, hasLength(1));
    });

    test('fällt das GPS in der Gondel aus, bleibt es ein Lift', () {
      final day = Day()
        ..lift(100)
        ..blind(240, -1200, up: 400)
        ..lift(100)
        ..run(120);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 1);
      expect(a.runs, hasLength(1));
    });

    test('fehlt die ganze Gondelfahrt, zählt sie trotzdem als Lift', () {
      final day = Day()
        ..lift(200)
        ..run(120)
        ..stand(60)
        ..blind(600, 2300)
        ..stand(300)
        ..lift(200)
        ..run(120);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 3);
      expect(a.runs, hasLength(2));
    });

    test('GPS weg, während es bergab ging, ist kein Lift', () {
      final day = Day()
        ..lift(200)
        ..run(60)
        ..blind(150, 900, up: -200)
        ..run(60);
      final a = analyzeSkiSession(points: day.pts)!;
      expect(a.liftCount, 1);
      expect(a.runs, hasLength(1));
    });

    test('ein kurzes Stück mit 20 Höhenmetern zum nächsten Lift zählt', () {
      final day = Day()
        ..ride([for (var i = 0; i < 26; i++) 22], grade: .13, weave: .3)
        ..stand(90)
        ..lift(200)
        ..run(120);
      expect(analyzeSkiSession(points: day.pts)!.runs, hasLength(2));
    });

    test('der Weg zu Fuß von Lift zu Lift ist keine Abfahrt', () {
      final day = Day()
        ..lift(200)
        ..ride([for (var i = 0; i < 150; i++) 4], grade: .12)
        ..lift(200)
        ..run(120);
      expect(analyzeSkiSession(points: day.pts)!.runs, hasLength(1));
    });
  });

  group('live', () {
    TaktSkiController drive(List<RoutePoint> pts) {
      final c = TaktSkiController(
          sensorStreamFactory: () => const Stream<SkiImuFrame>.empty())
        ..start();
      pts.forEach(c.onRoutePoint);
      return c;
    }

    test('A1: die Live-Anzeige zeigt dasselbe Höchsttempo wie die Auswertung',
        () {
      final day = Day()..ride(_dash(45, 70, 4), grade: .3);
      final c = drive(day.pts);
      final want = analyzeSkiSession(points: day.pts)!.maxSpeedMps;
      expect(_kmh(c.listenable.value.maxSpeedMps), closeTo(_kmh(want), 2));
      expect(_kmh(want), closeTo(70 * math.sqrt(1.09), 2));
      c.dispose();
    });

    test('A1: ein einzelner GPS-Sprung wird live nie zum Höchsttempo', () {
      final day = Day()..run(60, kmh: 40);
      final i = day.pts.length - 20;
      final p = day.pts[i];
      day.pts[i] = RoutePoint(
          seq: p.seq,
          tsMs: p.tsMs,
          lat: p.lat,
          lng: p.lng,
          alt: p.alt,
          accuracy: 4,
          speed: 120 / 3.6);
      final c = drive(day.pts);
      expect(_kmh(c.listenable.value.maxSpeedMps), lessThan(56));
      c.dispose();
    });
  });
}
