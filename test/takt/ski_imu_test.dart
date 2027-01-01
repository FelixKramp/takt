// Feature 21 – Unit-Tests für lageunabhängige IMU-Schwung-, Kurvenradius-,
// Schräglagen-, G-Kraft-, Sprung- und Live-Controller-Verarbeitung.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/ski_controller.dart';
import 'package:openstrap_edge/takt/ski/ski_imu.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';

/// Füttert [proc] mit 4 sauberen Carvingschwüngen (L, R, L, R) in einer
/// beliebigen 3D-Handy-Orientierung (definiert durch Einheits-Gravitationsvektor
/// `[ux, uy, uz]`).
SkiTelemetryData _runCarvingTurns({
  required double ux,
  required double uy,
  required double uz,
  double speedMps = 16.0,
  double omegaPeak = 1.0, // rad/s → R ≈ 16 / (0.83*1.0) ≈ 19 m
  bool isDownhill = true,
}) {
  final proc = SkiImuProcessor();
  var ts = 1700000000000;
  const dtMs = 40; // 25 Hz
  const turnMs = 2000; // 2 s pro Schwung
  const totalTurns = 4;

  // 1 s Einlauf
  for (var i = 0; i < 25; i++) {
    proc.addFrame(
      SkiImuFrame(
        tsMs: ts,
        ax: ux * kGravityMps2,
        ay: uy * kGravityMps2,
        az: uz * kGravityMps2,
        gx: 0,
        gy: 0,
        gz: 0,
        gravX: ux * kGravityMps2,
        gravY: uy * kGravityMps2,
        gravZ: uz * kGravityMps2,
      ),
      speedMps: speedMps,
      isDownhill: isDownhill,
    );
    ts += dtMs;
  }

  for (var t = 0; t < totalTurns; t++) {
    final sign = t.isEven ? 1.0 : -1.0; // L, R, L, R
    final steps = turnMs ~/ dtMs;
    for (var s = 0; s < steps; s++) {
      final frac = s / steps;
      final omega = sign * omegaPeak * math.sin(math.pi * frac);
      // Zentripetalbeschleunigung: a_c = v * |omega| → Gesamt-G = sqrt(1 + (a_c/g)^2)
      final ac = speedMps * omega.abs();
      final totalA = math.sqrt(kGravityMps2 * kGravityMps2 + ac * ac);
      proc.addFrame(
        SkiImuFrame(
          tsMs: ts,
          ax: ux * totalA,
          ay: uy * totalA,
          az: uz * totalA,
          gx: ux * omega,
          gy: uy * omega,
          gz: uz * omega,
          gravX: ux * kGravityMps2,
          gravY: uy * kGravityMps2,
          gravZ: uz * kGravityMps2,
        ),
        speedMps: speedMps,
        isDownhill: isDownhill,
      );
      ts += dtMs;
    }
  }
  // 0,5 s Auslauf
  for (var i = 0; i < 15; i++) {
    proc.addFrame(
      SkiImuFrame(
        tsMs: ts,
        ax: ux * kGravityMps2,
        ay: uy * kGravityMps2,
        az: uz * kGravityMps2,
        gx: 0,
        gy: 0,
        gz: 0,
        gravX: ux * kGravityMps2,
        gravY: uy * kGravityMps2,
        gravZ: uz * kGravityMps2,
      ),
      speedMps: speedMps,
      isDownhill: isDownhill,
    );
    ts += dtMs;
  }
  return proc.finish();
}

void main() {
  test('A4: Lageunabhängige Schwung-, Radius- & Schräglagen-Erkennung (4 Handy-Lagen)', () {
    final invSqrt2 = 1 / math.sqrt(2);
    final invSqrt3 = 1 / math.sqrt(3);
    final orientations = [
      (0.0, 1.0, 0.0), // aufrecht
      (0.0, -1.0, 0.0), // kopfüber
      (1.0, 0.0, 0.0), // quer
      (invSqrt2, invSqrt2, 0.0), // 45° schräg
      (invSqrt3, -invSqrt3, invSqrt3), // beliebig gekippt in der Jackentasche
    ];

    for (final (ux, uy, uz) in orientations) {
      final data = _runCarvingTurns(ux: ux, uy: uy, uz: uz);
      expect(data.hasGyro, isTrue);
      expect(data.hasAccel, isTrue);
      expect(data.turns.length, 4);

      final lefts =
          data.turns.where((t) => t.direction == SkiTurnDirection.left).length;
      final rights =
          data.turns.where((t) => t.direction == SkiTurnDirection.right).length;
      expect(lefts, 2);
      expect(rights, 2);

      for (final turn in data.turns) {
        // v=16 m/s, ω_peak=1.0 rad/s → Scheitel-ω ≈ 0.8 rad/s → Radius ~18–23 m
        expect(turn.radiusM, isNotNull);
        expect(turn.radiusM!, inInclusiveRange(15.0, 26.0));
        expect(turn.leanDeg, isNotNull);
        expect(turn.leanDeg!, inInclusiveRange(40.0, 62.0));
        expect(turn.peakG, isNotNull);
        expect(turn.peakG!, greaterThan(1.5));
      }
    }
  });

  test('A4: Keine falschen Schwünge im Lift oder im Stand', () {
    final onLift = _runCarvingTurns(
      ux: 0,
      uy: 1,
      uz: 0,
      speedMps: 4.0,
      isDownhill: false,
    );
    expect(onLift.turns, isEmpty);

    final standing = _runCarvingTurns(
      ux: 0,
      uy: 1,
      uz: 0,
      speedMps: 0.5,
      isDownhill: true,
    );
    expect(standing.turns, isEmpty);
  });

  test('A4: Freifall-Sprung-Erkennung (Airtime + Landung) & Ablehnung kurzer Stöße', () {
    final proc = SkiImuProcessor();
    var ts = 1700000000000;

    void feed(int count, double g) {
      for (var i = 0; i < count; i++) {
        proc.addFrame(
          SkiImuFrame(
            tsMs: ts,
            ax: 0,
            ay: g * kGravityMps2,
            az: 0,
            gravX: 0,
            gravY: kGravityMps2,
            gravZ: 0,
          ),
          speedMps: 14.0,
          isDownhill: true,
        );
        ts += 40;
      }
    }

    feed(10, 1.0); // normal fahren
    feed(3, 0.2); // zu kurz (0,12 s) → kein Sprung
    feed(2, 2.4);
    feed(20, 1.0);
    feed(12, 0.15); // 0,48 s echter Freifall!
    feed(3, 2.6); // harte Landung!
    feed(10, 1.0);

    final data = proc.finish();
    expect(data.jumps.length, 1);
    expect(data.jumps.first.airtimeSec, closeTo(0.48, 0.08));
    expect(data.jumps.first.landingG, closeTo(2.6, 0.1));
  });

  test('A4: Barometer-Höhendelta entspricht Standardatmosphäre', () {
    // Bei 1013.25 hPa → 1001.25 hPa (−12 hPa) steigt die Höhe um ~100 m
    final dh = SkiImuProcessor.baroDeltaMeters(1001.25, 1013.25);
    expect(dh, closeTo(100.0, 5.0));
  });

  test('A5: TaktSkiController aktualisiert LiveSkiSnapshot bei Abfahrt & Lift', () async {
    final imuStream = StreamController<SkiImuFrame>();
    final ctrl = TaktSkiController(sensorStreamFactory: () => imuStream.stream);
    ctrl.start();

    var ts = DateTime(2026, 12, 26, 10, 0).millisecondsSinceEpoch;
    var lat = 47.26;
    var alt = 2200.0;

    // 25 s Abfahrt (150 hm Verlust, ~18 m/s)
    for (var i = 0; i < 25; i++) {
      ctrl.onRoutePoint(RoutePoint(
        seq: i,
        tsMs: ts,
        lat: lat,
        lng: 11.40,
        alt: alt,
        speed: 18.0,
      ));
      imuStream.add(SkiImuFrame(
        tsMs: ts,
        ax: 0,
        ay: 1.7 * kGravityMps2,
        az: 0,
        pressureHpa: 780.0 + i * 0.5,
      ));
      ts += 1000;
      lat += 0.0001619;
      alt -= 6.0;
    }
    await Future<void>.delayed(Duration.zero);

    final duringRun = ctrl.listenable.value;
    expect(duringRun.hasGpsFix, isTrue);
    expect(duringRun.phase, SkiSegmentKind.downhill);
    expect(duringRun.maxSpeedMps,
        closeTo(18.0 * math.sqrt(1 + 1 / 9), 0.3)); // am Hang (Feature 25)
    expect(duringRun.verticalDropM, greaterThan(50));
    expect(duringRun.runCount, 1);
    expect(duringRun.sensorsActive, isTrue);
    expect(duringRun.hasBarometer, isTrue);

    final tel = await ctrl.stop();
    expect(tel.hasBarometer, isTrue);
    expect(tel.hasAccel, isTrue);
    ctrl.dispose();
    await imuStream.close();
  });

  test('P2-2: 1-Frame-Landung direkt nach Freifall wird erkannt', () {
    final proc = SkiImuProcessor();
    var ts = 1700000000000;
    void feed(int n, double g) {
      for (var i = 0; i < n; i++) {
        proc.addFrame(
          SkiImuFrame(
            tsMs: ts,
            ax: 0,
            ay: g * kGravityMps2,
            az: 0,
            gravX: 0,
            gravY: kGravityMps2,
            gravZ: 0,
          ),
          speedMps: 14.0,
          isDownhill: true,
        );
        ts += 40;
      }
    }

    feed(5, 1.0);
    feed(8, 0.2); // 0,32 s Freifall
    feed(1, 2.4); // exakt 1 Frame Landung!
    feed(5, 1.0);

    final data = proc.finish();
    expect(data.jumps.length, 1);
  });

  test('P1-1, P1-2, P1-4, P1-7 & P0-1: PersistentSkiBridge, 20-s-Stopp, ohne Höhe & Pause',
      () async {
    final bridge = PersistentSkiBridge();
    final imuStream = StreamController<SkiImuFrame>();
    final ctrl = TaktSkiController(sensorStreamFactory: () => imuStream.stream);

    // P0-1: Listener meldet sich VOR dem Attach an (wie ActivityHost vor startWorkout)
    final seen = <LiveSkiSnapshot>[];
    bridge.listenable.addListener(() => seen.add(bridge.listenable.value));

    bridge.attach(ctrl);
    ctrl.start();

    var ts = DateTime(2026, 12, 26, 11, 0).millisecondsSinceEpoch;
    var lat = 47.26;
    var alt = 2200.0;

    // 20 s Abfahrt
    for (var i = 0; i < 20; i++) {
      ctrl.onRoutePoint(RoutePoint(
          seq: i, tsMs: ts, lat: lat, lng: 11.40, alt: alt, speed: 18.0));
      ts += 1000;
      lat += 0.0001619;
      alt -= 6.0;
    }
    expect(bridge.listenable.value.runCount, 1);

    // P1-1: Kurzer 8-s-Stopp mitten in der Abfahrt darf sie NICHT teilen!
    for (var i = 0; i < 8; i++) {
      ctrl.onRoutePoint(RoutePoint(
          seq: 20 + i, tsMs: ts, lat: lat, lng: 11.40, alt: alt, speed: 0.2));
      ts += 1000;
    }
    for (var i = 0; i < 10; i++) {
      ctrl.onRoutePoint(RoutePoint(
          seq: 28 + i, tsMs: ts, lat: lat, lng: 11.40, alt: alt, speed: 18.0));
      ts += 1000;
      lat += 0.0001619;
      alt -= 6.0;
    }
    expect(bridge.listenable.value.runCount, 1); // immer noch 1 Abfahrt!

    // P1-4: 50 hochfrequente IMU-Frames (~2 s) dürfen keinen 25-Hz-Rebuild-Sturm auslösen
    final beforeImu = seen.length;
    for (var i = 0; i < 50; i++) {
      imuStream.add(SkiImuFrame(
        tsMs: ts + i * 40,
        ax: 0,
        ay: kGravityMps2,
        az: 0,
      ));
    }
    await Future<void>.delayed(Duration.zero);
    expect(seen.length - beforeImu, lessThanOrEqualTo(5));

    // P1-7: Pause stoppt GPS- und IMU-Verbuchung
    bridge.setPaused(true);
    expect(bridge.listenable.value.paused, isTrue);
    final vertBeforePause = bridge.listenable.value.verticalDropM;
    ctrl.onRoutePoint(RoutePoint(
        seq: 100, tsMs: ts + 5000, lat: lat + 0.001, lng: 11.40, alt: alt - 50, speed: 20.0));
    expect(bridge.listenable.value.verticalDropM, vertBeforePause);

    await ctrl.stop();
    bridge.dispose();
    ctrl.dispose();
    await imuStream.close();

    // P1-2: Ohne GPS-Höhe niemals „Abfahrt“ behaupten
    final noAltCtrl = TaktSkiController(
        sensorStreamFactory: () => const Stream<SkiImuFrame>.empty());
    noAltCtrl.start();
    for (var i = 0; i < 15; i++) {
      noAltCtrl.onRoutePoint(RoutePoint(
        seq: i,
        tsMs: ts + i * 1000,
        lat: 47.26 + i * 0.00005,
        lng: 11.40,
        alt: null,
        speed: 4.5, // Lift-Tempo ohne Höhe!
      ));
    }
    expect(noAltCtrl.listenable.value.phase, SkiSegmentKind.pause);
    expect(noAltCtrl.listenable.value.downhillDistanceM, 0);
    noAltCtrl.dispose();
  });
}
