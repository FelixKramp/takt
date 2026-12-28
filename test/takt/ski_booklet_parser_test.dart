// Feature 22 – Kartendaten aufbereiten (A1, A2, A9).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/osm_resort_parser.dart';

import 'support/booklet_fixture.dart';

String _doc(List<Map<String, Object?>> elements) =>
    jsonEncode({'elements': elements});

SkiResort _resort(List<Map<String, Object?>> elements) => parseResort(
      _doc([area(1, 'Testberg'), ...elements]),
      hit: const ResortHit(
          id: 'way/1',
          name: 'Testberg',
          box: GeoBox(47.27, 13.36, 47.33, 13.44),
          isArea: true),
      nowMs: 5,
    );

void main() {
  test('A2: Teilstücke gleicher Nummer, Name und Farbe werden eine Piste', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 500)], ref: '2', name: 'Rosskopf'),
      piste(12, [(0, 500), (0, 0)], ref: '2', name: 'Rosskopf'),
      piste(13, [(0, 0), (0, -400)],
          ref: '2', name: 'Rosskopf', difficulty: 'intermediate'),
    ]);
    expect(r.pistes, hasLength(2));
    final blue = r.pistes.firstWhere((p) => p.difficulty == PisteDifficulty.blue);
    expect(blue.lengthM, closeTo(1000, 5));
    expect(blue.id, 'p11');
    expect(blue.paths.first, [0, 1]);
  });

  test('A2: Unbenannte Stücke und Flächen fallen raus', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 500)]),
      piste(12, [(0, 500), (0, 0)], name: 'Fläche', extra: {'area': 'yes'}),
      piste(13, [(0, 0), (100, 0), (100, 100), (0, 0)], name: 'Umriss'),
      piste(14, [(50, 1000), (50, 0)], ref: '7'),
    ]);
    expect(r.pistes.map((p) => p.ref), ['7']);
  });

  test('A2: Tippfehler im Namen und fehlender Name bei gleicher Nummer', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 500)], ref: '5', name: 'Weltcup-Abfahrt oben'),
      piste(12, [(0, 500), (0, 200)], ref: '5', name: 'Weltcup-Abfhart oben'),
      piste(13, [(0, 200), (0, 0)], ref: '5'),
      // Andere Nummer bleibt eigenständig, auch wenn der Name fast gleich ist.
      piste(14, [(0, 0), (0, -300)], ref: '6', name: 'Weltcup-Abfahrt oben'),
    ]);
    expect(r.pistes.map((p) => p.ref), ['5', '6']);
    expect(r.pistes.first.name, 'Weltcup-Abfahrt oben');
    expect(r.pistes.first.lengthM, closeTo(1000, 5));
  });

  test('A2: gleiche Nummer weit auseinander sind zwei Pisten', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 0)], ref: '1'),
      piste(12, [(2000, 1000), (2000, 0)], ref: '1'),
    ]);
    expect(r.pistes, hasLength(2));
    expect(r.pistes.map((p) => p.id).toSet(), {'p11', 'p12'});
  });

  test('A2: kurze Schnipsel gehen in der angrenzenden Piste auf', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 100)], ref: '26', name: 'Sonntagskogel'),
      piste(12, [(0, 100), (0, 60)],
          ref: '26', name: 'Sonntagskogel', difficulty: 'intermediate'),
      // Eigener Name, eigene Piste, auch wenn sie kurz ist.
      piste(13, [(0, 60), (0, 0)], name: 'Übungshang'),
    ]);
    expect(r.pistes.map((p) => (p.id, p.name)),
        [('p11', 'Sonntagskogel'), ('p13', 'Übungshang')]);
    expect(r.pistes.first.lengthM, closeTo(940, 5));
    expect(r.pistes.first.difficulty, PisteDifficulty.blue);
  });

  test('A2: Schnipsel mit gleichem Namen, aber alter Nummer gehört dazu', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 100)], ref: '31', name: 'Hirschkogel'),
      piste(12, [(0, 100), (0, 70)], ref: '51', name: 'Hirschkogel'),
      // Lang genug für eine eigene Piste: bleibt trotz gleichem Namen.
      piste(13, [(0, 70), (0, -400)], ref: '52', name: 'Hirschkogel'),
    ]);
    expect(r.pistes.map((p) => p.ref), ['31', '52']);
  });

  test('A2: Nummer und Name aus der übergeordneten Route', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 0)], difficulty: null),
      {
        'type': 'relation',
        'id': 900,
        'tags': {
          'type': 'route',
          'route': 'piste',
          'piste:type': 'downhill',
          'ref': '36',
          'name': 'Talabfahrt',
          'piste:difficulty': 'easy;intermediate',
        },
        'members': [
          {'type': 'way', 'ref': 11, 'role': ''},
        ],
      },
    ]);
    expect(r.pistes.single.ref, '36');
    expect(r.pistes.single.name, 'Talabfahrt');
    expect(r.pistes.single.difficulty, PisteDifficulty.blue);
  });

  test('A2: Farben, Skirouten und Sortierung nach Nummer, dann Name', () {
    final r = _resort([
      piste(31, [(0, 900), (0, 0)], ref: '10', difficulty: 'advanced'),
      piste(32, [(100, 900), (100, 0)], ref: '2', difficulty: 'intermediate'),
      piste(33, [(200, 900), (200, 0)], ref: '2a', difficulty: 'novice'),
      piste(34, [(300, 900), (300, 0)], name: 'Zirbe', difficulty: 'freeride'),
      piste(35, [(400, 900), (400, 0)], name: 'Alm', difficulty: 'expert'),
    ]);
    expect(r.pistes.map((p) => p.ref.isEmpty ? p.name : p.ref),
        ['2', '2a', '10', 'Alm', 'Zirbe']);
    expect(r.pistes.map((p) => p.difficulty), [
      PisteDifficulty.red,
      PisteDifficulty.blue,
      PisteDifficulty.black,
      PisteDifficulty.black,
      PisteDifficulty.other,
    ]);
  });

  test('A2: Lifte nach Name und Typ, unbenannte fallen raus', () {
    final r = _resort([
      way(21, [(0, 0), (0, 1000)], {'aerialway': 'gondola', 'name': 'Kieserl'}),
      way(22, [(0, 1000), (0, 1500)],
          {'aerialway': 'gondola', 'name': 'Kieserl'}),
      way(23, [(50, 0), (50, 900)],
          {'aerialway': 'chair_lift', 'name': 'Achterjet'}),
      way(24, [(90, 0), (90, 200)], {'aerialway': 'platter'}),
      way(25, [(99, 0), (99, 200)], {'aerialway': 'platter', 'name': 'Zwerg'}),
      way(26, [(150, 0), (150, 90)],
          {'aerialway': 'magic_carpet', 'name': 'Band'}),
      way(27, [(190, 0), (190, 900)],
          {'railway': 'funicular', 'name': 'Standbahn'}),
    ]);
    expect(r.lifts.map((l) => (l.name, l.liftKind)), [
      ('Achterjet', LiftKind.chair),
      ('Band', LiftKind.carpet),
      ('Kieserl', LiftKind.gondola),
      ('Standbahn', LiftKind.funicular),
      ('Zwerg', LiftKind.drag),
    ]);
    expect(r.lifts[2].lengthM, closeTo(1500, 5));
  });

  test('A1: Pisten außerhalb der Gebietsfläche gehören nicht dazu', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 0)], ref: '1'),
      piste(12, [(5000, 1000), (5000, 0)], ref: '2'),
      // Läuft zum größeren Teil im Gebiet ins Tal hinaus.
      piste(13, [(2000, 0), (2900, 0), (3400, 0)], ref: '3'),
    ]);
    expect(r.pistes.map((p) => p.ref), ['1', '3']);
  });

  test('A9: Messstrecke nur bei durchgehender Linie von oben nach unten', () {
    final whole = _resort([
      piste(11, [(0, 1000), (0, 500)], ref: '1'),
      piste(12, [(0, 490), (0, 0)], ref: '1'),
    ]).pistes.single;
    expect(whole.timedLine, isNotNull);
    expect(lineLength(whole.timedLine!), closeTo(1000, 8));

    // Lücke von 100 m in der Karte: keine 80 % am Stück.
    final gap = _resort([
      piste(11, [(0, 1000), (0, 550)], ref: '1'),
      piste(12, [(0, 450), (0, 0)], ref: '1'),
    ]).pistes.single;
    expect(gap.timedLine, isNull);
    expect(gap.paths.first, [0, 1], reason: 'für den Haken zählt beides');

    // Varianten machen den Hauptweg nicht kürzer: Gestoppt wird auf ihm.
    final fork = _resort([
      piste(11, [(0, 1000), (0, 0)], ref: '1'),
      piste(12, [(0, 1000), (200, 500), (0, 0)], ref: '1'),
    ]).pistes.single;
    expect(fork.paths, hasLength(2));
    expect(fork.lengthM, closeTo(2077, 8));
    expect(lineLength(fork.timedLine!), closeTo(1077, 8));

    // Unter 200 m Messstrecke wird nicht gestoppt.
    final short = _resort([
      piste(11, [(0, 215), (0, 0)], ref: '1'),
    ]).pistes.single;
    expect(short.timedLine, isNull);
  });

  test('A1: Suchtreffer ohne Doppelte, benannte Flächen zuerst', () {
    Map<String, Object?> hit(String type, int id, Map<String, String> tags,
            double s, double w, double n, double e) =>
        {
          'type': type,
          'id': id,
          'tags': tags,
          'bounds': {'minlat': s, 'minlon': w, 'maxlat': n, 'maxlon': e},
        };
    final hits = parseResortHits(_doc([
      hit('relation', 9, {'site': 'piste', 'name': 'Obertauern'}, 47.23, 13.52,
          47.27, 13.58),
      hit('way', 8, {'landuse': 'winter_sports', 'name': 'Obertauern'}, 47.23,
          13.52, 47.27, 13.58),
      hit('relation', 7, {'site': 'piste', 'name': 'Bergbahnen Werfenweng'},
          47.449, 13.255, 47.478, 13.310),
      hit('way', 6, {'landuse': 'winter_sports', 'name': 'Werfenweng'}, 47.447,
          13.253, 47.480, 13.313),
      hit('way', 5, {'landuse': 'winter_sports'}, 47, 13, 47.1, 13.1),
    ]));
    expect(hits.map((h) => (h.id, h.name, h.isArea)), [
      ('way/8', 'Obertauern', true),
      ('way/6', 'Werfenweng', true),
    ]);
  });

  test('A1: kaputte oder fremde Antworten ergeben einen klaren Fehler', () {
    for (final bad in ['', '<html>', '[]', '{"elements": 3}']) {
      expect(() => parseResortHits(bad), throwsFormatException, reason: bad);
    }
    expect(
      parseResortHits(_doc([
        {'type': 'way', 'id': 'x', 'tags': 7},
        {'type': 'way', 'id': 3, 'tags': {'name': 'Ohne Rahmen'}},
      ])),
      isEmpty,
    );
  });

  test('A1: Gebiet übersteht Speichern und Laden', () {
    final r = _resort([
      piste(11, [(0, 1000), (0, 500)], ref: '1', name: 'Süd'),
      piste(12, [(0, 500), (0, 0)], ref: '1', name: 'Süd'),
      way(21, [(0, 0), (0, 1000)], {'aerialway': 'gondola', 'name': 'Kieserl'}),
    ]);
    final back = SkiResort.decode(
      id: r.id,
      name: r.name,
      boxJson: jsonEncode(r.box.toJson()),
      payloadJson: r.encodePayload(),
      updatedMs: r.updatedMs,
    )!;
    expect(back.pistes.single.name, 'Süd');
    expect(back.pistes.single.paths, r.pistes.single.paths);
    expect(lineLength(back.pistes.single.timedLine!), closeTo(1000, 5));
    expect(back.lifts.single.liftKind, LiftKind.gondola);
    expect(back.isArea, isTrue);
  });
}
