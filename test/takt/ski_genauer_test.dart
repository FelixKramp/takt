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

import 'support/ski_day.dart';

double _kmh(double? mps) => mps! * 3.6;

void main() {
  test('A1: kurzer Schuss auf 70 km/h kommt durch Aufnahme und Auswertung an',
      () async {
    final day = Day()..ride(dash(45, 70, 4), grade: .1);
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

  test('A1: ohne Tempo in einer von Hand gesetzten Abfahrt kein 0 km/h', () {
    final pts = [
      for (var i = 0; i < 6; i++)
        RoutePoint(
            seq: i,
            tsMs: 1798790400000 + i * 20000,
            lat: 47.3,
            lng: 13.4,
            alt: 2000 - i * 1.0),
    ];
    final a = analyzeSkiSession(
      points: pts,
      telemetry: SkiTelemetryData(edits: [
        SkiEdit(pts.first.tsMs, pts.last.tsMs, SkiSegmentKind.downhill),
      ]),
    )!;
    expect(a.runs, isNotEmpty);
    expect(a.runs.single.maxSpeedMps, isNull);
    expect(a.maxSpeedMps, isNull);
  });

  test('A1: GPS-Zittern bei 20 km/h bläst das Höchsttempo nicht über den '
      'Schnitt auf', () {
    // M1: Echtes Doppler-Tempo 20 km/h, aber ±8 m seitliches Zittern je Sekunde.
    final pts = <RoutePoint>[];
    const t0 = 1798790400000;
    const v = 20.0 / 3.6;
    const cosLat = 0.678; // cos(47.3°)
    for (var i = 0; i < 90; i++) {
      final side = (i.isEven ? 8.0 : -8.0) / (metersPerDegree * cosLat);
      pts.add(RoutePoint(
        seq: i,
        tsMs: t0 + i * 1000,
        lat: 47.3 - (i * v) / metersPerDegree,
        lng: 13.4 + side,
        alt: 2000 - i * 1.2,
        accuracy: 6,
        speed: v,
      ));
    }
    final a = analyzeSkiSession(points: pts)!;
    expect(a.runs, hasLength(1));
    expect(_kmh(a.runs.single.maxSpeedMps), lessThan(26));
    expect(_kmh(a.maxSpeedMps), lessThan(26));
  });

  test('A1: ohne 2-s-Tempo kein erfundenes Höchsttempo aus dem Schnitt', () {
    // M1: Spärliche Punkte (16 s Abstand) ohne Plattform-Tempo → kein Peak.
    final pts = [
      for (var i = 0; i < 12; i++)
        RoutePoint(
          seq: i,
          tsMs: 1798790400000 + i * 16000,
          lat: 47.3 - (i * 160.0) / metersPerDegree,
          lng: 13.4,
          alt: 2000 - i * 30.0,
          accuracy: 5,
        ),
    ];
    final a = analyzeSkiSession(points: pts)!;
    expect(a.runs, hasLength(1));
    expect(a.runs.single.maxSpeedMps, isNull);
    expect(a.maxSpeedMps, isNull);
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
          ..lat -= v / metersPerDegree
          ..alt += i < 100 ? -1.2 : 1.0;
        day.add(v);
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

  test('A7: springende Höhe in der Bergstation ist kein weiterer Lift', () {
    final day = Day()
      ..lift(240)
      ..stand(40);
    // Im Gebäude: kaum Weg, aber die GPS-Höhe läuft 100 m hoch und zurück.
    for (final (sec, m, up, v) in [
      (11, 76, 1, 6.4), (6, 29, 7, 4.6), (8, 16, 6, 1.9), (7, 15, 8, .9), //
      (18, 11, 22, 0.0), (54, 28, 56, .6), (10, 11, -20, .3),
      (11, 11, -5, .6), (14, 16, 0, 0.0), (7, 15, 1, 1.6),
      (13, 13, -12, .4), (14, 12, -4, .8), (9, 10, -2, .4), (19, 10, -4, .6),
    ]) {
      day.ts += sec * 1000;
      day.lat += m / metersPerDegree;
      day.alt += up;
      day.add(v);
    }
    day
      ..stand(20)
      ..run(120);
    final a = analyzeSkiSession(points: day.pts)!;
    expect(a.liftCount, 1);
    expect(a.runs.length, 1);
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
      final day = Day()..ride(dash(45, 70, 4), grade: .3);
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

    test('A1: Live-Höchsttempo überbrückt zwei 1-s-Sprünge über eine Pause '
        'nicht', () {
      // M2: Langsame Abfahrt, 1 s Spike 110 km/h, 3 s Stillstand (Phase pause),
      // 1 s Spike 110 km/h nach 4 s (< 15 s Fenster) → darf sich nicht verbinden.
      final day = Day();
      // Langsame Fahrt (1 m/s Position, 4,5 m/s Doppler, leicht bergab → downhill)
      for (var i = 0; i < 8; i++) {
        day
          ..ts += 1000
          ..lat -= 1.0 / metersPerDegree
          ..alt -= 0.4
          ..add(4.5);
      }
      // 1 s Doppler-Sprung auf 110 km/h (Phase downhill)
      day
        ..ts += 1000
        ..lat -= 1.0 / metersPerDegree
        ..alt -= 0.4
        ..add(110 / 3.6);
      // 3 s Stillstand: dist/dt < 1.2 und speed = 0 → sofort Phase pause
      for (var i = 0; i < 3; i++) {
        day
          ..ts += 1000
          ..add(0);
      }
      // Zweiter 1-s-Doppler-Sprung (Phase wieder downhill dank speed = 110 km/h)
      day
        ..ts += 1000
        ..lat -= 1.0 / metersPerDegree
        ..alt -= 0.4
        ..add(110 / 3.6);
      day.ride(List.filled(5, 18.0), grade: .15);
      final c = drive(day.pts);
      expect(_kmh(c.listenable.value.maxSpeedMps), lessThan(30));
      c.dispose();
    });

    test('Randfall beendet: nach GPS-Lücke erfindet die Höhenglättung keine '
        'Höhenmeter und keine Phantom-Abfahrt', () {
      // M3-Rest: 60 s Abfahrt (2000 → 1880 m), dann 10 min Lücke, 1500 m
      // weiter auf konstanter flacher Höhe (50 m bzw. 150 m tiefer) und alt=null.
      for (final dropAcrossGap in [50.0, 150.0]) {
        final day = Day()..ride(List.filled(60, 36.0), grade: .2);
        final c = TaktSkiController(
            sensorStreamFactory: () => const Stream<SkiImuFrame>.empty())
          ..start()
          ..replay(day.pts);
        final before = c.listenable.value;
        expect(before.runCount, 1);

        final last = day.pts.last;
        final flatAlt = last.alt! - dropAcrossGap;
        final resumeTs = last.tsMs + 600000;
        final resumeLat = last.lat - 1500 / metersPerDegree;
        for (var i = 0; i < 6; i++) {
          c.onRoutePoint(RoutePoint(
            seq: day.pts.length + i,
            tsMs: resumeTs + i * 1000,
            lat: resumeLat - i * 8 / metersPerDegree,
            lng: last.lng,
            alt: flatAlt,
            accuracy: 5,
            speed: 8.0,
          ));
        }
        final after = c.listenable.value;
        expect(after.verticalDropM, closeTo(before.verticalDropM, 0.5),
            reason: 'dropAcrossGap=$dropAcrossGap');
        expect(after.runCount, 1, reason: 'dropAcrossGap=$dropAcrossGap');
        expect(after.downhillDistanceM - before.downhillDistanceM, lessThan(80),
            reason: 'dropAcrossGap=$dropAcrossGap');
        c.dispose();
      }

      // Auch wenn nach der Lücke alt == null kommt, darf nicht die alte Höhe
      // von vor der Lücke stehen bleiben.
      final day = Day()..ride(List.filled(60, 36.0), grade: .2);
      final c = TaktSkiController(
          sensorStreamFactory: () => const Stream<SkiImuFrame>.empty())
        ..start()
        ..replay(day.pts);
      final last = day.pts.last;
      c.onRoutePoint(RoutePoint(
        seq: day.pts.length,
        tsMs: last.tsMs + 600000,
        lat: last.lat - 1500 / metersPerDegree,
        lng: last.lng,
        alt: null,
        accuracy: 5,
        speed: 8.0,
      ));
      expect(c.listenable.value.currentAltM, isNull);
      c.dispose();
    });
  });
}
