// Feature 21 – Unit-Tests für Ski-/Snowboard-Analyse, RouteTracker-Limit & DB.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/gps/route_tracker.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Erzeugt eine realistische Ski-Strecke (Abfahrt → Lift → Pause → Abfahrt)
/// mit genau definierten Höhen, Geschwindigkeiten und Distanzen.
List<RoutePoint> _syntheticSkiDay({
  bool includeSpike = false,
  bool includeZiehweg = false,
  bool withAltitude = true,
}) {
  final pts = <RoutePoint>[];
  var seq = 0;
  var ts = DateTime(2026, 12, 26, 9, 0).millisecondsSinceEpoch;
  var lat = 47.2600;
  const lng = 11.4000;
  var alt = 2200.0;

  void step(int count, double dLatPerSec, double dAltPerSec, double speedMps) {
    for (var i = 0; i < count; i++) {
      pts.add(RoutePoint(
        seq: seq++,
        tsMs: ts,
        lat: lat,
        lng: lng,
        alt: withAltitude ? alt : null,
        accuracy: 5.0,
        speed: speedMps,
      ));
      ts += 1000;
      lat += dLatPerSec;
      alt += dAltPerSec;
    }
  }

  // Abfahrt 1: 60 s, ~18 m/s (~65 km/h), 360 hm abwärts (2200 → 1840 m)
  // 1° Breite ≈ 111 195 m → 18 m ≈ 0.0001619°
  step(30, 0.0001619, -6.0, 18.0);
  if (includeSpike) {
    // Einzelner GPS-Ausreißer: 44 m/s (~158 km/h) – darf Top-Speed nicht verfälschen!
    pts.add(RoutePoint(
      seq: seq++,
      tsMs: ts,
      lat: lat,
      lng: lng,
      alt: withAltitude ? alt : null,
      accuracy: 5.0,
      speed: 44.0,
    ));
    ts += 1000;
    lat += 0.0001619;
    alt -= 6.0;
  }
  step(30, 0.0001619, -6.0, 20.0);

  // Anstehen am Lift: 40 s Pause
  step(40, 0.0, 0.0, 0.2);

  // Lift 1: 120 s, ~3.5 m/s, +360 hm aufwärts (1840 → 2200 m)
  step(120, -0.0000315, 3.0, 3.5);

  // Abfahrt 2: schneller (25 m/s = 90 km/h, inkl. kurzem 10 s Ziehweg falls gewünscht)
  step(25, 0.0002248, -7.0, 25.0);
  if (includeZiehweg) {
    // 10 s flacher Ziehweg / kurzer Stopp – darf Abfahrt 2 nicht spalten
    step(10, 0.000005, 0.0, 0.5);
  }
  step(25, 0.0002428, -7.5, 27.0); // 27 m/s ≈ 97,2 km/h!

  return pts;
}

void main() {
  test('A1: RouteTracker akzeptiert Ski-Tempo > 90 km/h mit Ski-Limit', () async {
    final written = <RoutePoint>[];
    final liveSeen = <RoutePoint>[];
    final controller = StreamController<GpsSample>();
    final tracker = RouteTracker(
      sink: (b) async => written.addAll(b),
      maxSpeedMps: kSkiMaxPlausibleSpeedMps,
      minMovementM: 1,
      pathEmitEvery: Duration.zero,
      onPoint: liveSeen.add,
    );
    tracker.start(controller.stream);

    final base = DateTime(2026, 12, 26, 10, 0).millisecondsSinceEpoch;
    for (var i = 0; i < 15; i++) {
      controller.add(GpsSample(
        lat: 47.26 + i * 0.00028, // ~31 m/s ≈ 112 km/h
        lng: 11.40,
        alt: 2000.0 - i * 8.0,
        accuracy: 4.0,
        speed: 31.0,
        tsMs: base + i * 1000,
      ));
    }
    await Future<void>.delayed(Duration.zero);
    await tracker.stop();
    await controller.close();

    expect(liveSeen.length, greaterThanOrEqualTo(10));
    expect(written.last.speed, greaterThan(28.0));
  });

  test('A2 & A3: Erkennt 2 Abfahrten, 1 Lift, Pause, Tempo > 90 km/h, Gefälle & Puls', () {
    final pts = _syntheticSkiDay(includeZiehweg: true);
    final hr = <HrSample>[
      for (final p in pts) HrSample(tsMs: p.tsMs, hr: p.speed! > 10 ? 158 : 102),
    ];

    final res = analyzeSkiSession(points: pts, hr: hr);
    expect(res, isNotNull);
    expect(res!.altitudeSource, SkiAltitudeSource.gps);
    expect(res.runCount, 2);
    expect(res.liftCount, 1);

    // Höhenmeter abwärts: ca. 360 + (25*7 + 25*7.5 = 362.5) ≈ 722 hm
    expect(res.totalVerticalDropM, greaterThan(650));
    expect(res.totalVerticalDropM, lessThan(780));

    // Höchstgeschwindigkeit in Abfahrt 2: 27 m/s waagerecht, am Hang 28
    expect(res.maxSpeedMps, closeTo(28.0, 0.3));
    expect(res.fastestRun?.index, 2);

    // Durchschnittsgeschwindigkeit nur aus Abfahrten (nicht durch Lift/Pause gedrückt)
    expect(res.avgDownhillSpeedMps, greaterThan(16.0));
    expect(res.downhillDistanceM, greaterThan(1800));
    expect(res.liftDistanceM, greaterThan(300));

    // Gefälle plausibel (~15–22°)
    expect(res.avgSlopeDeg, greaterThan(12));
    expect(res.maxSlopeDeg, greaterThan(14));

    // Puls korrekt den Abfahrten zugeordnet (Abfahrt 2 enthält 10 s langsamen Ziehweg mit 102 bpm)
    expect(res.runs[0].avgHr, closeTo(158, 2));
    expect(res.runs[1].avgHr, inInclusiveRange(145, 160));

    // Zeitaufteilung: alle 3 Kategorien vorhanden
    expect(res.downhillSec, greaterThan(90));
    expect(res.liftSec, greaterThan(90));
    expect(res.pauseSec, greaterThan(20));

    // Ohne Telemetrie: keine erfundenen Kurvendaten!
    expect(res.motion, isNull);
    expect(res.runs[0].turnCount, isNull);
    expect(res.runs[0].avgTurnRadiusM, isNull);
  });

  test('A3: Einzelner GPS-Tempo-Ausreißer verfälscht Top-Speed nicht', () {
    final pts = _syntheticSkiDay(includeSpike: true);
    final res = analyzeSkiSession(points: pts)!;
    // Spike war 44 m/s, der schnellste echte Wert 27 m/s, am Hang 28
    expect(res.maxSpeedMps, closeTo(28.0, 0.3));
  });

  test('A2: Zu kurze Abfahrt (< 15 hm) zählt nicht als Abfahrt', () {
    final base = DateTime(2026, 12, 26, 9, 0).millisecondsSinceEpoch;
    final pts = [
      for (var i = 0; i < 20; i++)
        RoutePoint(
          seq: i,
          tsMs: base + i * 1000,
          lat: 47.26 + i * 0.00005,
          lng: 11.40,
          alt: 1800.0 - i * 0.5, // nur 10 hm Verlust
          speed: 5.5,
        ),
    ];
    final res = analyzeSkiSession(points: pts)!;
    expect(res.runCount, 0);
  });

  test('A3: Ohne Höheninformationen keine erfundenen Höhenmeter oder Abfahrten', () {
    final pts = _syntheticSkiDay(withAltitude: false);
    final res = analyzeSkiSession(points: pts)!;
    expect(res.altitudeSource, SkiAltitudeSource.none);
    expect(res.totalVerticalDropM, isNull);
    expect(res.runCount, 0);
    // Gemessenes Tempo bleibt ehrlich erhalten
    expect(res.maxSpeedMps, closeTo(27.0, 0.5));
  });

  test('A3: Barometer-Höhenfusion hat Vorrang vor verrauschtem GPS', () {
    final pts = _syntheticSkiDay();
    // Verrausche GPS-Höhe leicht und gib exaktes Barometer-Delta mit
    final baroSamples = <SkiSecondSample>[
      for (final p in pts)
        SkiSecondSample(
          tsMs: p.tsMs,
          baroDeltaM: p.alt! - pts.first.alt!,
          peakG: p.speed! > 10 ? 1.8 : 1.0,
        ),
    ];
    final tel = SkiTelemetryData(
      hasAccel: true,
      hasGyro: true,
      hasBarometer: true,
      samples: baroSamples,
      turns: [
        SkiTurn(
          tsMs: pts[20].tsMs,
          direction: SkiTurnDirection.left,
          durationSec: 1.6,
          peakYawRadS: 1.1,
          speedMps: 18.0,
          radiusM: 18.0,
          leanDeg: 48.0,
          peakG: 1.9,
        ),
        SkiTurn(
          tsMs: pts[25].tsMs,
          direction: SkiTurnDirection.right,
          durationSec: 1.7,
          peakYawRadS: 1.0,
          speedMps: 18.0,
          radiusM: 20.0,
          leanDeg: 45.0,
          peakG: 1.8,
        ),
      ],
    );
    final res = analyzeSkiSession(points: pts, telemetry: tel)!;
    expect(res.altitudeSource, SkiAltitudeSource.barometer);
    expect(res.motion, isNotNull);
    expect(res.motion!.totalTurns, 2);
    expect(res.motion!.avgTurnRadiusM, closeTo(19.0, 0.1));
    expect(res.runs[0].turnCount, 2);
    expect(res.runs[0].maxG, closeTo(1.9, 0.05));
  });

  test('A4: SkiTelemetryData JSON-Roundtrip & LocalDb Speichern/Kaskaden-Löschen', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await LocalDb.close();
    LocalDb.dbName = 'ski_telemetry_test.db';
    final dbPath =
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName);
    await databaseFactory.deleteDatabase(dbPath);
    addTearDown(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(dbPath);
    });

    const original = SkiTelemetryData(
      hasAccel: true,
      hasGyro: true,
      hasBarometer: true,
      turns: [
        SkiTurn(
          tsMs: 1700000010000,
          direction: SkiTurnDirection.left,
          durationSec: 1.5,
          peakYawRadS: 1.12,
          speedMps: 16.5,
          radiusM: 15.2,
          leanDeg: 46.4,
          peakG: 2.05,
        ),
      ],
      jumps: [
        SkiJump(tsMs: 1700000050000, airtimeSec: 0.48, landingG: 2.8),
      ],
      samples: [
        SkiSecondSample(tsMs: 1700000010000, baroDeltaM: -12.4, peakG: 2.05),
      ],
    );

    final encoded = original.encode();
    final decoded = SkiTelemetryData.decode(encoded)!;
    expect(decoded.hasGyro, isTrue);
    expect(decoded.hasBarometer, isTrue);
    expect(decoded.turns.length, 1);
    expect(decoded.turns.first.radiusM, closeTo(15.2, 0.05));
    expect(decoded.jumps.length, 1);
    expect(decoded.jumps.first.airtimeSec, closeTo(0.48, 0.01));
    expect(decoded.samples.length, 1);

    await LocalDb.putSession({
      'id': 'ski-test-1',
      'start_ts': 1700000000,
      'end_ts': 1700003600,
      'type': 'skiing',
      'status': 'done',
      'source': 'manual',
      'created_at': 1700000000000,
    });
    await LocalDb.saveSkiTelemetry('ski-test-1', encoded);
    final loaded = await LocalDb.skiTelemetry('ski-test-1');
    expect(loaded, encoded);

    // Kaskaden-Löschung bei deleteSession
    await LocalDb.deleteSession('ski-test-1');
    expect(await LocalDb.skiTelemetry('ski-test-1'), isNull);
  });

  test('A3: Eingefrorenes Barometer (Spanne 0) fällt ehrlich auf GPS-Höhe zurück', () {
    final pts = _syntheticSkiDay();
    final flatBaro = SkiTelemetryData(
      hasAccel: true,
      hasBarometer: true,
      samples: [
        for (final p in pts)
          SkiSecondSample(tsMs: p.tsMs, baroDeltaM: 0.0, peakG: 1.0),
      ],
    );
    final res = analyzeSkiSession(points: pts, telemetry: flatBaro)!;
    expect(res.altitudeSource, SkiAltitudeSource.gps);
    expect(res.runCount, 2);
    // 1,0 g Stand-Gravitation allein erzeugt keine Kurvendynamik-Karte
    expect(res.motion, isNull);
  });

  test('A3: Position.speed == 0.0 trotz echter Bewegung nutzt Positionsdifferenz', () {
    final base = _syntheticSkiDay();
    final zeroSpeedPts = [
      for (final p in base)
        RoutePoint(
          seq: p.seq,
          tsMs: p.tsMs,
          lat: p.lat,
          lng: p.lng,
          alt: p.alt,
          accuracy: p.accuracy,
          speed: 0.0,
        ),
    ];
    final res = analyzeSkiSession(points: zeroSpeedPts)!;
    expect(res.runCount, 2);
    expect(res.maxSpeedMps, greaterThan(20.0));
  });

  test('A2: Spärliche GPS-Fixes alle 5–6 s erkennen Abfahrten und Lifte zuverlässig', () {
    final full = _syntheticSkiDay();
    // Nur jeden 6. Punkt behalten (6 s Abstand > ±5 s Fenster!)
    final sparse = [for (var i = 0; i < full.length; i += 6) full[i]];
    final res = analyzeSkiSession(points: sparse)!;
    expect(res.runCount, 2);
    expect(res.liftCount, 1);
    expect(res.totalVerticalDropM, greaterThan(550));
    expect(res.maxSpeedMps, greaterThan(22.0));
  });

  test('A2: Setzt das GPS in der Gondel immer wieder aus, bleibt es ein Lift', () {
    final rnd = math.Random(7);
    var alone = 0;
    for (var day = 0; day < 20; day++) {
      final pts = _patchyGondola(rnd);
      final res = analyzeSkiSession(points: pts)!;
      expect(res.runCount, 1, reason: 'Tag $day');
      expect(res.liftCount, 1, reason: 'Tag $day');
      alone += res.profile.where((q) => q.gap).length;
    }
    expect(alone, greaterThan(20)); // sonst prüft der Test nichts
  });
}

/// Zwölf Minuten Gondel mit Punkten alle 2 bis 50 s und schwankender
/// GPS-Höhe, danach eine Abfahrt mit einem Punkt je Sekunde.
List<RoutePoint> _patchyGondola(math.Random rnd) {
  final pts = <RoutePoint>[];
  final t0 = DateTime(2026, 12, 26, 9, 0).millisecondsSinceEpoch;
  void fix(double sec, double m, double alt, double v, double noise) =>
      pts.add(RoutePoint(
        seq: pts.length,
        tsMs: t0 + (sec * 1000).round(),
        lat: 47.26 + m / 111195,
        lng: 11.4,
        alt: alt + (rnd.nextDouble() - .5) * noise,
        accuracy: 8,
        speed: v,
      ));
  var next = 0.0;
  for (var s = 0.0; s <= 720; s++) {
    if (s < next) continue;
    fix(s, s * 5, 1200 + s * 1.1, 5, 12);
    next = s + 2 + math.min(48, -math.log(1 - rnd.nextDouble()) * 12);
  }
  for (var s = 0.0; s <= 300; s++) {
    fix(780 + s, 3600 - s * 12, 1992 - s * 2.6, 12, 2);
  }
  return pts;
}
