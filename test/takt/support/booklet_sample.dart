// Feature 22: ein erfundenes Skigebiet mit Pisten aller Farben, Varianten und
// Liften, dazu Fahrten aus zwei Saisons. Für UI-Tests und Bildschirmfotos.
import 'dart:math' as math;

import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_store.dart';

import 'booklet_fixture.dart';

List<GeoPt> _wavy(double x0, double y0, double x1, double y1, double sway) => [
      for (var i = 0; i <= 24; i++)
        at(
          x0 + (x1 - x0) * i / 24 + math.sin(i / 24 * math.pi * 3) * sway,
          y0 + (y1 - y0) * i / 24,
        ),
    ];

ResortPiste samplePiste(String id, String ref, String name, PisteDifficulty d,
    double x0, double y0, double x1, double y1,
    {double sway = 90, bool timed = true}) {
  final l = _wavy(x0, y0, x1, y1, sway);
  return ResortPiste(
    id: id,
    ref: ref,
    name: name,
    difficulty: d,
    lengthM: lineLength(l),
    lines: [l],
    paths: const [
      [0],
    ],
    timedLine: timed ? l : null,
  );
}

ResortLift sampleLift(String id, String name, LiftKind k, double x0, double y0,
    double x1, double y1) {
  final l = [at(x0, y0), at(x1, y1)];
  return ResortLift(
      id: id, name: name, liftKind: k, lengthM: lineLength(l), lines: [l]);
}

SkiResort sampleResort() {
  const b = PisteDifficulty.blue,
      r = PisteDifficulty.red,
      s = PisteDifficulty.black;
  final pistes = [
    samplePiste('p1', '1', 'Hauptabfahrt', b, 0, 1800, -300, 0),
    samplePiste('p2', '2', 'Sonnenhang', b, 200, 1800, 900, 700),
    samplePiste('p2a', '2a', 'Verbindung Sonnenhang zur Mittelstation', b, 900,
        700, 300, 0, sway: 40, timed: false),
    samplePiste('p3', '3', 'Waldabfahrt', r, 1000, 2100, 1500, 500),
    samplePiste('p4', '4', '', r, 1500, 500, 900, 0, sway: 50),
    samplePiste('p5', '5', 'Rosskopf', r, -900, 2200, -1300, 300),
    samplePiste('p6', '6', 'Gipfelhang', r, 1000, 2100, 200, 1800, sway: 30),
    samplePiste('p7', '7', 'Direttissima', s, -900, 2200, -400, 700, sway: 40),
    samplePiste('p10', '10', 'Weltcup', s, 1000, 2100, 2100, 200, sway: 60),
    samplePiste('px', '', 'Skiroute Kar', PisteDifficulty.other, 1900, 2000,
        2300, 300,
        sway: 120, timed: false),
  ];
  final lifts = [
    sampleLift('l1', 'Achterjet', LiftKind.gondola, -350, 0, 100, 1800),
    sampleLift('l2', 'Sonnenbahn', LiftKind.chair, 300, 0, 1000, 2100),
    sampleLift('l3', 'Rosskopfbahn', LiftKind.chair, -1300, 300, -900, 2200),
    sampleLift('l4', '', LiftKind.drag, 850, 0, 1450, 500),
  ];
  return SkiResort(
    id: 'way/1',
    name: 'Musterberg',
    box: GeoBox.of([
      for (final i in <BookletItem>[...pistes, ...lifts])
        for (final l in i.lines) ...l,
    ])!,
    isArea: true,
    pistes: pistes,
    lifts: lifts,
    updatedMs: DateTime(2026, 12, 28).millisecondsSinceEpoch,
  );
}

BookletCheckin _c(String id, DateTime at, int run,
        {double? kmh, int? sec, BookletKind kind = BookletKind.piste}) =>
    BookletCheckin(
      kind: kind,
      itemId: id,
      sessionId: 's${at.year}${at.month}${at.day}',
      runIndex: run,
      tsMs: at.millisecondsSinceEpoch,
      maxSpeedMps: kmh == null ? null : kmh / 3.6,
      durationMs: sec == null ? null : sec * 1000,
    );

BookletData sampleData() => BookletData(
      sampleResort(),
      [
        _c('p1', DateTime(2026, 2, 3, 10), 1, kmh: 48, sec: 171),
        _c('p5', DateTime(2026, 2, 3, 11), 2, kmh: 66, sec: 118),
        _c('p1', DateTime(2026, 12, 26, 10, 5), 1, kmh: 52, sec: 158),
        _c('p1', DateTime(2026, 12, 26, 13, 40), 6, kmh: 61, sec: 131),
        _c('p1', DateTime(2026, 12, 27, 9, 30), 1, kmh: 58),
        _c('p2', DateTime(2026, 12, 26, 11), 2, kmh: 55, sec: 84),
        _c('p2a', DateTime(2026, 12, 26, 11, 3), 2, kmh: 41),
        _c('p3', DateTime(2026, 12, 27, 10), 2, kmh: 74, sec: 92),
        _c('p7', DateTime(2026, 12, 27, 11), 3, kmh: 81, sec: 77),
        _c('l1', DateTime(2026, 12, 26, 9, 50), 1, kind: BookletKind.lift),
        _c('l1', DateTime(2026, 12, 26, 13, 20), 2, kind: BookletKind.lift),
        _c('l2', DateTime(2026, 12, 27, 9, 45), 1, kind: BookletKind.lift),
      ],
      [
        BookletOverride(
          kind: BookletKind.piste,
          itemId: 'p4',
          season: const SkiSeason(2026),
          state: OverrideState.checked,
          updatedMs: DateTime(2026, 12, 27, 18).millisecondsSinceEpoch,
        ),
      ],
    );
