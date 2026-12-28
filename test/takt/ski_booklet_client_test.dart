// Feature 22 – Gebietssuche und Download (A1, A8). Kein echtes Netz.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/takt/ski/booklet/booklet_models.dart';
import 'package:openstrap_edge/takt/ski/booklet/osm_resort_client.dart';

import 'support/booklet_fixture.dart';

http.Response _json(Object o, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(o)), status,
    headers: {'content-type': 'application/json'});

Map<String, Object?> _hit(int id, String name, double lat, double lng,
        {double size = .02}) =>
    {
      'type': 'way',
      'id': id,
      'tags': {'landuse': 'winter_sports', 'name': name},
      'bounds': {
        'minlat': lat - size,
        'minlon': lng - size,
        'maxlat': lat + size,
        'maxlon': lng + size,
      },
    };

String _query(http.Request r) => r.bodyFields['data'] ?? '';

void main() {
  test('A1: Suche nach Name sortiert den genauen Treffer nach vorn', () async {
    final seen = <http.Request>[];
    final c = OsmResortClient(client: MockClient((r) async {
      seen.add(r);
      return _json({
        'elements': [
          _hit(2, 'Zauchensee-Flachauwinkl', 47.28, 13.44),
          _hit(1, 'Flachau', 47.33, 13.35),
        ],
      });
    }));
    final hits = await c.searchByName('  flachau ');
    expect(hits.map((h) => h.name), ['Flachau', 'Zauchensee-Flachauwinkl']);
    expect(seen, hasLength(1));
    expect(seen.single.headers['User-Agent'], isNotEmpty);
    expect(_query(seen.single), contains('"name"~"flachau",i'));
  });

  test('A1: Suchtext kann die Abfrage nicht verändern, Umlaute passen', () async {
    late String q;
    final c = OsmResortClient(client: MockClient((r) async {
      q = _query(r);
      return _json({
        'elements': [_hit(1, 'x', 47, 13)],
      });
    }));
    await c.searchByName(r'Öb"];out;(node\ St.-Johann');
    final name = RegExp(r'"name"~"([^"]*)",i').firstMatch(q)!.group(1)!;
    expect(name, isNot(contains(RegExp(r'[\\;\[\]"]'))));
    expect(RegExp(name, caseSensitive: false).hasMatch('Öb out node St. Johann'),
        isTrue);
    expect(await c.searchByName('a'), isEmpty, reason: 'zu kurz, keine Abfrage');
  });

  test('A1: unbekannter Gebietsname sucht rund um den Ort', () async {
    final hosts = <String>[];
    final c = OsmResortClient(client: MockClient((r) async {
      hosts.add(r.url.host);
      if (r.method == 'GET') {
        expect(r.url.queryParameters['q'], 'Kleinarl');
        return _json([
          {'lat': '47.2781', 'lon': '13.3187'},
        ]);
      }
      if (_query(r).contains('around:')) {
        return _json({
          'elements': [
            _hit(5, 'Weit weg', 47.40, 13.40),
            _hit(4, 'Shuttleberg', 47.28, 13.33),
          ],
        });
      }
      return _json({'elements': []});
    }));
    final hits = await c.searchByName('Kleinarl');
    expect(hits.map((h) => h.name), ['Shuttleberg', 'Weit weg']);
    expect(hosts, hasLength(3));
  });

  test('A8: Umkreissuche schickt nur eine gerundete Koordinate', () async {
    late String q;
    final c = OsmResortClient(client: MockClient((r) async {
      q = _query(r);
      return _json({
        'elements': [
          _hit(3, 'Ski amadé', 47.3, 13.4, size: .4),
          _hit(1, 'Flachau', 47.33, 13.35),
        ],
      });
    }));
    final hits = await c.near((lat: 47.334567, lng: 13.351234));
    expect(q, contains('47.33,13.35'));
    expect(q, isNot(contains('47.334')));
    expect(q, isNot(contains('13.351')));
    expect(hits.first.name, 'Flachau',
        reason: 'enthalten beide den Punkt, gewinnt das kleinere Gebiet');
    expect(hits.first.distanceM, 0);
  });

  test('A1: Download liefert Pisten und Lifte des Gebiets', () async {
    late String q;
    final c = OsmResortClient(client: MockClient((r) async {
      q = _query(r);
      return _json({
        'elements': [
          area(1, 'Testberg'),
          piste(11, [(0, 1000), (0, 0)], ref: '1', name: 'Süd'),
          way(21, [(9, 0), (9, 900)], {'aerialway': 'gondola', 'name': 'Bahn'}),
        ],
      });
    }));
    final r = await c.download(const ResortHit(
        id: 'way/1',
        name: 'Testberg',
        box: GeoBox(47.27, 13.36, 47.33, 13.44),
        isArea: true));
    expect(q, contains('way(1)'));
    expect(r.name, 'Testberg');
    expect(r.pistes.single.name, 'Süd');
    expect(r.lifts.single.name, 'Bahn');
  });

  group('A1: Netzfehler', () {
    Future<ResortLoadError> fail(MockClientHandler h) async {
      try {
        await OsmResortClient(client: MockClient(h), timeout: const Duration(milliseconds: 50))
            .near((lat: 47, lng: 13));
      } on ResortLoadException catch (e) {
        return e.error;
      }
      fail_();
    }

    test('A1: zweiter Server springt ein', () async {
      final hosts = <String>[];
      final c = OsmResortClient(client: MockClient((r) async {
        hosts.add(r.url.host);
        if (hosts.length == 1) return http.Response('busy', 429);
        return _json({
          'elements': [_hit(1, 'Flachau', 47.33, 13.35)],
        });
      }));
      expect(await c.near((lat: 47.3, lng: 13.3)), hasLength(1));
      expect(hosts.toSet(), hasLength(2));
    });

    test('A1: klare Gründe statt Absturz', () async {
      expect(await fail((_) async => throw const SocketException('weg')),
          ResortLoadError.offline);
      expect(await fail((_) async => http.Response('voll', 504)),
          ResortLoadError.busy);
      expect(await fail((_) async => http.Response('<html>', 200)),
          ResortLoadError.busy);
      expect(
          await fail((_) => Completer<http.Response>().future),
          ResortLoadError.offline);
    });

    test('A1: Gebiet ohne eine einzige Piste meldet das', () async {
      final c = OsmResortClient(
          client: MockClient((r) async => _json({
                'elements': [area(1, 'Rodelhügel')],
              })));
      expect(
        c.download(const ResortHit(
            id: 'way/1',
            name: 'Rodelhügel',
            box: GeoBox(47.27, 13.36, 47.33, 13.44),
            isArea: true)),
        throwsA(isA<ResortLoadException>()
            .having((e) => e.error, 'error', ResortLoadError.empty)),
      );
    });
  });
}

Never fail_() => throw TestFailure('kein Fehler gemeldet');
