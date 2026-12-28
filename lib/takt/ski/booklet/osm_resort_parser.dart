// Feature 22 – OpenStreetMap-Antworten in ein Skigebiet übersetzen.
//
// Reine Funktionen ohne Netz. Die Antworten kommen von fremden Servern und
// werden deshalb durchgehend geprüft statt vorausgesetzt.

import 'dart:convert';
import 'dart:math' as math;

import 'booklet_models.dart';
import 'geo_line.dart';

/// Teilstücke gelten als verbunden, wenn sie so nah aneinander anschließen.
const double _kJoinM = 30;

/// Größte Lücke, über die eine Piste noch als dieselbe gilt.
const double _kSamePisteM = 250;

/// Kürzere Stücke sind meist nur ein Farbwechsel oder ein Kartenschnipsel.
const double _kScrapM = 150;

/// Messstrecke = 5 % bis 95 % der Linie, sie muss mindestens so lang sein.
const double kMinTimedM = 200;

const Map<String, LiftKind> _kLiftKinds = {
  'gondola': LiftKind.gondola,
  'cable_car': LiftKind.gondola,
  'mixed_lift': LiftKind.gondola,
  'chair_lift': LiftKind.chair,
  'drag_lift': LiftKind.drag,
  't-bar': LiftKind.drag,
  'j-bar': LiftKind.drag,
  'platter': LiftKind.drag,
  'rope_tow': LiftKind.drag,
  'magic_carpet': LiftKind.carpet,
};

/// Werte für die Abfrage, damit Abfrage und Auswertung zusammenpassen.
Iterable<String> get kLiftTagValues => _kLiftKinds.keys;

List<Map<Object?, Object?>> _elements(String body) {
  final Object? doc = jsonDecode(body);
  if (doc is! Map || doc['elements'] is! List) {
    throw const FormatException('Keine Kartendaten');
  }
  final remark = doc['remark'];
  if (remark is String && remark.contains('error')) {
    throw FormatException('Kartenserver: $remark');
  }
  return [for (final e in doc['elements'] as List) if (e is Map) e];
}

Map<Object?, Object?> _tags(Map<Object?, Object?> e) {
  final t = e['tags'];
  return t is Map ? t : const {};
}

String _text(Object? v, [int max = 80]) {
  if (v is! String) return '';
  final s = v.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length <= max ? s : s.substring(0, max).trimRight();
}

String _first(Object? v) => _text(v).split(';').first.trim();

List<GeoPt> _geometry(Object? raw) => [
      if (raw is List)
        for (final p in raw)
          if (p is Map && p['lat'] is num && p['lon'] is num)
            (
              lat: (p['lat'] as num).toDouble().clamp(-90.0, 90.0),
              lng: (p['lon'] as num).toDouble().clamp(-180.0, 180.0),
            ),
    ];

// ── Gebietssuche ───────────────────────────────────────────────────────────

/// Skigebiete aus einer Suchantwort. Dasselbe Gebiet ist oft zweimal
/// eingetragen (Fläche und Pistenliste); dann bleibt die Fläche.
List<ResortHit> parseResortHits(String body) {
  final all = <ResortHit>[];
  for (final e in _elements(body)) {
    final tags = _tags(e), b = e['bounds'], id = e['id'], type = e['type'];
    final name = _text(tags['name']);
    if (name.isEmpty || id is! int || b is! Map) continue;
    if (type != 'way' && type != 'relation') continue;
    final box = GeoBox.fromJson(
        [b['minlat'], b['minlon'], b['maxlat'], b['maxlon']]);
    if (box == null) continue;
    all.add(ResortHit(
      id: '$type/$id',
      name: name,
      box: box,
      isArea: tags['landuse'] == 'winter_sports',
    ));
  }
  final out = <ResortHit>[for (final h in all) if (h.isArea) h];
  for (final h in all) {
    if (h.isArea) continue;
    final twice = out.any((o) =>
        (_norm(o.name) == _norm(h.name) && o.box.overlaps(h.box)) ||
        o.box.iou(h.box) > 0.6);
    if (!twice) out.add(h);
  }
  return out;
}

// ── Gebiet mit Pisten und Liften ───────────────────────────────────────────

class _Way {
  _Way(this.id, this.line, this.tags);
  final int id;
  final List<GeoPt> line;
  final Map<Object?, Object?> tags;
  late MeterLine m;
  double get length => m.length;
}

SkiResort parseResort(
  String body, {
  required ResortHit hit,
  required int nowMs,
}) {
  final elements = _elements(body);
  final plane = MeterPlane(hit.box.center);

  // Umriss des Gebiets und Pistennamen aus übergeordneten Routen.
  final outline = <List<GeoPt>>[];
  final routeOf = <int, Map<Object?, Object?>>{};
  for (final e in elements) {
    if ('${e['type']}/${e['id']}' == hit.id) {
      if (e['geometry'] is List) outline.add(_geometry(e['geometry']));
      for (final m in (e['members'] is List ? e['members'] as List : const [])) {
        if (m is Map && m['geometry'] is List) {
          outline.add(_geometry(m['geometry']));
        }
      }
    } else if (e['type'] == 'relation' &&
        _isDownhill(_tags(e)) &&
        e['members'] is List) {
      for (final m in e['members'] as List) {
        if (m is Map && m['type'] == 'way' && m['ref'] is int) {
          routeOf.putIfAbsent(m['ref'] as int, () => _tags(e));
        }
      }
    }
  }
  outline.removeWhere((l) => l.length < 2);
  if (hit.isArea && outline.isEmpty) {
    throw const FormatException('Gebietsfläche fehlt');
  }

  final seen = <int>{};
  final pisteWays = <_Way>[], liftWays = <_Way>[];
  for (final e in elements) {
    final id = e['id'];
    if (e['type'] != 'way' || id is! int || '${e['type']}/$id' == hit.id) {
      continue;
    }
    final tags = _tags(e);
    final isPiste = _isDownhill(tags), lift = _liftKind(tags);
    if (!isPiste && lift == null) continue;
    final line = _geometry(e['geometry']);
    if (line.length < 2 || !seen.add(id)) continue;
    if (isPiste && _isArea(tags, line)) continue;
    if (hit.isArea && !_mostlyInside(line, outline)) continue;
    final w = _Way(id, line, tags)..m = MeterLine(line, plane);
    if (w.length <= 0) continue;
    (isPiste ? pisteWays : liftWays).add(w);
  }

  final pistes = _buildPistes(pisteWays, routeOf);
  final lifts = _buildLifts(liftWays);
  final box = GeoBox.of([
        for (final i in <BookletItem>[...pistes, ...lifts])
          for (final l in i.lines) ...l,
      ]) ??
      hit.box;
  return SkiResort(
    id: hit.id,
    name: hit.name,
    box: box,
    isArea: hit.isArea,
    pistes: pistes,
    lifts: lifts,
    updatedMs: nowMs,
  );
}

bool _isDownhill(Map<Object?, Object?> t) =>
    _text(t['piste:type']).split(';').any((v) => v.trim() == 'downhill');

LiftKind? _liftKind(Map<Object?, Object?> t) => t['railway'] == 'funicular'
    ? LiftKind.funicular
    : _kLiftKinds[t['aerialway']];

/// Flächen und geschlossene Umrisse sind keine Abfahrtslinien.
bool _isArea(Map<Object?, Object?> t, List<GeoPt> line) =>
    t['area'] == 'yes' ||
    (line.length > 3 && geoDist(line.first, line.last) < 1);

/// Mindestens die halbe Länge liegt innerhalb des Umrisses.
bool _mostlyInside(List<GeoPt> line, List<List<GeoPt>> outline) {
  var inside = 0, n = 0;
  for (var i = 1; i < line.length; i++) {
    final a = line[i - 1], b = line[i];
    final steps = math.max(1, (geoDist(a, b) / 25).ceil());
    for (var k = 0; k < steps; k++) {
      final f = (k + .5) / steps;
      n++;
      if (_inside((
        lat: a.lat + (b.lat - a.lat) * f,
        lng: a.lng + (b.lng - a.lng) * f,
      ), outline)) {
        inside++;
      }
    }
  }
  return inside * 2 >= n;
}

/// Strahlentest über alle Umrissstücke zusammen. Teilstücke einer
/// zusammengesetzten Fläche müssen dafür nicht erst verbunden werden.
bool _inside(GeoPt p, List<List<GeoPt>> outline) {
  var c = false;
  for (final ring in outline) {
    for (var i = 1; i < ring.length; i++) {
      final a = ring[i - 1], b = ring[i];
      if ((a.lat > p.lat) != (b.lat > p.lat) &&
          p.lng < (b.lng - a.lng) * (p.lat - a.lat) / (b.lat - a.lat) + a.lng) {
        c = !c;
      }
    }
  }
  return c;
}

PisteDifficulty _difficulty(String raw) => switch (raw) {
      'novice' || 'easy' => PisteDifficulty.blue,
      'intermediate' => PisteDifficulty.red,
      'advanced' || 'expert' => PisteDifficulty.black,
      _ => PisteDifficulty.other,
    };

/// Nur Buchstaben und Ziffern, klein – so bleiben Schreibvarianten gleich.
String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

class _Group {
  _Group(this.ref, this.difficulty, this.ways);
  final String ref;
  final PisteDifficulty difficulty;
  final Map<String, List<_Way>> ways; // Name → Teilstücke

  Iterable<_Way> get all => ways.values.expand((w) => w);

  /// Der Name, der auf der längsten Strecke steht.
  String get name {
    var best = '';
    var bestLen = -1.0;
    ways.forEach((n, w) {
      if (n.isEmpty) return;
      final len = w.fold<double>(0, (a, e) => a + e.length);
      if (len > bestLen) {
        best = n;
        bestLen = len;
      }
    });
    return best;
  }
}

List<ResortPiste> _buildPistes(
    List<_Way> ways, Map<int, Map<Object?, Object?>> routeOf) {
  final groups = <(String, String, PisteDifficulty), _Group>{};
  for (final w in ways) {
    final route = routeOf[w.id] ?? const {};
    String pick(String a, String b) => [
          _text(w.tags[a]),
          _text(w.tags[b]),
          _text(route[a]),
          _text(route[b]),
        ].firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final ref = _text(pick('piste:ref', 'ref'), 8);
    final name = pick('piste:name', 'name');
    if (ref.isEmpty && name.isEmpty) continue;
    final own = _first(w.tags['piste:difficulty']);
    final diff =
        _difficulty(own.isNotEmpty ? own : _first(route['piste:difficulty']));
    final g = groups.putIfAbsent(
        (_norm(ref), _norm(name), diff), () => _Group(ref, diff, {}));
    (g.ways[name] ??= []).add(w);
  }

  // Schreibvarianten derselben Piste zusammenlegen, wenn sie sich berühren.
  final merged = <_Group>[];
  for (final g in groups.values) {
    _Group? into;
    for (final m in merged) {
      if (_samePiste(m, g)) {
        into = m;
        break;
      }
    }
    if (into == null) {
      merged.add(g);
      continue;
    }
    final ways = {for (final e in into.ways.entries) e.key: [...e.value]};
    g.ways.forEach((n, w) => (ways[n] ??= []).addAll(w));
    merged[merged.indexOf(into)] =
        _Group(into.ref.isNotEmpty ? into.ref : g.ref, g.difficulty, ways);
  }

  final parts = <_Part>[
    for (final g in merged)
      for (final ways in _clusters(g.all.toList(), _kSamePisteM))
        _Part(g.ref, g.name, g.difficulty, ways),
  ]..sort((a, b) => a.length.compareTo(b.length));
  _absorbScraps(parts);
  final out = <ResortPiste>[
    for (final p in parts) _piste(p.ways, p.ref, p.name, p.difficulty),
  ];
  out.sort((a, b) {
    final na = _refNumber(a.ref), nb = _refNumber(b.ref);
    if (na != nb) return na.compareTo(nb);
    final r = a.ref.toLowerCase().compareTo(b.ref.toLowerCase());
    if (r != 0) return r;
    final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return n != 0 ? n : a.id.compareTo(b.id);
  });
  return out;
}

class _Part {
  _Part(this.ref, this.name, this.difficulty, this.ways);
  final String ref, name;
  final PisteDifficulty difficulty;
  final List<_Way> ways;
  double get length => ways.fold(0, (a, w) => a + w.length);
}

/// Schlägt Schnipsel (oft nur ein paar Meter in anderer Farbe) der längsten
/// angrenzenden Piste mit gleicher Nummer oder gleichem Namen zu. Sonst stünden
/// sie als eigene Pisten im Heft, die man nie abhaken kann. [parts] ist nach
/// Länge aufsteigend sortiert.
void _absorbScraps(List<_Part> parts) {
  for (var i = 0; i < parts.length; i++) {
    final s = parts[i];
    if (s.length >= _kScrapM) return;
    final rs = _norm(s.ref), ns = _norm(s.name);
    for (var j = parts.length - 1; j > i; j--) {
      final p = parts[j];
      final rp = _norm(p.ref), np = _norm(p.name);
      final same =
          (rs.isNotEmpty && rs == rp) || (ns.isNotEmpty && ns == np);
      if (!same) continue;
      if (!s.ways.any(
          (x) => p.ways.any((y) => x.m.endDistanceTo(y.m) < _kJoinM))) {
        continue;
      }
      p.ways.addAll(s.ways);
      parts.removeAt(i--);
      break;
    }
  }
}

int _refNumber(String ref) =>
    int.tryParse(RegExp(r'^\d{1,6}').stringMatch(ref) ?? '') ?? 1 << 30;

bool _samePiste(_Group a, _Group b) {
  if (a.difficulty != b.difficulty) return false;
  final ra = _norm(a.ref), rb = _norm(b.ref);
  final na = _norm(a.name), nb = _norm(b.name);
  final sameRef = ra.isNotEmpty &&
      ra == rb &&
      (na.isEmpty ||
          nb.isEmpty ||
          (math.min(na.length, nb.length) >= 8 && _editDistance(na, nb) <= 2));
  final sameName =
      na.isNotEmpty && na == nb && (ra.isEmpty || rb.isEmpty);
  if (!sameRef && !sameName) return false;
  return a.all.any((x) => b.all.any((y) => x.m.endDistanceTo(y.m) < _kJoinM));
}

int _editDistance(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 3;
  var prev = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final cur = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      cur.add([
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      ].reduce(math.min));
    }
    prev = cur;
  }
  return prev.last;
}

/// Teilt Teilstücke in Gruppen, die höchstens [gap] Meter auseinanderliegen.
List<List<_Way>> _clusters(List<_Way> ways, double gap) {
  final rest = [...ways];
  final out = <List<_Way>>[];
  while (rest.isNotEmpty) {
    final cluster = [rest.removeAt(0)];
    for (var i = 0; i < cluster.length; i++) {
      rest.removeWhere((w) {
        if (cluster[i].m.endDistanceTo(w.m) > gap) return false;
        cluster.add(w);
        return true;
      });
    }
    out.add(cluster);
  }
  return out;
}

ResortPiste _piste(
    List<_Way> ways, String ref, String name, PisteDifficulty difficulty) {
  ways.sort((a, b) => a.id.compareTo(b.id));
  final total = ways.fold<double>(0, (a, w) => a + w.length);
  double len(List<int> p) => p.fold(0, (a, i) => a + ways[i].length);

  final paths = _paths(ways, strict: false);
  final main = len(paths.first);
  final strict = _paths(ways, strict: true).first;
  final timed = len(strict) >= main * 0.8 && len(strict) * 0.9 >= kMinTimedM
      ? simplify([for (final i in strict) ...ways[i].line], 4)
      : null;
  return ResortPiste(
    // Die kleinste Kartennummer bleibt bei Korrekturen in der Karte erhalten,
    // so hängen Handkorrekturen auch nach einem Update an der richtigen Piste.
    id: 'p${ways.first.id}',
    ref: ref,
    name: name,
    difficulty: difficulty,
    lengthM: total,
    lines: [for (final w in ways) simplify(w.line, 4)],
    paths: [
      for (final p in paths.take(12))
        if (len(p) >= main * 0.75) p,
    ],
    timedLine: timed,
  );
}

/// Alle Wege, die man auf einer Piste am Stück hinunterfahren kann, der
/// längste zuerst. [strict]: nur echte Anschlüsse. Sonst dürfen Lücken in der
/// Karte dazwischenliegen, solange es in Fahrtrichtung weitergeht.
List<List<int>> _paths(List<_Way> ways, {required bool strict}) {
  final n = ways.length;
  bool follows(int i, int j) {
    final a = ways[i].m, b = ways[j].m;
    final dx = b.xs.first - a.xs.last, dy = b.ys.first - a.ys.last;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d < _kJoinM) return true;
    if (strict || d > _kSamePisteM) return false;
    double along(MeterLine l, bool end) {
      final s = end ? l.xs.length - 2 : 0;
      final hx = l.xs[s + 1] - l.xs[s], hy = l.ys[s + 1] - l.ys[s];
      final h = math.sqrt(hx * hx + hy * hy);
      return h == 0 ? 0 : (hx * dx + hy * dy) / (h * d);
    }

    return along(a, true) > .5 && along(b, false) > .5;
  }

  final next = [
    for (var i = 0; i < n; i++)
      [for (var j = 0; j < n; j++) if (i != j && follows(i, j)) j],
  ];
  final hasPrev = {for (final l in next) ...l};
  final out = <List<int>>[];
  var budget = 4000;
  void walk(List<int> path) {
    if (budget-- <= 0) return;
    var end = true;
    for (final j in next[path.last]) {
      if (path.contains(j)) continue;
      end = false;
      walk([...path, j]);
    }
    if (end) out.add(path);
  }

  for (var i = 0; i < n; i++) {
    if (!hasPrev.contains(i)) walk([i]);
  }
  // Reiner Rundkurs oder Suche abgebrochen: jedes Stück für sich.
  final used = {for (final p in out) ...p};
  for (var i = 0; i < n; i++) {
    if (!used.contains(i)) out.add([i]);
  }
  double len(List<int> p) => p.fold(0, (a, i) => a + ways[i].length);
  out.sort((a, b) => len(b).compareTo(len(a)));
  final kept = <List<int>>[];
  for (final p in out) {
    if (!kept.any((k) => k.toSet().containsAll(p))) kept.add(p);
  }
  return kept;
}

List<ResortLift> _buildLifts(List<_Way> ways) {
  final groups = <(String, LiftKind), List<_Way>>{};
  for (final w in ways) {
    final name = _text(w.tags['name']);
    if (name.isEmpty) continue;
    (groups[(_norm(name), _liftKind(w.tags)!)] ??= []).add(w);
  }
  final out = <ResortLift>[];
  groups.forEach((key, all) {
    for (final part in _clusters(all, _kSamePisteM)) {
      part.sort((a, b) => a.id.compareTo(b.id));
      out.add(ResortLift(
        id: 'l${part.first.id}',
        name: _text(part.first.tags['name']),
        liftKind: key.$2,
        lengthM: part.fold(0, (a, w) => a + w.length),
        lines: [for (final w in part) simplify(w.line, 4)],
      ));
    }
  });
  out.sort((a, b) {
    final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return n != 0 ? n : a.id.compareTo(b.id);
  });
  return out;
}
