// Feature 23 – Verlauf einer Abfahrt (B4–B7), rein gerechnet.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/gps/route_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/run/run_track.dart';
import 'package:openstrap_edge/takt/ski/ski_analyzer.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';

import 'support/run_fixture.dart';

/// Flach, steil, mittel.
const _legs = [Leg(30, 8, 8), Leg(30, 16, 26), Leg(30, 12, 17)];

/// Tempo am Hang (Feature 25): Die Strecke auf der Karte ist kürzer.
double _onSlope(double v, double deg) => v / math.cos(deg * math.pi / 180);

RunTrack _track(List<Leg> legs, {bool pulse = true}) {
  final day = skiDay([legs], pulse: pulse);
  expect(day.runs, hasLength(1));
  return RunTrack.of(day, day.runs.single);
}

void main() {
  test('B7: Länge, Tempo und Gefälle sind dieselben wie in der Liste', () {
    final t = _track(_legs), r = t.run;
    expect(t.pts.length, r.endPointIndex - r.startPointIndex + 1);
    expect(t.distM.first, 0);
    expect(t.distM.last, closeTo(r.distanceM, 1e-6));
    expect(t.speedMps[t.fastest!], r.maxSpeedMps);
    expect(t.slopeDeg[t.steepest!], r.maxSlopeDeg);
    expect(t.slopeDeg.whereType<double>().reduce(math.max), r.maxSlopeDeg);
    expect(t.altM.first, closeTo(r.startAltM, 1e-9));
    expect(t.altM.last, closeTo(r.endAltM, 1e-9));
    expect(t.playEnd, closeTo(r.durationSec, 1));
  });

  test('B5: Tempo und Gefälle stimmen an jeder Stelle', () {
    final t = _track(_legs);
    for (final (sec, v, deg)
        in [(15, 8.0, 8.0), (45, 16.0, 26.0), (75, 12.0, 17.0)]) {
      final i = t.nearest(sec.toDouble());
      expect(t.speedMps[i], closeTo(_onSlope(v, deg), .1));
      expect(t.slopeDeg[i], closeTo(deg, 1.5), reason: 'nach $sec s');
      expect(slopeGradeForDeg(t.slopeDeg[i]!), slopeGradeForDeg(deg));
    }
    expect(t.distM[t.steepest!], inInclusiveRange(240, 720));
  });

  test('B5: Blau bis 14 Grad, Schwarz ab 22 Grad', () {
    expect([for (final d in [13.9, 14.0, 21.9, 22.0]) slopeGradeForDeg(d)], [
      SkiSlopeGrade.blue,
      SkiSlopeGrade.red,
      SkiSlopeGrade.red,
      SkiSlopeGrade.black,
    ]);
  });

  test('B5: Puls nur, wenn er höchstens fünf Sekunden alt ist', () {
    final pts = skiDayPoints([_legs]);
    final all = pulseFor(pts), run = pts[pts.length - 40].tsMs;
    final day = analyzeSkiSession(points: pts, hr: [
      for (final s in all)
        if ((s.tsMs - run).abs() > 15000) s,
    ])!;
    final t = RunTrack.of(day, day.runs.single);
    expect(t.hr.whereType<int>(), isNotEmpty);
    expect(t.hr, contains(null));
    for (final (i, v) in t.hr.indexed) {
      final ts = day.profile[t.run.startPointIndex + i].tsMs;
      final near = [
        for (final s in all)
          if ((s.tsMs - run).abs() > 15000 && (s.tsMs - ts).abs() <= 5000) s.hr,
      ];
      expect(v == null, near.isEmpty);
      if (v != null) expect(near, contains(v));
    }
    expect(_track(_legs, pulse: false).hr, everyElement(isNull));
  });

  test('B5/B7: in einer GPS-Lücke steht nichts und die Uhr springt drüber', () {
    final t = _track(const [
      Leg(30, 12, 15),
      Leg(20, 12, 15, blind: true),
      Leg(30, 12, 15),
    ]);
    final at = t.gap.indexOf(true);
    expect(t.gap.where((g) => g), hasLength(1));
    expect(t.distM[at] - t.distM[at - 1], greaterThan(200));
    expect(t.playS[at] - t.playS[at - 1], lessThan(.1));
    expect(t.playEnd, closeTo(60, 3));
    // Der Punkt gleitet nicht durch die Lücke, sondern springt.
    for (var f = 0.0; f <= 1; f += .1) {
      final s = t.playS[at - 1] + (t.playS[at] - t.playS[at - 1]) * f;
      expect([t.pts[at - 1], t.pts[at]], contains(t.placeAt(s)));
    }
  });

  test('B5: der Punkt läuft lückenlos vom Start bis ins Ziel', () {
    final t = _track(_legs);
    expect(t.placeAt(0), t.pts.first);
    expect(t.placeAt(t.playEnd + 5), t.pts.last);
    expect(t.nearest(t.playEnd + 5), t.pts.length - 1);
    var last = -1.0;
    for (var s = 0.0; s <= t.playEnd; s += .1) {
      final d = t.distAt(s);
      expect(d, greaterThanOrEqualTo(last));
      expect(d - math.max(last, 0), lessThan(2));
      last = d;
    }
    for (var i = 1; i < t.playS.length; i++) {
      expect(t.playS[i], greaterThan(t.playS[i - 1]));
      expect(t.nearest(t.playS[i]), i);
      expect(t.indexAtDist(t.distM[i]), i);
    }
  });

  group('B6: längster Halt', () {
    test('Stehen ohne neue GPS-Punkte zählt', () {
      final t = _track(const [
        Leg(30, 12, 15),
        Leg(12, 0, 0),
        Leg(20, 12, 15),
        Leg(18, 0, 0),
        Leg(30, 12, 15),
      ]);
      expect(t.halt!.sec, inInclusiveRange(17, 20));
      expect(t.distM[t.halt!.index], closeTo(588, 15));
      expect(t.gap, everyElement(isFalse));
    });

    test('unter zehn Sekunden ist kein Halt', () {
      expect(
          _track(const [Leg(30, 12, 15), Leg(7, 0, 0), Leg(30, 12, 15)]).halt,
          isNull);
    });

    test('langsames Rutschen ist kein Halt', () {
      expect(
          _track(const [Leg(30, 12, 15), Leg(40, 2, 15), Leg(30, 12, 15)])
              .halt,
          isNull);
    });

    test('im Halt steht das Tempo auf null, danach gleich wieder richtig', () {
      final t = _track(const [Leg(30, 12, 15), Leg(18, 0, 0), Leg(30, 12, 15)]);
      final i = t.halt!.index, from = t.playS[i], to = t.playS[i + 1];
      expect(to - from, greaterThan(15));
      expect(t.speedMps[i], 0);
      // Beim Abspielen bis zum Losfahren, nicht nur die erste Hälfte.
      for (var s = from; s < to - .1; s += .5) {
        expect(t.speedMps[t.nearest(s)], 0, reason: '$s s');
      }
      expect(t.speedMps[t.nearest(to)], closeTo(_onSlope(12, 15), .1));
      expect(t.speedMps[i - 1], closeTo(_onSlope(12, 15), .1));
      // Langsames Fahren mit seltenem GPS ist kein Stehen.
      expect(_track(const [Leg(30, 12, 15), Leg(40, 2, 15), Leg(30, 12, 15)])
          .speedMps, isNot(contains(0)));
    });

    test('auch wenn das GPS im Stehen dauernd zittert, steht das Tempo auf null',
        () {
      final pts = skiDayPoints([
        const [Leg(30, 12, 15), Leg(18, 0, 0), Leg(30, 12, 15)],
      ]);
      final i = [
        for (var i = 1; i < pts.length; i++)
          if (pts[i].tsMs - pts[i - 1].tsMs == 19000) i,
      ].single;
      final a = pts[i - 1];
      for (var k = 4; k > 0; k--) {
        pts.insert(
            i,
            RoutePoint(
              seq: 0,
              tsMs: a.tsMs + k * 4000,
              lat: a.lat + (k.isOdd ? 5 : 0) / kMetersPerDegree,
              lng: a.lng,
              alt: a.alt,
              accuracy: 5,
              speed: .6,
            ));
      }
      final day = analyzeSkiSession(points: pts)!;
      final t = RunTrack.of(day, day.runs.single);
      expect(t.speedMps[t.halt!.index], 0);
      expect(t.speedMps[t.fastest!], closeTo(_onSlope(12, 15), .1));
    });

    test('neun Sekunden sind noch kein Halt, elf schon', () {
      for (final (sec, seen) in [(8, false), (10, true)]) {
        // Von Punkt zu Punkt eine Sekunde länger, weil die Fahrt dazwischenliegt.
        final t = _track([const Leg(30, 8, 15), Leg(sec, 0, 0), const Leg(30, 8, 15)]);
        expect(t.halt?.sec, seen ? sec + 1 : null);
      }
    });

    test('GPS-Zittern beim Stehen beendet den Halt nicht', () {
      final pts = skiDayPoints([
        const [Leg(30, 12, 15), Leg(18, 0, 0), Leg(30, 12, 15)],
      ]);
      // Mitten im Stehen ein Punkt, der sechs Meter daneben liegt.
      final i = [
        for (var i = 1; i < pts.length; i++)
          if (pts[i].tsMs - pts[i - 1].tsMs == 19000) i,
      ].single;
      final a = pts[i - 1];
      pts.insert(
          i,
          RoutePoint(
            seq: 0,
            tsMs: a.tsMs + 9000,
            lat: a.lat + 6 / kMetersPerDegree,
            lng: a.lng,
            alt: a.alt,
            accuracy: 5,
            speed: .6,
          ));
      final day = analyzeSkiSession(points: pts)!;
      final t = RunTrack.of(day, day.runs.single);
      expect(t.halt!.sec, inInclusiveRange(17, 20));
    });
  });

  test('B6: ein einzelner GPS-Ausreißer ist nicht die schnellste Stelle', () {
    final pts = skiDayPoints([_legs]);
    final k = pts.length - 15, a = pts[k];
    pts[k] = RoutePoint(
      seq: a.seq,
      tsMs: a.tsMs,
      lat: a.lat,
      lng: a.lng,
      alt: a.alt,
      accuracy: 5,
      speed: 40,
    );
    final day = analyzeSkiSession(points: pts)!;
    final t = RunTrack.of(day, day.runs.single), i = k - t.run.startPointIndex;
    expect(t.run.maxSpeedMps, closeTo(_onSlope(16, 26), .1));
    expect(t.fastest, isNot(i));
    expect(t.speedMps[i], isNull);
  });

  test('B6: auch bei gleichmäßigem Tempo gibt es eine schnellste Stelle', () {
    // Der Weg über Grund ergibt hier etwas mehr als jede einzelne Messung.
    final day = analyzeSkiSession(points: [
      for (final (i, p) in skiDayPoints([
        const [Leg(60, 14, 15)],
      ]).indexed)
        RoutePoint(
          seq: i,
          tsMs: p.tsMs,
          lat: p.lat,
          lng: p.lng,
          alt: p.alt,
          accuracy: 5,
          speed: p.speed == 14 ? 13.8 : p.speed,
        ),
    ])!;
    final t = RunTrack.of(day, day.runs.single);
    // Feature 25 (M1): Höchsttempo folgt der gehaltenen Messung, nicht dem
    // Weg-Schnitt — schnellste Stelle und Run-Top-Speed stimmen überein.
    expect(t.run.maxSpeedMps, closeTo(_onSlope(13.8, 15), .05));
    expect(t.fastest, isNotNull);
    expect(t.speedMps[t.fastest!], closeTo(_onSlope(13.8, 15), .05));
  });

  test('A1: ohne gehaltenes Tempo bleiben ungehaltene Spitzen auch im Profil '
      'und bei fastest weg', () {
    // N1: 12 Punkte im 16-s-Abstand mit Plattform-Tempo 25 m/s (90 km/h) bzw.
    // einem isolierten 1-s-Sprung 38 m/s (136,8 km/h).
    final sparse = [
      for (var i = 0; i < 12; i++)
        RoutePoint(
          seq: i,
          tsMs: 1798790400000 + i * 16000,
          lat: 47.3 - (i * 160.0) / kMetersPerDegree,
          lng: 13.4,
          alt: 2000 - i * 30.0,
          accuracy: 5,
          speed: i == 5 ? 38.0 : 25.0,
        ),
    ];
    final day = analyzeSkiSession(points: sparse)!;
    expect(day.runs, hasLength(1));
    expect(day.runs.single.maxSpeedMps, isNull);
    expect(day.maxSpeedMps, isNull);
    for (final p in day.profile) {
      expect(p.speedMps, isNull);
    }
    final t = RunTrack.of(day, day.runs.single);
    expect(t.fastest, isNull);
    expect(t.speedMps, everyElement(isNull));
  });

  test('B6: Zeit je Tempobereich ergibt genau 100 Prozent', () {
    // 30 s mit 28,8, 30 s mit 57,6 und 30 s mit 43,2 km/h.
    final t = _track(_legs);
    final pct = percentOf(t.msIn([for (final k in [20, 35, 50]) k / 3.6]));
    expect(pct, hasLength(4));
    expect(pct.reduce((a, b) => a + b), 100);
    expect(pct[0], 0);
    for (final p in pct.skip(1)) {
      expect(p, closeTo(33, 2));
    }
  });

  test('B6: Stehen zählt als langsam, auch wenn das GPS nachhängt', () {
    final t = _track(const [Leg(40, 14, 15), Leg(18, 0, 0), Leg(22, 14, 15)]);
    expect(percentOf(t.msIn([20 / 3.6]))[0], closeTo(19 / 80 * 100, 3));
  });

  group('B7: Lücken-Regel', () {
    late List<RoutePoint> pts;
    late int t;
    late double x;
    late Set<int> holes;
    void fix(double v, [double off = 0]) => pts.add(RoutePoint(
          seq: pts.length,
          tsMs: t,
          lat: 47.3 - (x + off) / kMetersPerDegree,
          lng: 13.4,
          alt: 2000 - x * .25,
          accuracy: 5,
          speed: v,
        ));
    void go(int n, {double v = 12, int every = 1}) {
      for (var i = 0; i < n; i++) {
        t += every * 1000;
        x += v * every;
        fix(v);
      }
    }

    /// Beim Stehen lässt das GPS-Zittern nur selten einen Punkt durch.
    void stand(int n, int every) {
      for (var i = 0; i < n; i++) {
        t += every * 1000;
        fix(0, i.isEven ? 5.5 : 0);
      }
    }

    void hole(int sec) {
      t += sec * 1000;
      x += 12.0 * sec;
      holes.add(pts.length);
      fix(12);
    }

    void start() {
      pts = [];
      t = kDayStart;
      x = 0;
      holes = {};
      go(40);
    }

    void check(String reason) {
      go(60);
      final day = analyzeSkiSession(points: pts)!;
      expect({for (final (i, q) in day.profile.indexed) if (q.gap) i}, holes,
          reason: reason);
      // Ohne Lücke gerechnet, wäre der gleichmäßige Hang plötzlich steil.
      for (final r in day.runs) {
        expect(r.maxSlopeDeg ?? 0, lessThan(16), reason: reason);
      }
    }

    test('neben langem Stehen bleibt eine Lücke eine Lücke', () {
      for (final (n, every) in [(3, 10), (5, 5), (5, 8), (5, 10), (8, 10)]) {
        for (final sec in [15, 20, 30, 40]) {
          start();
          stand(n, every);
          hole(sec);
          check('$n Punkte alle $every s, dann $sec s Lücke');
          start();
          hole(sec);
          stand(n, every);
          check('$sec s Lücke, dann $n Punkte alle $every s');
        }
      }
    });

    test('zwei Lücken kurz nacheinander zwischen zwei Pausen', () {
      for (final between in [0, 1, 2, 4]) {
        for (final sec in [15, 25, 40]) {
          start();
          stand(6, 8);
          hole(sec);
          go(between);
          hole(sec);
          stand(6, 8);
          check('zweimal $sec s, dazwischen ${between + 1} Punkte');
          // Schieben auf der Ebene zählt wie Stehen: alle 5 m ein Punkt.
          start();
          go(8, v: 1.2, every: 5);
          hole(sec);
          go(between);
          hole(sec);
          go(8, v: 1.2, every: 5);
          check('zweimal $sec s beim Schieben, dazwischen ${between + 1} Punkte');
        }
      }
    });

    test('auch viele Lücken hintereinander gelten nicht als üblich', () {
      start();
      for (var i = 0; i < 10; i++) {
        hole(25);
      }
      check('zehnmal 25 s');
    });

    test('mit seltenem GPS bleibt die Linie auch rund um Pausen ganz', () {
      for (final every in [12, 30]) {
        pts = [];
        t = kDayStart;
        x = 0;
        holes = {};
        go(30, every: every);
        stand(8, every);
        go(3, every: every);
        stand(8, every);
        go(30, every: every);
        final day = analyzeSkiSession(points: pts)!;
        expect(day.profile.where((q) => q.gap), isEmpty, reason: '$every s');
      }
      // Auch langsame Schlepplifte bewegen sich.
      pts = [];
      t = kDayStart;
      x = 0;
      go(40, v: 2.4, every: 30);
      final day = analyzeSkiSession(points: pts)!;
      expect(day.profile.where((q) => q.gap), isEmpty);
    });
  });

  test('B4: die Fahrt aus dem Heft findet ihre Abfahrt über die Uhrzeit', () {
    final day = skiDay([_legs, _legs, _legs]);
    expect(day.runs, hasLength(3));
    for (final r in day.runs) {
      for (final ts in [r.startTsMs, r.startTsMs + 40000, r.endTsMs - 1000]) {
        expect(runForRide(day, ts, null)!.index, r.index);
      }
      // Die Piste kann etwas früher anfangen als die erkannte Abfahrt.
      expect(runForRide(day, r.startTsMs - 30000, null)!.index, r.index);
    }
    expect(runForRide(day, day.runs.first.startTsMs - 120000, null), isNull);
    expect(runForRide(day, day.runs.last.endTsMs + 1000, null), isNull);
  });

  test('B4: beginnt die Piste kurz vor einem Stopp, zählt der längere Teil',
      () {
    final day = skiDay([_legs, _legs]), a = day.runs.first, b = day.runs.last;
    final gap = b.startTsMs - a.endTsMs;
    expect(runForRide(day, a.endTsMs - 5000, gap + 60000)!.index, b.index);
    expect(runForRide(day, a.endTsMs - 60000, gap + 65000)!.index, a.index);
  });

  test('B4: nach langer Rast am Berg gehört die Fahrt zur nächsten Abfahrt',
      () {
    // Liegt der Pistenanfang an der Bergstation, kann die Uhrzeit im Heft noch
    // vor der Rast liegen, und die ist hier länger als die ganze Fahrt.
    final day = skiDay([_legs, _legs], topRestSec: 900);
    expect(day.runs, hasLength(2));
    for (final r in day.runs) {
      for (final ms in [null, 90000]) {
        expect(runForRide(day, r.startTsMs - 905000, ms)?.index, r.index);
        expect(runForRide(day, r.startTsMs - 400000, ms)?.index, r.index);
      }
    }
    // Liegt noch ein Lift dazwischen, ist es eine andere Fahrt.
    expect(runForRide(day, day.runs.first.endTsMs + 5000, null), isNull);
    expect(runForRide(day, day.runs.last.startTsMs - 1000000, null), isNull);
  });

  test('B7: an einer GPS-Lücke entsteht kein Steilstück', () {
    // Durchgehend 10°, mittendrin fehlen 25 s und 60 Höhenmeter.
    const ok = Leg(40, 14, 10), hole = Leg(25, 14, 10, blind: true);
    final t = _track(const [ok, hole, ok]);
    expect(t.gap.where((g) => g), hasLength(1));
    expect(t.run.maxSlopeDeg, closeTo(10, 1.5));
    for (final d in t.slopeDeg) {
      expect(d, inInclusiveRange(5, 11.5));
    }
    // Die Höhe hinter der Lücke gehört nur zu dem, was danach gemessen ist.
    final i = t.gap.indexOf(true);
    final drop = 14 * math.tan(10 * math.pi / 180);
    expect(t.altM[i - 1]! - t.altM[i]!, closeTo(26 * drop, 3 * drop));
  });

  test('B7: zwischen zwei GPS-Lücken bleibt das Gefälle offen', () {
    // Drei Punkte sind zu kurz für ein Gefälle.
    const ok = Leg(40, 14, 10), hole = Leg(20, 14, 10, blind: true);
    final t = _track(const [ok, hole, Leg(3, 8, 10), hole, ok]);
    final a = t.gap.indexOf(true), b = t.gap.lastIndexOf(true);
    expect(b - a, 3);
    expect(t.slopeDeg.sublist(a, b), everyElement(isNull));
    expect(t.slopeDeg[a - 1], isNotNull);
    expect(t.slopeDeg[b], isNotNull);
  });

  test('B7: kommt das GPS nur alle 12 Sekunden, ist das noch keine Lücke', () {
    final all = skiDayPoints(const [[Leg(240, 12, 12)], [Leg(240, 12, 12)]]);
    final few = <RoutePoint>[];
    for (final p in all) {
      if (few.isEmpty || p.tsMs - few.last.tsMs >= 12000) few.add(p);
    }
    final day = analyzeSkiSession(points: few)!;
    expect(day.runs, hasLength(2));
    for (final r in day.runs) {
      final t = RunTrack.of(day, r);
      expect(t.gap, everyElement(isFalse));
      expect(r.maxSlopeDeg, closeTo(12, 2));
    }
    // Ein echter Aussetzer fällt auch hier auf.
    final from = few.indexWhere((p) => p.tsMs > day.runs.last.startTsMs) + 5;
    final hole = analyzeSkiSession(
        points: [...few.take(from), ...few.skip(from + 4)])!;
    expect(RunTrack.of(hole, hole.runs.last).gap.where((g) => g), hasLength(1));
  });

  test('B7: ein Tag mit 22 000 Punkten ist sofort gerechnet', () {
    final long = [for (var i = 0; i < 40; i++) const Leg(20, 14, 15)];
    final day = skiDay([for (var i = 0; i < 10; i++) long]);
    expect(day.profile.length, greaterThan(20000));
    final w = Stopwatch()..start();
    for (final r in day.runs) {
      RunTrack.of(day, r);
    }
    expect(w.elapsedMilliseconds, lessThan(1000));
  });
}
