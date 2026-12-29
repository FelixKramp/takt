// Feature 22 – Skigebiete bei OpenStreetMap suchen und laden (A1, A8).
//
// Läuft nur, wenn der Nutzer sucht, lädt oder aktualisiert. Raus geht der
// Suchbegriff, eine auf etwa 1 km gerundete Koordinate oder die Kennung eines
// Gebiets. GPS-Spuren gehen nie raus.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'booklet_models.dart';
import 'off_main.dart';
import 'osm_resort_parser.dart';

const _kOverpass = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];
const _kNominatim = 'https://nominatim.openstreetmap.org/search';

/// Die Kartenserver verlangen eine erkennbare App-Kennung. Nur der App-Name,
/// kein Link auf eine Person: Hier geht eine grobe Ortsangabe mit raus.
const kSkiUserAgent = String.fromEnvironment(
  'OSM_USER_AGENT',
  defaultValue: 'Takt/1.0 (Android; ski booklet)',
);

/// Umkreis für „in der Nähe".
const int kNearbyRadiusM = 15000;

/// Mehr schickt kein echtes Skigebiet; schützt den Speicher.
const int _kMaxBytes = 24 * 1024 * 1024;

enum ResortLoadError {
  /// Keine Verbindung oder Zeitüberschreitung.
  offline,

  /// Kartenserver überlastet oder Antwort unbrauchbar.
  busy,

  /// Das Gebiet hat keine eingezeichneten Pisten.
  empty,
}

class ResortLoadException implements Exception {
  const ResortLoadException(this.error);
  final ResortLoadError error;

  @override
  String toString() => 'ResortLoadException(${error.name})';
}

class OsmResortClient {
  OsmResortClient({
    http.Client? client,
    @visibleForTesting Duration? timeout,
  })  : _client = client ?? http.Client(),
        _searchTimeout = timeout ?? const Duration(seconds: 25),
        _loadTimeout = timeout ?? const Duration(seconds: 60);

  final http.Client _client;
  final Duration _searchTimeout, _loadTimeout;

  void close() => _client.close();

  /// Gebiete, deren Name [text] enthält. Findet sich keins, wird rund um den
  /// gleichnamigen Ort gesucht.
  Future<List<ResortHit>> searchByName(String text) async {
    final pattern = _namePattern(text);
    if (pattern == null) return const [];
    final hits = await _overpass(
      '[out:json][timeout:20];('
      'way["landuse"="winter_sports"]["name"~"$pattern",i];'
      'relation["landuse"="winter_sports"]["name"~"$pattern",i];'
      'relation["site"="piste"]["name"~"$pattern",i];'
      ');out tags bb 40;',
      _searchTimeout,
      parseResortHits,
    );
    if (hits.isEmpty) {
      final place = await _place(text.trim());
      return place == null ? const [] : near(place);
    }
    final want = _plain(text);
    int rank(ResortHit h) {
      final n = _plain(h.name);
      return n == want ? 0 : (n.startsWith(want) ? 1 : 2);
    }

    return hits
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.name.compareTo(b.name);
      });
  }

  /// Gebiete rund um [p]. Enthält ein Gebiet den Punkt, steht es oben, das
  /// kleinste zuerst.
  Future<List<ResortHit>> near(GeoPt p) async {
    final at = '${p.lat.toStringAsFixed(2)},${p.lng.toStringAsFixed(2)}';
    final hits = await _overpass(
      '[out:json][timeout:20];('
      'way["landuse"="winter_sports"]["name"](around:$kNearbyRadiusM,$at);'
      'relation["landuse"="winter_sports"]["name"](around:$kNearbyRadiusM,$at);'
      'relation["site"="piste"]["name"](around:$kNearbyRadiusM,$at);'
      ');out tags bb 60;',
      _searchTimeout,
      parseResortHits,
    );
    return [for (final h in hits) h.withDistance(p)]
      ..sort((a, b) {
        final d = a.distanceM!.compareTo(b.distanceM!);
        return d != 0 ? d : a.box.area.compareTo(b.box.area);
      });
  }

  /// Lädt Pisten und Lifte von [hit].
  Future<SkiResort> download(ResortHit hit) async {
    final m = RegExp(r'^(way|relation)/(\d+)$').firstMatch(hit.id);
    if (m == null) throw const ResortLoadException(ResortLoadError.empty);
    final type = m.group(1)!, id = m.group(2)!;
    final now = DateTime.now().millisecondsSinceEpoch;
    final resort = await _overpass(
      hit.isArea ? _areaQuery(type, id, hit.box) : _siteQuery(id),
      _loadTimeout,
      (body) => offMain(() => parseResort(body, hit: hit, nowMs: now)),
    );
    if (resort.pistes.isEmpty) {
      throw const ResortLoadException(ResortLoadError.empty);
    }
    return resort;
  }

  static const _downhill = '["piste:type"~"(^|;)downhill(\$|;)"]';
  static final _lift = '["aerialway"~"^(${kLiftTagValues.join('|')})\$"]';

  static String _areaQuery(String type, String id, GeoBox box) {
    final b = box.grow(300);
    final bb = '(${[
      b.minLat,
      b.minLng,
      b.maxLat,
      b.maxLng,
    ].map((v) => v.toStringAsFixed(4)).join(',')})';
    return '[out:json][timeout:50];'
        '$type($id);out geom;'
        '(way$_downhill$bb;way$_lift$bb;way["railway"="funicular"]$bb;);'
        'out tags geom;'
        'relation["type"="route"]$_downhill$bb;out body;';
  }

  static String _siteQuery(String id) => '[out:json][timeout:50];'
      'relation($id)->.s;'
      '(way(r.s)$_downhill;way(r.s)$_lift;way(r.s)["railway"="funicular"];);'
      'out tags geom;'
      'relation(bw)["type"="route"]$_downhill;out body;';

  /// Ort oder Adresse → Koordinate.
  Future<GeoPt?> _place(String text) async {
    final uri = Uri.parse(_kNominatim).replace(queryParameters: {
      'q': text,
      'format': 'jsonv2',
      'limit': '1',
    });
    return _guard(() async {
      final Object? doc =
          jsonDecode(await _send(http.Request('GET', uri), _searchTimeout));
      if (doc is! List) throw const FormatException('Keine Ortsliste');
      if (doc.isEmpty || doc.first is! Map) return null;
      final lat = double.tryParse('${(doc.first as Map)['lat']}');
      final lng = double.tryParse('${(doc.first as Map)['lon']}');
      if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
        return null;
      }
      return (lat: lat, lng: lng);
    });
  }

  /// Fragt die Server der Reihe nach, bis einer brauchbar antwortet.
  Future<T> _overpass<T>(
    String query,
    Duration timeout,
    FutureOr<T> Function(String body) parse,
  ) async {
    ResortLoadException? first;
    for (final url in _kOverpass) {
      try {
        return await _guard(() async => parse(await _send(
            http.Request('POST', Uri.parse(url))..bodyFields = {'data': query},
            timeout)));
      } on ResortLoadException catch (e) {
        // Antwortet auch nur ein Server, liegt es nicht am Internet.
        if (first == null || e.error == ResortLoadError.busy) first = e;
      }
    }
    throw first!;
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ResortLoadException {
      rethrow;
    } on FormatException {
      throw const ResortLoadException(ResortLoadError.busy);
    } on TimeoutException {
      throw const ResortLoadException(ResortLoadError.offline);
    } on IOException {
      throw const ResortLoadException(ResortLoadError.offline);
    } on http.ClientException {
      throw const ResortLoadException(ResortLoadError.offline);
    }
  }

  Future<String> _send(http.Request req, Duration timeout) {
    req.headers['User-Agent'] = kSkiUserAgent;
    Future<String> run() async {
      final res = await _client.send(req);
      if (res.statusCode != 200) {
        throw const ResortLoadException(ResortLoadError.busy);
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in res.stream) {
        bytes.add(chunk);
        if (bytes.length > _kMaxBytes) {
          throw const FormatException('Antwort zu groß');
        }
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    }

    return run().timeout(timeout);
  }
}

/// Suchmuster ohne Sonderzeichen, damit der Text die Abfrage nicht verändern
/// kann. Umlaute passen auf ihre Schreibweise mit und ohne Akzent.
String? _namePattern(String text) {
  final out = StringBuffer();
  var gap = false, count = 0;
  for (final r in text.trim().runes) {
    if (count >= 60) break;
    final c = String.fromCharCode(r);
    final plain = RegExp(r'^[A-Za-z0-9]$').hasMatch(c);
    if (!plain && r < 0xC0) {
      gap = true;
      continue;
    }
    if (gap && count > 0) out.write('.{0,3}');
    gap = false;
    out.write(plain ? c : '.{1,3}');
    count++;
  }
  return count < 3 ? null : out.toString();
}

String _plain(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[\s\-–_/.,]+'), ' ').trim();
