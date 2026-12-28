// Feature 22 – Datenmodelle für das Pisten-Sammelheft.
//
// Reine Werttypen ohne UI, Datenbank oder Netz: Skigebiet mit Pisten und
// Liften (Kartendaten), Treffer aus dem GPS-Abgleich, Handkorrekturen und der
// daraus berechnete Fortschritt für eine Skisaison oder alle Zeiten.

import 'dart:convert';
import 'dart:math' as math;

/// Ein Kartenpunkt (WGS84).
typedef GeoPt = ({double lat, double lng});

/// Umrechnung Grad → Meter für kleine Ausschnitte (ein Skigebiet).
const double kMetersPerDegree = 111320.0;

double geoDist(GeoPt a, GeoPt b) {
  final k = math.cos((a.lat + b.lat) / 2 * math.pi / 180);
  final dy = (a.lat - b.lat) * kMetersPerDegree;
  final dx = (a.lng - b.lng) * kMetersPerDegree * k;
  return math.sqrt(dx * dx + dy * dy);
}

double lineLength(List<GeoPt> line) {
  var sum = 0.0;
  for (var i = 1; i < line.length; i++) {
    sum += geoDist(line[i - 1], line[i]);
  }
  return sum;
}

class GeoBox {
  const GeoBox(this.minLat, this.minLng, this.maxLat, this.maxLng);

  final double minLat, minLng, maxLat, maxLng;

  static GeoBox? of(Iterable<GeoPt> pts) {
    double? a, b, c, d;
    for (final p in pts) {
      a = a == null ? p.lat : math.min(a, p.lat);
      b = b == null ? p.lng : math.min(b, p.lng);
      c = c == null ? p.lat : math.max(c, p.lat);
      d = d == null ? p.lng : math.max(d, p.lng);
    }
    return a == null ? null : GeoBox(a, b!, c!, d!);
  }

  GeoPt get center => (lat: (minLat + maxLat) / 2, lng: (minLng + maxLng) / 2);

  bool contains(GeoPt p) =>
      p.lat >= minLat && p.lat <= maxLat && p.lng >= minLng && p.lng <= maxLng;

  bool overlaps(GeoBox o) =>
      o.minLat <= maxLat &&
      o.maxLat >= minLat &&
      o.minLng <= maxLng &&
      o.maxLng >= minLng;

  GeoBox grow(double meters) {
    final dLat = meters / kMetersPerDegree;
    final k = math.cos(center.lat * math.pi / 180).abs().clamp(0.05, 1.0);
    final dLng = dLat / k;
    return GeoBox(minLat - dLat, minLng - dLng, maxLat + dLat, maxLng + dLng);
  }

  /// Fläche in Quadratgrad, nur zum Vergleichen.
  double get area => math.max(0, maxLat - minLat) * math.max(0, maxLng - minLng);

  /// Anteil der Schnittfläche an der Vereinigung (0–1).
  double iou(GeoBox o) {
    final h = math.min(maxLat, o.maxLat) - math.max(minLat, o.minLat);
    final w = math.min(maxLng, o.maxLng) - math.max(minLng, o.minLng);
    if (h <= 0 || w <= 0) return 0;
    final cut = h * w;
    final all = area + o.area - cut;
    return all <= 0 ? 0 : cut / all;
  }

  /// Entfernung in Metern, 0 wenn [p] im Kasten liegt.
  double distanceTo(GeoPt p) => geoDist(
        p,
        (
          lat: p.lat.clamp(minLat, maxLat).toDouble(),
          lng: p.lng.clamp(minLng, maxLng).toDouble(),
        ),
      );

  List<double> toJson() => [minLat, minLng, maxLat, maxLng];

  static GeoBox? fromJson(Object? raw) {
    if (raw is! List || raw.length != 4 || raw.any((e) => e is! num)) {
      return null;
    }
    final v = [for (final e in raw) (e as num).toDouble()];
    return GeoBox(v[0], v[1], v[2], v[3]);
  }
}

/// Pistenfarbe. `other` sind Skirouten und Pisten ohne eingetragene Farbe.
enum PisteDifficulty { blue, red, black, other }

enum LiftKind { gondola, chair, drag, carpet, funicular }

/// Was im Heft abgehakt wird.
enum BookletKind { piste, lift }

/// Gemeinsame Sicht auf Piste und Lift.
abstract class BookletItem {
  String get id;
  BookletKind get kind;
  String get name;
  double get lengthM;
  List<List<GeoPt>> get lines;
}

class ResortPiste implements BookletItem {
  const ResortPiste({
    required this.id,
    required this.ref,
    required this.name,
    required this.difficulty,
    required this.lengthM,
    required this.lines,
    required this.paths,
    this.timedLine,
  });

  @override
  final String id;

  /// Pistennummer, leer wenn keine eingetragen ist.
  final String ref;

  /// Name, leer wenn die Piste nur eine Nummer hat.
  @override
  final String name;
  final PisteDifficulty difficulty;

  /// Summe aller Teilstücke.
  @override
  final double lengthM;

  /// Teilstücke für Karte und Abgleich, jeweils bergab gezeichnet.
  @override
  final List<List<GeoPt>> lines;

  /// Durchgehende Wege von oben nach unten als Folge von Indizes in [lines],
  /// der längste zuerst. Hat eine Piste Varianten, gibt es mehrere.
  final List<List<int>> paths;

  /// Messstrecke für die Bestzeit (A9), `null` = keine Zeitmessung möglich.
  final List<GeoPt>? timedLine;

  @override
  BookletKind get kind => BookletKind.piste;

  Map<String, Object?> toJson() => {
        'id': id,
        if (ref.isNotEmpty) 'ref': ref,
        if (name.isNotEmpty) 'name': name,
        'd': difficulty.name,
        'len': lengthM.round(),
        'lines': [for (final l in lines) _packLine(l)],
        'paths': paths,
        if (timedLine != null) 'timed': _packLine(timedLine!),
      };

  static ResortPiste? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], lines = _unpackLines(raw['lines']);
    if (id is! String || lines.isEmpty) return null;
    final paths = <List<int>>[
      for (final p in (raw['paths'] as List? ?? const []))
        if (p is List)
          [
            for (final i in p)
              if (i is int && i >= 0 && i < lines.length) i,
          ],
    ]..removeWhere((p) => p.isEmpty);
    return ResortPiste(
      id: id,
      ref: raw['ref'] as String? ?? '',
      name: raw['name'] as String? ?? '',
      difficulty: PisteDifficulty.values.asNameMap()[raw['d']] ??
          PisteDifficulty.other,
      lengthM: (raw['len'] as num?)?.toDouble() ?? 0,
      lines: lines,
      paths: paths,
      timedLine: _unpackLine(raw['timed']),
    );
  }
}

class ResortLift implements BookletItem {
  const ResortLift({
    required this.id,
    required this.name,
    required this.liftKind,
    required this.lengthM,
    required this.lines,
  });

  @override
  final String id;
  @override
  final String name;
  final LiftKind liftKind;
  @override
  final double lengthM;
  @override
  final List<List<GeoPt>> lines;

  @override
  BookletKind get kind => BookletKind.lift;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'k': liftKind.name,
        'len': lengthM.round(),
        'lines': [for (final l in lines) _packLine(l)],
      };

  static ResortLift? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], lines = _unpackLines(raw['lines']);
    if (id is! String || lines.isEmpty) return null;
    return ResortLift(
      id: id,
      name: raw['name'] as String? ?? '',
      liftKind: LiftKind.values.asNameMap()[raw['k']] ?? LiftKind.chair,
      lengthM: (raw['len'] as num?)?.toDouble() ?? 0,
      lines: lines,
    );
  }
}

/// Ein Treffer der Gebietssuche, noch ohne Pisten.
class ResortHit {
  const ResortHit({
    required this.id,
    required this.name,
    required this.box,
    required this.isArea,
    this.distanceM,
  });

  /// `way/123` oder `relation/456`.
  final String id;
  final String name;
  final GeoBox box;

  /// `true`: eingezeichnete Fläche, `false`: Liste von Pisten und Liften.
  final bool isArea;
  final double? distanceM;

  ResortHit withDistance(GeoPt from) => ResortHit(
        id: id,
        name: name,
        box: box,
        isArea: isArea,
        distanceM: box.distanceTo(from),
      );
}

/// Ein komplett geladenes Skigebiet.
class SkiResort {
  const SkiResort({
    required this.id,
    required this.name,
    required this.box,
    required this.isArea,
    required this.pistes,
    required this.lifts,
    required this.updatedMs,
  });

  final String id;
  final String name;
  final GeoBox box;
  final bool isArea;
  final List<ResortPiste> pistes;
  final List<ResortLift> lifts;
  final int updatedMs;

  ResortHit get hit => ResortHit(id: id, name: name, box: box, isArea: isArea);

  String encodePayload() => jsonEncode({
        'v': 1,
        'area': isArea,
        'pistes': [for (final p in pistes) p.toJson()],
        'lifts': [for (final l in lifts) l.toJson()],
      });

  static SkiResort? decode({
    required String id,
    required String name,
    required String boxJson,
    required String payloadJson,
    required int updatedMs,
  }) {
    try {
      final box = GeoBox.fromJson(jsonDecode(boxJson));
      final m = jsonDecode(payloadJson);
      if (box == null || m is! Map) return null;
      return SkiResort(
        id: id,
        name: name,
        box: box,
        isArea: m['area'] == true,
        pistes: [
          for (final e in (m['pistes'] as List? ?? const []))
            ?ResortPiste.fromJson(e),
        ],
        lifts: [
          for (final e in (m['lifts'] as List? ?? const []))
            ?ResortLift.fromJson(e),
        ],
        updatedMs: updatedMs,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Skisaison vom 1. Oktober bis 30. September (A5).
class SkiSeason implements Comparable<SkiSeason> {
  const SkiSeason(this.startYear);

  factory SkiSeason.of(DateTime t) =>
      SkiSeason(t.month >= 10 ? t.year : t.year - 1);

  factory SkiSeason.ofMs(int ms) =>
      SkiSeason.of(DateTime.fromMillisecondsSinceEpoch(ms));

  static SkiSeason? parse(String? raw) {
    final m = RegExp(r'^(\d{4})/\d{2}$').firstMatch(raw ?? '');
    return m == null ? null : SkiSeason(int.parse(m.group(1)!));
  }

  final int startYear;

  /// `2026/27` – zugleich Schlüssel in der Datenbank.
  String get label =>
      '$startYear/${((startYear + 1) % 100).toString().padLeft(2, '0')}';

  @override
  int compareTo(SkiSeason o) => startYear.compareTo(o.startYear);

  @override
  bool operator ==(Object other) =>
      other is SkiSeason && other.startYear == startYear;

  @override
  int get hashCode => startYear.hashCode;
}

/// Eine per GPS erkannte Fahrt auf einer Piste oder mit einem Lift.
class BookletCheckin {
  const BookletCheckin({
    required this.kind,
    required this.itemId,
    required this.sessionId,
    required this.runIndex,
    required this.tsMs,
    this.maxSpeedMps,
    this.durationMs,
  });

  final BookletKind kind;
  final String itemId;
  final String sessionId;
  final int runIndex;
  final int tsMs;
  final double? maxSpeedMps;

  /// Zeit von Start- bis Ziellinie, nur bei kompletter Fahrt (A9).
  final int? durationMs;

  /// So wird die Zeit angezeigt und verglichen: auf ganze Sekunden.
  int? get durationSec =>
      durationMs == null ? null : (durationMs! / 1000).round();

  SkiSeason get season => SkiSeason.ofMs(tsMs);
}

/// [dismissed] blendet erkannte Fahrten aus, [removed] ist nur ein Merker:
/// Hier stand ein Handhaken, der über „Alle Zeiten" entfernt wurde.
enum OverrideState { checked, dismissed, removed }

/// Handkorrektur für eine Piste oder einen Lift in einer Saison (A4).
class BookletOverride {
  const BookletOverride({
    required this.kind,
    required this.itemId,
    required this.season,
    required this.state,
    required this.updatedMs,
  });

  final BookletKind kind;
  final String itemId;
  final SkiSeason season;
  final OverrideState state;
  final int updatedMs;
}

/// Stand einer Piste oder eines Lifts im gewählten Zeitraum.
class ItemProgress {
  const ItemProgress({
    required this.rides,
    required this.hiddenRides,
    required this.manual,
    this.manualMs,
  });

  static const none =
      ItemProgress(rides: [], hiddenRides: 0, manual: false);

  /// Sichtbare Fahrten, neueste zuerst.
  final List<BookletCheckin> rides;

  /// Vom Nutzer ausgeblendete Fahrten.
  final int hiddenRides;
  final bool manual;
  final int? manualMs;

  bool get done => manual || rides.isNotEmpty;

  int? get lastMs => rides.isNotEmpty ? rides.first.tsMs : manualMs;

  double? get bestSpeedMps {
    double? best;
    for (final r in rides) {
      final v = r.maxSpeedMps;
      if (v != null && (best == null || v > best)) best = v;
    }
    return best;
  }

  /// Gestoppte Fahrten, neueste zuerst.
  List<BookletCheckin> get timed =>
      [for (final r in rides) if (r.durationMs != null) r];

  /// Schnellste Fahrt; bei Gleichstand die frühere.
  BookletCheckin? get best {
    BookletCheckin? out;
    for (final r in timed.reversed) {
      if (out == null || r.durationSec! < out.durationSec!) out = r;
    }
    return out;
  }
}

class CountOf {
  const CountOf(this.done, this.total);
  final int done, total;
  double get fraction => total == 0 ? 0 : done / total;
}

/// Fortschritt eines Skigebiets für eine Saison (`null` = alle Zeiten).
class ResortProgress {
  ResortProgress._(this.resort, this.season, this._items);

  final SkiResort resort;
  final SkiSeason? season;
  final Map<(BookletKind, String), ItemProgress> _items;

  ItemProgress of(BookletItem i) => _items[(i.kind, i.id)] ?? ItemProgress.none;

  CountOf _count(Iterable<BookletItem> items) {
    var done = 0, total = 0;
    for (final i in items) {
      total++;
      if (of(i).done) done++;
    }
    return CountOf(done, total);
  }

  late final CountOf pistes = _count(resort.pistes);
  late final CountOf lifts = _count(resort.lifts);
  late final Map<PisteDifficulty, CountOf> byDifficulty = {
    for (final d in PisteDifficulty.values)
      d: _count(resort.pistes.where((p) => p.difficulty == d)),
  };

  static ResortProgress build({
    required SkiResort resort,
    required List<BookletCheckin> checkins,
    required List<BookletOverride> overrides,
    SkiSeason? season,
  }) {
    final ov = <(BookletKind, String, SkiSeason), BookletOverride>{
      for (final o in overrides) (o.kind, o.itemId, o.season): o,
    };
    final rides = <(BookletKind, String), List<BookletCheckin>>{};
    final hidden = <(BookletKind, String), int>{};
    for (final c in checkins) {
      if (season != null && c.season != season) continue;
      final key = (c.kind, c.itemId);
      if (isDismissed(c, ov[(c.kind, c.itemId, c.season)])) {
        hidden[key] = (hidden[key] ?? 0) + 1;
      } else {
        (rides[key] ??= []).add(c);
      }
    }
    final manual = <(BookletKind, String), int>{};
    for (final o in overrides) {
      if (o.state != OverrideState.checked) continue;
      if (season != null && o.season != season) continue;
      final key = (o.kind, o.itemId);
      manual[key] = math.max(manual[key] ?? 0, o.updatedMs);
    }
    final out = <(BookletKind, String), ItemProgress>{};
    for (final key in {...rides.keys, ...hidden.keys, ...manual.keys}) {
      final list = [...?rides[key]]
        ..sort((a, b) => b.tsMs.compareTo(a.tsMs));
      out[key] = ItemProgress(
        rides: List.unmodifiable(list),
        hiddenRides: hidden[key] ?? 0,
        manual: manual.containsKey(key),
        manualMs: manual[key],
      );
    }
    return ResortProgress._(resort, season, out);
  }
}

/// Eine Fahrt ist ausgeblendet, wenn der Nutzer den Haken **nach** ihr
/// entfernt hat. Fährt er die Piste später wirklich, zählt die neue Fahrt.
bool isDismissed(BookletCheckin c, BookletOverride? o) =>
    o != null &&
    o.state == OverrideState.dismissed &&
    c.tsMs <= o.updatedMs;

/// Was ein einzelner Skitag zum Heft beigetragen hat (A7).
class SessionEntry {
  const SessionEntry({
    required this.item,
    required this.rides,
    required this.isNew,
    this.newBest,
  });

  final BookletItem item;
  final List<BookletCheckin> rides;

  /// In dieser Saison an diesem Tag zum ersten Mal abgehakt.
  final bool isNew;

  /// Neue Bestzeit von diesem Tag, ab der zweiten gestoppten Fahrt (A9).
  final BookletCheckin? newBest;
}

List<SessionEntry> sessionEntries({
  required SkiResort resort,
  required String sessionId,
  required List<BookletCheckin> checkins,
  required List<BookletOverride> overrides,
}) {
  final ov = <(BookletKind, String, SkiSeason), BookletOverride>{
    for (final o in overrides) (o.kind, o.itemId, o.season): o,
  };
  final byItem = <(BookletKind, String), List<BookletCheckin>>{};
  for (final c in checkins) {
    if (isDismissed(c, ov[(c.kind, c.itemId, c.season)])) continue;
    (byItem[(c.kind, c.itemId)] ??= []).add(c);
  }
  final out = <SessionEntry>[];
  for (final item in <BookletItem>[...resort.pistes, ...resort.lifts]) {
    final all = byItem[(item.kind, item.id)];
    if (all == null) continue;
    all.sort((a, b) => a.tsMs.compareTo(b.tsMs));
    final own = [for (final c in all) if (c.sessionId == sessionId) c];
    if (own.isEmpty) continue;
    final season = own.first.season;
    final manual = ov[(item.kind, item.id, season)];
    final seenBefore = all.any((c) =>
            c.sessionId != sessionId &&
            c.season == season &&
            c.tsMs < own.first.tsMs) ||
        (manual != null &&
            manual.state == OverrideState.checked &&
            manual.updatedMs < own.first.tsMs);
    int? best;
    BookletCheckin? newBest;
    for (final c in all) {
      final sec = c.durationSec;
      if (sec == null) continue;
      if (best != null && sec < best && c.sessionId == sessionId) newBest = c;
      if (best == null || sec < best) best = sec;
      if (c.tsMs > own.last.tsMs) break;
    }
    out.add(SessionEntry(
      item: item,
      rides: own,
      isNew: !seenBefore,
      newBest: newBest,
    ));
  }
  return out;
}

// ── kompakte Geometrie: Ganzzahlen in 1e-5 Grad (~1 m), Differenzen ───────

List<int> _packLine(List<GeoPt> line) {
  final out = <int>[];
  var la = 0, ln = 0;
  for (final p in line) {
    final a = (p.lat * 1e5).round(), n = (p.lng * 1e5).round();
    out
      ..add(a - la)
      ..add(n - ln);
    la = a;
    ln = n;
  }
  return out;
}

List<GeoPt>? _unpackLine(Object? raw) {
  if (raw is! List || raw.length < 4 || raw.length.isOdd) return null;
  final out = <GeoPt>[];
  var la = 0, ln = 0;
  for (var i = 0; i < raw.length; i += 2) {
    final a = raw[i], n = raw[i + 1];
    if (a is! int || n is! int) return null;
    la += a;
    ln += n;
    out.add((lat: la / 1e5, lng: ln / 1e5));
  }
  return out;
}

List<List<GeoPt>> _unpackLines(Object? raw) =>
    [if (raw is List) for (final l in raw) ?_unpackLine(l)];
