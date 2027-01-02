// Feature 25, A6 – Eine GPX-Datei lesen. Rein und ohne Datenbank.
//
// Bewusst kein XML-Paket: Gebraucht werden nur die Spurpunkte mit Ort, Zeit,
// Höhe, Tempo und Genauigkeit. Es wird nichts nachgeladen und nichts
// ausgeführt, eine Datei von außen kann also höchstens unlesbar sein.

import 'dart:async';
import 'dart:convert';

import '../../../gps/route_math.dart' show haversineMeters;
import '../../../gps/route_models.dart';
import '../../../gps/route_tracker.dart';
import '../ski_analyzer.dart';
import '../ski_models.dart';

/// Größer ist keine Aufzeichnung eines Tages (Slopes: rund 2 MB).
const int kMaxGpxBytes = 40 * 1024 * 1024;

enum GpxProblem {
  /// Keine GPX-Datei oder mittendrin abgeschnitten.
  broken,

  /// Eine GPX-Datei, aber ohne aufgezeichneten Weg (z. B. eine geplante Tour).
  noTrack,

  /// Wegpunkte ohne Uhrzeit: Tempo und Dauer wären erfunden.
  noTime,

  /// Ein Weg, in dem keine Abfahrt steckt.
  noRun,

  tooBig,
}

class GpxException implements Exception {
  const GpxException(this.problem);
  final GpxProblem problem;
  @override
  String toString() => 'GpxException(${problem.name})';
}

/// Ein lesbarer Skitag aus einer Datei.
class GpxDay {
  const GpxDay({
    required this.app,
    required this.points,
    required this.runs,
    required this.lifts,
  });

  /// Womit aufgezeichnet wurde, `null` wenn die Datei es nicht sagt.
  final String? app;
  final List<RoutePoint> points;
  final int runs, lifts;

  int get startMs => points.first.tsMs;
  int get endMs => points.last.tsMs;
}

double? _num(String? s) {
  final v = s == null ? null : double.tryParse(s.trim());
  return v == null || !v.isFinite ? null : v;
}

final _attrs = <String, RegExp>{};
String? _attr(String attrs, String name) {
  final m = (_attrs[name] ??=
          RegExp('(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')'))
      .firstMatch(attrs);
  return m?.group(1) ?? m?.group(2);
}

final _tags = <String, RegExp>{};
String? _tag(String body, String name) =>
    (_tags[name] ??= RegExp('<(?:\\w+:)?$name(?:\\s[^<>]*)?>([^<]*)<'))
        .firstMatch(body)
        ?.group(1);

String _withoutComments(String s) {
  final out = StringBuffer();
  var at = 0;
  while (true) {
    final from = s.indexOf('<!--', at);
    final to = from < 0 ? -1 : s.indexOf('-->', from);
    if (to < 0) return (out..write(s.substring(at))).toString();
    out.write(s.substring(at, from));
    at = to + 3;
  }
}

/// Liest [bytes] und rechnet den Skitag. Wirft [GpxException].
GpxDay readGpxDay(List<int> bytes) {
  if (bytes.length > kMaxGpxBytes) throw const GpxException(GpxProblem.tooBig);
  final text = _withoutComments(utf8.decode(bytes, allowMalformed: true));
  final root = RegExp(r'<(?:\w+:)?gpx\b([^<>]*)>').firstMatch(text);
  if (root == null || !RegExp(r'</(?:\w+:)?gpx\s*>').hasMatch(text)) {
    throw const GpxException(GpxProblem.broken);
  }

  final samples = <GpsSample>[];
  // An den Punkten zerlegt statt als Ganzes gesucht: So bleibt auch eine
  // kaputte Datei mit lauter offenen Punkten schnell durchgelesen.
  final parts = text.split(RegExp(r'<(?:\w+:)?trkpt(?=[\s>/])'));
  for (final part in parts.skip(1)) {
    final head = part.indexOf('>');
    if (head < 0) continue;
    final attrs = part.substring(0, head);
    final close = part.indexOf(RegExp(r'</(?:\w+:)?trkpt\s*>'), head);
    final body = attrs.endsWith('/') || close < 0
        ? ''
        : part.substring(head + 1, close);
    final lat = _num(_attr(attrs, 'lat'));
    final lng = _num(_attr(attrs, 'lon'));
    final time = DateTime.tryParse((_tag(body, 'time') ?? '').trim());
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
      continue;
    }
    if (time == null) continue;
    final speed = _num(_tag(body, 'speed'));
    samples.add(GpsSample(
      lat: lat,
      lng: lng,
      alt: _num(_tag(body, 'ele')),
      accuracy: _num(_tag(body, 'accuracy_horizontal')),
      speed: speed == null || speed < 0 || speed > kSkiMaxPlausibleSpeedMps
          ? null
          : speed,
      tsMs: time.millisecondsSinceEpoch,
    ));
  }
  if (parts.length < 2) throw const GpxException(GpxProblem.noTrack);
  if (samples.length < 2) throw const GpxException(GpxProblem.noTime);
  samples.sort((a, b) => a.tsMs.compareTo(b.tsMs));

  var points = _asRecorded(samples);
  if (_speedHasSlope(points)) {
    final tilt = skiTiltsOf(points);
    points = [
      for (var i = 0; i < points.length; i++)
        _withSpeed(points[i],
            points[i].speed == null ? null : points[i].speed! / tilt[i]),
    ];
  }
  final ski = analyzeSkiSession(points: points);
  if (ski == null || ski.runs.isEmpty) {
    throw const GpxException(GpxProblem.noRun);
  }
  final app = _attr(root.group(1)!, 'creator')
      ?.replaceAll(RegExp(r'[^\w .&+-]', unicode: true), '')
      .trim();
  return GpxDay(
    app: app == null || app.isEmpty
        ? null
        : app.substring(0, app.length > 24 ? 24 : app.length),
    points: points,
    runs: ski.runs.length,
    lifts: ski.liftCount,
  );
}

/// Siebt die Punkte genau wie eine eigene Aufnahme: ungenaue, doppelte und
/// gesprungene fallen weg. Derselbe Tag zählt so in Takt und aus der Datei
/// gleich.
List<RoutePoint> _asRecorded(List<GpsSample> samples) {
  final out = <RoutePoint>[];
  final gps = StreamController<GpsSample>(sync: true);
  final tracker = RouteTracker(
    sink: (_) async {},
    maxSpeedMps: kSkiMaxPlausibleSpeedMps,
    rawSpeed: true,
    onPoint: out.add,
    pathEmitEvery: const Duration(days: 1),
  )..start(gps.stream);
  samples.forEach(gps.add);
  tracker.dispose();
  unawaited(gps.close());
  return out;
}

/// Slopes schreibt das Tempo je nach Ausgabe waagerecht oder schon mit dem
/// Hang verrechnet, und die Datei sagt nicht welches. Im Lift verrät es sich:
/// Dort geht es schnurgerade und steil bergauf, also muss das Tempo zum Weg auf
/// der Karte passen oder zum Weg am Hang. Reicht das nicht für ein Urteil, gilt
/// das Tempo als waagerecht, so wie es GPS liefert.
bool _speedHasSlope(List<RoutePoint> pts) {
  const reach = 4;
  final flat = <double>[], slope = <double>[];
  for (var i = reach; i < pts.length - reach; i++) {
    final a = pts[i - reach], b = pts[i + reach];
    if (b.tsMs - a.tsMs > 20000 || a.alt == null || b.alt == null) continue;
    var dist = 0.0, byGps = 0.0;
    var ok = true;
    for (var k = i - reach; k < i + reach; k++) {
      final p = pts[k], q = pts[k + 1];
      if (p.speed == null || q.speed == null) {
        ok = false;
        break;
      }
      dist += haversineMeters(p.lat, p.lng, q.lat, q.lng);
      byGps += (p.speed! + q.speed!) / 2 * (q.tsMs - p.tsMs) / 1000;
    }
    if (!ok || dist < 20 || byGps < 20) continue;
    if (haversineMeters(a.lat, a.lng, b.lat, b.lng) < .98 * dist) continue;
    final grade = (b.alt! - a.alt!) / dist;
    if (grade < .15 || grade > .8) continue;
    flat.add((byGps / dist - 1).abs());
    slope.add((byGps / dist / skiTilt(grade) - 1).abs());
  }
  if (flat.length < 30) return false;
  double median(List<double> v) => (v..sort())[v.length ~/ 2];
  return median(slope) < median(flat);
}

RoutePoint _withSpeed(RoutePoint p, double? v) => RoutePoint(
      seq: p.seq,
      tsMs: p.tsMs,
      lat: p.lat,
      lng: p.lng,
      alt: p.alt,
      accuracy: p.accuracy,
      speed: v,
    );
