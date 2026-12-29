// Feature 22 – GPS-Spur gegen Pisten und Lifte abgleichen (A3, A9).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/piste_matcher.dart';

import 'support/booklet_fixture.dart';

final _t0 = DateTime(2026, 12, 27, 10).millisecondsSinceEpoch;

/// Piste von (0, 1500) nach (0, 0), Zeitmessung über die ganze Linie.
ResortPiste _piste(String id, List<List<(double, double)>> lines,
    {List<List<int>>? paths, bool timed = true}) {
  final geo = [for (final l in lines) lineOf(l)];
  return ResortPiste(
    id: id,
    ref: id,
    name: id,
    difficulty: PisteDifficulty.red,
    lengthM: geo.fold(0, (a, l) => a + lineLength(l)),
    lines: geo,
    paths: paths ?? [for (var i = 0; i < geo.length; i++) [i]],
    timedLine: timed ? geo.first : null,
  );
}

const _down = [(0.0, 1500.0), (0.0, 0.0)];
const _liftUp = [(300.0, 0.0), (300.0, 1500.0)];

ResortLift _lift(String id, List<(double, double)> l) => ResortLift(
      id: id,
      name: id,
      liftKind: LiftKind.chair,
      lengthM: lineLength(lineOf(l)),
      lines: [lineOf(l)],
    );

SkiResort _resort(List<ResortPiste> p, [List<ResortLift> l = const []]) =>
    SkiResort(
      id: 'way/1',
      name: 'Testberg',
      box: GeoBox.of([at(-3000, -3000), at(3000, 3000)])!,
      isArea: true,
      pistes: p,
      lifts: l,
      updatedMs: 0,
    );

List<BookletCheckin> _match(SkiResort r, List<RoutePoint> pts,
        {List<(int, int)> pauses = const []}) =>
    matchSession(
        resort: r, sessionId: 's1', points: pts, pausesMs: pauses);

List<BookletCheckin> _of(List<BookletCheckin> c, String id) =>
    [for (final e in c) if (e.itemId == id) e];

void main() {
  test('A3: ganze Abfahrt mit Schwüngen hakt die Piste ab', () {
    final c = _match(
      _resort([_piste('p1', [_down])]),
      ride(_down, startMs: _t0, speed: 14, carve: 12),
    );
    final hit = c.single;
    expect(hit.itemId, 'p1');
    expect(hit.runIndex, 1);
    expect(hit.sessionId, 's1');
    expect((hit.tsMs - _t0).abs(), lessThan(15000));
    expect(hit.maxSpeedMps, closeTo(14, .5));
    expect(hit.season, const SkiSeason(2026));
  });

  test('A3: 75 % der Piste reichen, 70 % nicht', () {
    final r = _resort([_piste('p1', [_down])]);
    List<BookletCheckin> share(double f) => _match(
        r, ride([(0, 1500), (0, 1500 * (1 - f))], startMs: _t0, noise: 1));
    expect(share(.77), hasLength(1));
    expect(share(.70), isEmpty);
  });

  test('A3: ein Lift zählt ab 60 %', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    List<BookletCheckin> share(double f) => _match(
        r,
        ride([(300, 0), (300, 1500 * f)],
            startMs: _t0, speed: 5, altTop: 1500, altEnd: 1500 + 400 * f));
    expect(share(.63), hasLength(1));
    expect(share(.55), isEmpty);
  });

  test('A3: bei Varianten ist der Hauptweg das Maß', () {
    // Hauptweg 1500 m, daneben eine Variante der oberen 600 m und eine kurze
    // Abzweigung von oben.
    final r = _resort([
      _piste('p1', [
        [(0.0, 1500.0), (0.0, 900.0)],
        [(0.0, 900.0), (0.0, 0.0)],
        [(0.0, 1500.0), (150.0, 1200.0), (0.0, 900.0)],
        [(0.0, 1500.0), (-400.0, 1100.0)],
      ], paths: [
        [2, 1],
        [0, 1],
      ], timed: false),
    ]);
    expect(_match(r, ride(_down, startMs: _t0)), hasLength(1));
    expect(
        _match(
            r,
            ride([(0, 1500), (150, 1200), (0, 900), (0, 0)], startMs: _t0)),
        hasLength(1));
    expect(_match(r, ride([(0, 1500), (0, 600)], startMs: _t0)), isEmpty,
        reason: '900 von rund 1570 m');
    expect(_match(r, ride([(0, 1500), (-400, 1100)], startMs: _t0)), isEmpty,
        reason: 'nur die Abzweigung');
  });

  test('A3: Kreuzen und danebenfahren zählt nicht', () {
    final r = _resort([
      _piste('quer', [
        [(-700.0, 700.0), (700.0, 650.0)],
      ]),
      _piste('kurz', [
        [(-60.0, 900.0), (60.0, 900.0)],
      ]),
      _piste('neben', [
        [(60.0, 1500.0), (60.0, 0.0)],
      ]),
      _piste('p1', [_down]),
    ]);
    final c = _match(r, ride(_down, startMs: _t0, carve: 8));
    expect(c.map((e) => e.itemId), ['p1']);
  });

  test('A3: Lift neben der Piste hakt nur den Lift ab', () {
    final r = _resort([
      _piste('unterm-lift', [
        [(300.0, 1500.0), (300.0, 0.0)],
      ]),
    ], [
      _lift('l1', _liftUp),
      // In der Karte bergab gezeichnet, gefahren wird trotzdem hinauf.
      _lift('l2', [(310, 1500), (310, 0)]),
      _lift('fern', [(500, 0), (500, 1500)]),
    ]);
    final c = _match(
        r,
        ride(_liftUp, startMs: _t0, speed: 5, altTop: 1500, altEnd: 1900));
    expect(c.map((e) => (e.kind, e.itemId)),
        [(BookletKind.lift, 'l1'), (BookletKind.lift, 'l2')]);
    expect(c.first.maxSpeedMps, isNull);
    expect(c.first.durationMs, isNull);
  });

  /// Liftfahrt mit Halt bei [stopAt] der Strecke. [points]: Kommen im Stand
  /// weiter GPS-Punkte?
  List<RoutePoint> liftWithStop(double stopAt, int stopSec,
      {bool points = true, double altNoise = 0}) {
    final y = 1500 * stopAt, h = 1500 + 400 * stopAt;
    final rnd = math.Random(4);
    return [
      for (final p in chainRides([
        (t) => ride([(300, 0), (300, y)],
            startMs: t, speed: 5, altTop: 1500, altEnd: h),
        if (points)
          (t) => [
                for (var i = 0; i < stopSec; i++)
                  ...ride([(300, y), (300, y)],
                          startMs: t + i * 1000, altTop: h, altEnd: h, seed: i)
                      .take(1),
              ],
        (t) => ride([(300, y), (300, 1500)],
            startMs: t, speed: 5, altTop: h, altEnd: 1900),
      ], _t0, gapSec: points ? 1 : stopSec))
        RoutePoint(
          seq: p.seq,
          tsMs: p.tsMs,
          lat: p.lat,
          lng: p.lng,
          accuracy: p.accuracy,
          speed: p.speed,
          alt: p.alt! + (rnd.nextDouble() - .5) * 2 * altNoise,
        ),
    ];
  }

  test('A3: Lift, der unterwegs stehen bleibt, bekommt seinen Haken', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    for (final at in [.2, .4, .5, .6, .8]) {
      for (final sec in [30, 60, 300]) {
        for (final points in [true, false]) {
          expect(_match(r, liftWithStop(at, sec, points: points)), hasLength(1),
              reason: '$sec s Halt bei $at, Punkte im Stand: $points');
        }
      }
    }
  });

  test('A3/A9: Rast kurz nach dem Start oder vor dem Ziel kostet nichts', () {
    // Zwei Pisten: 1000 m mit 150 und 450 m mit 70 Höhenmetern.
    for (final (len, drop) in [(1000.0, 150.0), (450.0, 70.0)]) {
      final r = _resort([
        _piste('p1', [
          [(0.0, len), (0.0, 0.0)],
        ]),
      ]);
      for (final at in [80.0, 130.0, len / 2, len - 130, len - 80]) {
        for (final sec in [65, 90, 600]) {
          final y = len - at, h = 1500 + drop * (1 - at / len);
          final pts = chainRides([
            (t) => ride([(0, len), (0, y)],
                startMs: t, speed: 7, altTop: 1500 + drop, altEnd: h),
            (t) => ride([(0, y), (0, 0)],
                startMs: t, speed: 7, altTop: h, altEnd: 1500),
          ], _t0, gapSec: sec);
          final c = _match(r, pts);
          expect(c, hasLength(1), reason: '$len m, $sec s Rast nach $at m');
          expect(c.single.durationMs! / 1000, closeTo(len * .9 / 7 + sec, 4),
              reason: '$len m, $sec s Rast nach $at m');
        }
      }
    }
  });

  test('A3: Variante, die mitten aus einem Kartenstück abzweigt, zählt', () {
    final r = _resort([
      _piste('p1', [
        [(0.0, 1500.0), (0.0, 0.0)],
        [(0.0, 700.0), (250.0, 500.0), (300.0, 0.0)],
      ], paths: [
        [0],
      ]),
    ]);
    final c = _match(
        r,
        ride([(0, 1500), (0, 700), (250, 500), (300, 0)], startMs: _t0));
    expect(c, hasLength(1));
    expect(c.single.durationMs, isNull, reason: 'gestoppt wird der Hauptweg');
  });

  test('A3: parallele Teilstücke zählen nicht doppelt', () {
    final r = _resort([
      _piste('p1', [
        [(0.0, 1500.0), (0.0, 0.0)],
        [(12.0, 1500.0), (12.0, 700.0)],
      ], paths: [
        [0],
      ]),
    ]);
    expect(_match(r, ride([(6, 1500), (6, 700)], startMs: _t0)), isEmpty,
        reason: '800 von 1500 m, auch wenn zwei Linien danebenliegen');
  });

  test('A3: Rast an der Talstation verschiebt die Uhrzeit des Lifts nicht', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    final pts = chainRides([
      (t) => [
            for (var i = 0; i < 1500; i++)
              ...ride([(300, 0), (300, 0)],
                      startMs: t + i * 1000,
                      altTop: 1500,
                      altEnd: 1500,
                      noise: 8,
                      seed: i)
                  .take(1),
          ],
      (t) => ride(_liftUp, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
    ], _t0, gapSec: 1);
    expect((_match(r, pts).single.tsMs - _t0) / 1000, closeTo(1500, 15));
  });

  test('A3: Rast an der Bergstation verschiebt die Uhrzeit der Piste nicht',
      () {
    // Die Piste beginnt kurz vor der Bergstation, der Lift fährt ihre ersten
    // Meter also in derselben Richtung mit.
    const top = [(0.0, 1500.0), (200.0, 1400.0), (200.0, 0.0)];
    for (final timed in [true, false]) {
      final r = _resort([
        _piste('p1', [
          [(-60.0, 1500.0), ...top],
        ], timed: timed),
      ]);
      // Beim Warten kommt gar kein GPS-Punkt, oder es zittert.
      for (final noise in [0.0, 6.0]) {
        final pts = chainRides([
          (t) => ride([(-1500, 1500), (0, 1500)],
              startMs: t, speed: 5, altTop: 1700, altEnd: 2000),
          if (noise > 0)
            (t) => [
                  for (var i = 0; i < 600; i++)
                    ...ride([(0, 1500), (0, 1500)],
                            startMs: t + i * 1000,
                            altEnd: 2000,
                            noise: noise,
                            seed: i)
                        .take(1),
                ],
          (t) => ride(top, startMs: t, altTop: 2000, altEnd: 1700),
        ], _t0, gapSec: noise > 0 ? 1 : 600);
        final hit = _match(r, pts).single;
        expect((hit.tsMs - _t0) / 1000, closeTo(900, 20),
            reason: 'gestoppt $timed, Zittern $noise');
        expect(hit.durationMs, timed ? isNotNull : isNull);
      }
    }
  });

  test('A3: Rast am Abzweig verschiebt die Uhrzeit der nächsten Piste nicht',
      () {
    // p2 zweigt 30 m vor dem Rastplatz von p1 ab. Der Halt danach, unterwegs
    // auf p2, gehört dagegen zur Fahrt.
    final r = _resort([
      _piste('p1', [_down]),
      _piste('p2', [
        [(0.0, 780.0), (0.0, 740.0), (400.0, 500.0), (400.0, 0.0)],
      ]),
    ]);
    final pts = chainRides([
      (t) => ride([(0, 1500), (0, 750)], startMs: t, altTop: 2000, altEnd: 1850),
      (t) => ride([(0, 750), (0, 740), (400, 500), (400, 300)],
          startMs: t, altTop: 1850, altEnd: 1760),
      (t) => ride([(400, 300), (400, 0)],
          startMs: t, altTop: 1760, altEnd: 1700),
    ], _t0, gapSec: 600);
    final hit = _of(_match(r, pts), 'p2').single;
    final off = 750 / 12 + 600;
    expect((hit.tsMs - _t0) / 1000, closeTo(off, 15));
    expect(hit.durationMs! / 1000, greaterThan(600));
  });

  test('A3: zwei Liftfahrten ohne aufgezeichnete Abfahrt sind zwei', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    List<RoutePoint> up(int t) =>
        ride(_liftUp, startMs: t, speed: 5, altTop: 1500, altEnd: 1900);
    expect(_match(r, chainRides([up, up], _t0, gapSec: 400)), hasLength(2));
  });

  test('A3: kurzer Übungslift mit Halt bekommt seinen Haken', () {
    const kurz = [(300.0, 0.0), (300.0, 200.0)];
    final r = _resort([], [_lift('l1', kurz)]);
    final pts = chainRides([
      (t) => ride([(300, 0), (300, 100)],
          startMs: t, speed: 2, altTop: 1500, altEnd: 1520),
      (t) => ride([(300, 100), (300, 200)],
          startMs: t, speed: 2, altTop: 1520, altEnd: 1540),
    ], _t0, gapSec: 70);
    expect(_match(r, pts), hasLength(1));
  });

  test('A3: GPS-Ausfall in der Gondel kostet den Haken nicht', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    for (final from in [20, 100, 180]) {
      final pts = [
        for (final p in ride(_liftUp,
            startMs: _t0, speed: 5, altTop: 1500, altEnd: 1900))
          if (p.tsMs < _t0 + from * 1000 || p.tsMs > _t0 + (from + 100) * 1000)
            p,
      ];
      expect(_match(r, pts), hasLength(1), reason: '100 s ab Sekunde $from');
    }
  });

  test('A3: zweimal derselbe Lift sind zwei Liftfahrten', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    List<RoutePoint> up(int t) =>
        ride(_liftUp, startMs: t, speed: 5, altTop: 1500, altEnd: 1900);
    final pts = chainRides([
      up,
      (t) => ride(_down, startMs: t, altTop: 1900, altEnd: 1500),
      up,
    ], _t0);
    expect(_match(r, pts).map((e) => e.runIndex), [1, 2]);
  });

  test('A3: drei Runden am Übungshang sind drei Fahrten', () {
    const hang = [(0.0, 250.0), (0.0, 0.0)];
    final r = _resort([_piste('p1', [hang])]);
    final pts = chainRides([
      for (var i = 0; i < 3; i++) ...[
        (t) => ride([(60, 0), (60, 250)],
            startMs: t, speed: 2.5, altTop: 1500, altEnd: 1530, seed: i),
        (t) => ride(hang,
            startMs: t, speed: 7, altTop: 1530, altEnd: 1500, seed: i + 9),
      ],
    ], _t0, gapSec: 20);
    expect(_match(r, pts), hasLength(3));
  });

  test('A3: ein Gegenanstieg teilt die Piste nicht', () {
    const lang = [(0.0, 2000.0), (0.0, 0.0)];
    final r = _resort([_piste('p1', [lang])]);
    final pts = chainRides([
      (t) => ride([(0, 2000), (0, 1500)],
          startMs: t, altTop: 1900, altEnd: 1800),
      (t) => ride([(0, 1500), (0, 1380)],
          startMs: t, speed: 2, altTop: 1800, altEnd: 1816),
      (t) => ride([(0, 1380), (0, 0)],
          startMs: t, altTop: 1816, altEnd: 1500),
    ], _t0, gapSec: 1);
    expect(_match(r, pts), hasLength(1));
    expect(_match(r, pts).single.durationMs, isNotNull);
  });

  test('A3: Abfahrt neben dem Lift hakt den Lift nicht ab', () {
    final r = _resort([], [_lift('l1', _liftUp)]);
    expect(
        _match(r, ride([(300, 1500), (300, 0)], startMs: _t0)), isEmpty);
  });

  test('A3: ein Skitag mit Lift und zwei Abfahrten', () {
    final r = _resort([_piste('p1', [_down])], [_lift('l1', _liftUp)]);
    final pts = chainRides([
      (t) => ride(_down, startMs: t, speed: 12, altTop: 1900, altEnd: 1500),
      (t) => ride(_liftUp, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
      (t) => ride(_down, startMs: t, speed: 18, altTop: 1900, altEnd: 1500),
    ], _t0);
    final c = _match(r, pts);
    final p = _of(c, 'p1');
    expect(p, hasLength(2));
    expect(p.map((e) => e.runIndex).toSet(), hasLength(2));
    expect(p[1].maxSpeedMps!, greaterThan(p[0].maxSpeedMps!));
    expect(p[1].durationMs!, lessThan(p[0].durationMs!));
    expect(_of(c, 'l1'), hasLength(1));
  });

  test('A3: Rast auf halber Strecke teilt die Piste nicht', () {
    final r = _resort([_piste('p1', [_down])]);
    final pts = chainRides([
      (t) => ride([(0, 1500), (0, 750)],
          startMs: t, altTop: 1900, altEnd: 1700),
      (t) => ride([(0, 750), (0, 0)], startMs: t, altTop: 1700, altEnd: 1500),
    ], _t0, gapSec: 1200);
    final c = _match(r, pts);
    expect(c, hasLength(1));
    // Stopps zählen mit: gut 20 Minuten Rast stecken in der Zeit.
    expect(c.single.durationMs!, greaterThan(1200 * 1000));
  });

  test('A3: ohne aufgezeichneten Lift bleiben zwei Fahrten zwei Fahrten', () {
    final r = _resort([_piste('p1', [_down])]);
    final pts = chainRides([
      (t) => ride(_down, startMs: t, altTop: 1900, altEnd: 1500),
      (t) => ride(_down, startMs: t, altTop: 1900, altEnd: 1500),
    ], _t0, gapSec: 600);
    expect(_match(r, pts), hasLength(2));
  });

  test('A3: ohne Höhe gibt es keinen Haken', () {
    final pts = [
      for (final p in ride(_down, startMs: _t0))
        RoutePoint(
            seq: p.seq, tsMs: p.tsMs, lat: p.lat, lng: p.lng, speed: p.speed),
    ];
    expect(_match(_resort([_piste('p1', [_down])]), pts), isEmpty);
  });

  test('A3: Variante einer verzweigten Piste zählt', () {
    final r = _resort([
      _piste('p1', [
        [(0.0, 1500.0), (0.0, 1000.0)],
        [(0.0, 1000.0), (0.0, 0.0)],
        [(0.0, 1000.0), (200.0, 500.0), (0.0, 0.0)],
      ], paths: [
        [0, 2],
        [0, 1],
      ], timed: false),
    ]);
    for (final way in [
      _down,
      const [(0.0, 1500.0), (0.0, 1000.0), (200.0, 500.0), (0.0, 0.0)],
    ]) {
      final c = _match(r, ride(way, startMs: _t0));
      expect(c, hasLength(1));
      expect(c.single.durationMs, isNull);
    }
  });

  test('A3: in der Karte verkehrt herum gezeichnete Piste zählt trotzdem', () {
    final r = _resort([
      _piste('p1', [
        [(0.0, 0.0), (0.0, 1500.0)],
      ]),
    ]);
    final c = _match(r, ride(_down, startMs: _t0, speed: 15));
    expect(c, hasLength(1));
    expect(c.single.durationMs! / 1000, closeTo(1350 / 15, 1.5));
  });

  test('A3: flacher Verbindungsweg gegen die Pistenrichtung zählt nicht', () {
    final r = _resort([
      _piste('weg', [
        [(500.0, 0.0), (0.0, 0.0)],
      ]),
    ]);
    // Erst 1500 m den Hang hinunter, dann eben gegen die Richtung hinaus.
    final pts = chainRides([
      (t) => ride(_down, startMs: t, altTop: 1900, altEnd: 1500),
      (t) => ride([(0, 0), (500, 0)],
          startMs: t, speed: 6, altTop: 1500, altEnd: 1500),
    ], _t0, gapSec: 2);
    expect(_match(r, pts), isEmpty);
  });

  test('A3: Serpentinen bringen den Abgleich nicht durcheinander', () {
    final zig = <(double, double)>[
      for (var i = 0; i < 8; i++) ...[
        (i.isEven ? 0.0 : 400.0, 1000.0 - i * 30),
        (i.isEven ? 400.0 : 0.0, 1000.0 - i * 30),
      ],
    ];
    final r = _resort([_piste('zig', [zig])]);
    final len = lineLength(lineOf(zig));
    final c = _match(r, ride(zig, startMs: _t0, speed: 10, carve: 3));
    expect(c, hasLength(1));
    expect(c.single.durationMs! / 1000, closeTo(len * .9 / 10, 6));
    // Geradeaus den Hang hinunter ist nicht die Serpentinenpiste.
    expect(
        _match(r, ride([(200, 1050), (200, 700)], startMs: _t0, speed: 8)),
        isEmpty);
  });

  group('A9: Bestzeit', () {
    final r = _resort([_piste('p1', [_down])]);

    test('A9: Zeit zwischen Start- und Ziellinie (5 % bis 95 %)', () {
      for (final v in [8.0, 13.0, 21.0]) {
        final c = _match(r, ride(_down, startMs: _t0, speed: v));
        expect(c.single.durationMs! / 1000, closeTo(1350 / v, 1.5),
            reason: '$v m/s');
      }
    });

    test('A9: vergleichbar, auch wenn man vor dem Start oben seitlich einfährt',
        () {
      final a = _match(r, ride(_down, startMs: _t0, speed: 15));
      final b = _match(
          r,
          ride([(-250, 1600), (0, 1480), (0, -200)],
              startMs: _t0, speed: 15));
      expect(b.single.durationMs! / 1000,
          closeTo(a.single.durationMs! / 1000, 2));
    });

    test('A9: Haken ohne Zeit, wenn ein Stück fehlt', () {
      expect(
          _match(r, ride([(0, 1300), (0, 0)], startMs: _t0)).single.durationMs,
          isNull,
          reason: 'Startlinie nicht überquert');
      expect(
          _match(r, ride([(0, 1500), (0, 200)], startMs: _t0))
              .single
              .durationMs,
          isNull,
          reason: 'Ziellinie nicht überquert');
      expect(
          _match(
              r,
              ride([(0, 1500), (0, 1000), (150, 900), (150, 800), (0, 700), (0, 0)],
                  startMs: _t0)).single.durationMs,
          isNull,
          reason: 'mittendrin über 10 % neben der Piste');
    });

    test('A9: GPS-Lücke über 10 s und 60 m verhindert die Zeit', () {
      final pts = ride(_down, startMs: _t0, speed: 12);
      List<RoutePoint> cut(int from, int to) => [
            for (var i = 0; i < pts.length; i++)
              if (i < from || i >= to) pts[i],
          ];
      expect(_match(r, cut(50, 56)).single.durationMs, isNotNull);
      expect(_match(r, cut(50, 63)).single.durationMs, isNull);
    });

    test('A9: Stehenbleiben ist keine Lücke, zählt aber mit', () {
      final pts = chainRides([
        (t) => ride([(0, 1500), (0, 800)],
            startMs: t, speed: 14, altTop: 1900, altEnd: 1700),
        (t) => ride([(0, 798), (0, 0)],
            startMs: t, speed: 14, altTop: 1700, altEnd: 1500),
      ], _t0, gapSec: 45);
      final c = _match(r, pts);
      expect(c.single.durationMs! / 1000, closeTo(1350 / 14 + 45, 3));
    });

    test('A9: ein Halt gleich hinter der Startlinie zählt mit', () {
      // Startlinie bei y = 1425. 120 s Stand 4 m dahinter, das GPS zittert.
      for (var seed = 1; seed <= 8; seed++) {
        final pts = chainRides([
          (t) => ride([(0, 1500), (0, 1421)], startMs: t, altEnd: 1990),
          (t) => [
                for (var i = 0; i < 120; i++)
                  ...ride([(0, 1421), (0, 1421)],
                          startMs: t + i * 1000,
                          altTop: 1990,
                          altEnd: 1990,
                          noise: 9,
                          seed: seed * 1000 + i)
                      .take(1),
              ],
          (t) => ride([(0, 1421), (0, 0)],
              startMs: t, altTop: 1990, altEnd: 1800),
        ], _t0, gapSec: 1);
        expect(_match(r, pts).single.durationMs! / 1000,
            closeTo(1350 / 12 + 120, 6),
            reason: 'Zittern $seed');
      }
    });

    test('A9: Pause der Aufzeichnung auf der Messstrecke verhindert die Zeit',
        () {
      final pts = ride(_down, startMs: _t0, speed: 12);
      expect(
          _match(r, pts, pauses: [(_t0 + 40000, _t0 + 45000)])
              .single
              .durationMs,
          isNull);
      expect(
          _match(r, pts, pauses: [(_t0 - 90000, _t0 - 60000)])
              .single
              .durationMs,
          isNotNull);
    });
  });

  test('A3: ein langer Skitag bleibt flott', () {
    final rnd = math.Random(3);
    final pistes = [
      for (var i = 0; i < 80; i++)
        _piste('p$i', [
          [
            for (var k = 0; k < 40; k++)
              (i * 40.0 - 1600 + rnd.nextInt(10), 1500.0 - k * 38),
          ],
        ]),
    ];
    final pts = chainRides([
      for (var i = 0; i < 15; i++) ...[
        (t) => ride(_down, startMs: t, altTop: 1900, altEnd: 1500),
        (t) => ride(_liftUp, startMs: t, speed: 5, altTop: 1500, altEnd: 1900),
      ],
    ], _t0);
    final sw = Stopwatch()..start();
    _match(_resort(pistes, [_lift('l1', _liftUp)]), pts);
    expect(sw.elapsedMilliseconds, lessThan(4000));
  });
}
