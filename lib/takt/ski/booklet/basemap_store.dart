// Feature 23 – Kartenbild eines Skigebiets laden, behalten, löschen (B1, B2).
//
// Einzige Stelle, die beim Kartenanbieter anfragt, und nur nach einem Tipp auf
// „Karte laden". Gefragt wird nach dem festen Ausschnitt des Skigebiets, nie
// nach der Spur. Alle Ansichten zeichnen danach nur noch lokale Dateien.
//
// Quelle: basemap.at, Verwaltungskarte Österreich, CC-BY 4.0. Die Nennung
// steht auf jeder Karte (`BasemapCredit`).
//
// Die Kacheln liegen als Dateien im App-Ordner, je Gebiet ein Ordner. Eine
// leere Datei heißt: Dort hat der Anbieter keine Karte (hinter der Grenze).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../sync/reset_gate.dart';
import 'basemap_tiles.dart';
import 'booklet_models.dart';
import 'osm_resort_client.dart' show kSkiUserAgent;

enum BasemapError {
  /// Keine Verbindung oder Zeitüberschreitung.
  offline,

  /// Anbieter überlastet oder Antwort unbrauchbar.
  busy,

  /// Lässt sich nicht speichern, meist ist das Handy voll.
  storage,
}

/// Stand des Kartenbilds für ein Gebiet.
class BasemapStatus {
  const BasemapStatus({
    required this.done,
    required this.total,
    required this.bytes,
    required this.missingBytes,
    this.running = false,
    this.error,
  });

  /// Kacheln: vorhanden und insgesamt.
  final int done, total;

  /// Platz auf dem Handy.
  final int bytes;

  /// Geschätzte Größe dessen, was noch fehlt.
  final int missingBytes;
  final bool running;
  final BasemapError? error;

  bool get complete => total > 0 && done >= total;
}

class _Stop implements Exception {
  const _Stop(this.error);
  final BasemapError error;
}

class _Job {
  bool stopped = false;
  http.Client? client;
  final done = Completer<void>();

  void stop() {
    stopped = true;
    client?.close();
  }
}

class BasemapStore extends ChangeNotifier {
  BasemapStore({
    Future<Directory> Function()? root,
    http.Client Function()? client,
    Duration? retryDelay,
    Duration? timeout,
  })  : _root = root ?? _appFolder,
        _client = client ?? http.Client.new,
        _retryDelay = retryDelay ?? const Duration(seconds: 1),
        _timeout = timeout ?? const Duration(seconds: 25);

  /// In Tests ersetzt.
  static BasemapStore instance = BasemapStore();

  static Future<Directory> _appFolder() async => Directory(
      '${(await getApplicationSupportDirectory()).path}/takt_basemap');

  /// Mehr als zwei Anfragen zugleich wären unhöflich.
  static const _parallel = 2;
  static const _maxBytes = 2 * 1024 * 1024;

  final Future<Directory> Function() _root;
  final http.Client Function() _client;
  final Duration _retryDelay, _timeout;

  /// Ordner je Gebiet → vorhandene Kacheln mit Größe in Byte.
  final _have = <String, Map<TileId, int>>{};
  final _jobs = <String, _Job>{};
  final _errors = <String, BasemapError>{};
  final _plans = <(String, int), List<TileId>>{};
  Directory? _dir;
  Future<void>? _ready;

  static String _folder(String resortId) =>
      resortId.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');

  static String _file(TileId t) => '${t.z}_${t.x}_${t.y}.jpg';

  // ── Lesen ────────────────────────────────────────────────────────────────

  /// Schaut einmal nach, was schon auf dem Handy liegt.
  Future<void> ready() => _ready ??= _scan();

  Future<void> _scan() async {
    try {
      final dir = _dir = await _root();
      if (!await dir.exists()) return;
      final name = RegExp(r'^(\d+)_(\d+)_(\d+)\.jpg$');
      await for (final f in dir.list(recursive: true)) {
        if (f is! File) continue;
        final parts = f.uri.pathSegments;
        final m = name.firstMatch(parts.last);
        if (m == null) {
          // Rest eines Absturzes mitten im Schreiben.
          if (parts.last.endsWith('.part')) await f.delete();
          continue;
        }
        final t = (
          z: int.parse(m.group(1)!),
          x: int.parse(m.group(2)!),
          y: int.parse(m.group(3)!),
        );
        (_have[parts[parts.length - 2]] ??= {})[t] = await f.length();
      }
    } catch (_) {
      // Ohne Ordner gibt es keine Karte, das Heft geht trotzdem.
    }
    notifyListeners();
  }

  List<TileId> _plan(SkiResort r) =>
      _plans[(r.id, r.updatedMs)] ??= basemapPlan(r);

  /// `null` heißt: Für dieses Gebiet gibt es kein Kartenbild.
  BasemapStatus? statusOf(SkiResort r) {
    final plan = _plan(r);
    if (plan.isEmpty) return null;
    final have = _have[_folder(r.id)] ?? const <TileId, int>{};
    final missing = [for (final t in plan) if (!have.containsKey(t)) t];
    return BasemapStatus(
      done: plan.length - missing.length,
      total: plan.length,
      bytes: have.values.fold(0, (a, b) => a + b),
      missingBytes: basemapBytes(missing),
      running: _jobs.containsKey(r.id),
      error: _errors[r.id],
    );
  }

  /// Liegt [box] ganz auf geladener Karte, egal aus welchem Gebiet?
  bool covers(GeoBox box) {
    var any = false;
    for (final t in tilesIn(box, kBasemapMinZoom)) {
      final sizes = [for (final f in _have.values) ?f[t]];
      if (sizes.isEmpty) return false;
      if (sizes.any((n) => n > 0)) any = true;
    }
    return any;
  }

  /// Datei der Kachel, `null` wenn sie fehlt oder leer ist.
  String? pathOf(TileId t) {
    for (final MapEntry(:key, :value) in _have.entries) {
      if ((value[t] ?? 0) > 0) return '${_dir!.path}/$key/${_file(t)}';
    }
    return null;
  }

  // ── Laden ────────────────────────────────────────────────────────────────

  /// Holt, was für [r] noch fehlt. Läuft weiter, wenn der Screen zugeht.
  Future<void> download(SkiResort r) async {
    final running = _jobs[r.id];
    if (running != null) return running.done.future;
    final job = _jobs[r.id] = _Job();
    _errors.remove(r.id);
    notifyListeners();
    try {
      await ready();
      await _run(r, job);
    } on _Stop catch (e) {
      if (!job.stopped) _errors[r.id] = e.error;
    } finally {
      job.stop();
      _jobs.remove(r.id);
      job.done.complete();
      notifyListeners();
    }
  }

  Future<void> _run(SkiResort r, _Job job) async {
    final gate = ResetGate.generation;
    final folder = _folder(r.id), have = _have[folder] ??= {};
    final missing = [for (final t in _plan(r)) if (!have.containsKey(t)) t];
    if (missing.isEmpty || job.stopped) return;
    final client = job.client = _client();
    final Directory dir;
    try {
      dir = Directory('${(_dir ??= await _root()).path}/$folder');
      await dir.create(recursive: true);
    } on Exception {
      throw const _Stop(BasemapError.storage);
    }
    final next = missing.iterator;
    var failed = false;
    Future<void> worker() async {
      while (!job.stopped && !failed && next.moveNext()) {
        final t = next.current;
        try {
          final bytes = await _fetch(client, t, job);
          if (job.stopped || ResetGate.changedSince(gate)) return;
          await _save('${dir.path}/${_file(t)}', bytes);
          have[t] = bytes.length;
          notifyListeners();
        } on _Stop {
          failed = true;
          rethrow;
        }
      }
    }

    var empty = false;
    try {
      await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);
    } finally {
      // Lauter leere Kacheln: Der Anbieter hat etwas umgestellt. Blieben sie
      // liegen, hätte die Karte dort für immer Löcher.
      empty = have.isNotEmpty && have.values.every((n) => n == 0);
      if (empty) await _drop(folder);
    }
    if (empty && !job.stopped) throw const _Stop(BasemapError.busy);
  }

  static Future<void> _save(String path, Uint8List bytes) async {
    try {
      final part = File('$path.part');
      await part.writeAsBytes(bytes);
      await part.rename(path);
    } on FileSystemException {
      throw const _Stop(BasemapError.storage);
    }
  }

  /// Eine Kachel, mit einem zweiten Versuch. Leer: Dort gibt es keine Karte.
  Future<Uint8List> _fetch(http.Client client, TileId t, _Job job) async {
    final uri = Uri.parse('https://mapsneu.wien.gv.at/basemap/bmaphidpi/normal/'
        'google3857/${t.z}/${t.y}/${t.x}.jpeg');
    for (var last = false;; last = true) {
      var error = BasemapError.busy;
      final abort = Completer<void>();
      try {
        final req = http.AbortableRequest('GET', uri, abortTrigger: abort.future)
          ..headers['User-Agent'] = kSkiUserAgent;
        final (code, b) = await _read(client, req).timeout(_timeout);
        if (code == 404) return Uint8List(0);
        if (code == 200 && _isJpeg(b)) return b;
      } on TimeoutException {
        error = BasemapError.offline;
      } on IOException {
        error = BasemapError.offline;
      } on http.ClientException {
        error = BasemapError.offline;
      } finally {
        // Beendet, was nach einer Zeitüberschreitung noch offen ist.
        abort.complete();
      }
      if (last || job.stopped) throw _Stop(error);
      await Future<void>.delayed(_retryDelay);
    }
  }

  /// Liest höchstens bis [_maxBytes], alles darüber ist keine Kachel.
  static Future<(int, Uint8List)> _read(
      http.Client client, http.BaseRequest req) async {
    final res = await client.send(req);
    final out = BytesBuilder(copy: false);
    await for (final chunk in res.stream) {
      out.add(chunk);
      if (out.length > _maxBytes) return (0, Uint8List(0));
    }
    return (res.statusCode, out.takeBytes());
  }

  /// Ganz angekommen und wirklich ein Bild, keine Anmeldeseite im WLAN.
  static bool _isJpeg(Uint8List b) =>
      b.length > 100 &&
      b[0] == 0xFF &&
      b[1] == 0xD8 &&
      b[b.length - 2] == 0xFF &&
      b[b.length - 1] == 0xD9;

  // ── Anhalten und Löschen ─────────────────────────────────────────────────

  void stop(String resortId) => _jobs[resortId]?.stop();

  Future<void> remove(String resortId) async {
    await ready();
    final job = _jobs[resortId];
    job?.stop();
    await job?.done.future;
    _errors.remove(resortId);
    await _drop(_folder(resortId));
    notifyListeners();
  }

  Future<void> _drop(String folder) async {
    _have.remove(folder);
    // Kein Ordner heißt: Es wurde nie etwas geladen.
    if (_dir case final dir?) await _delete(Directory('${dir.path}/$folder'));
  }

  static Future<void> _delete(Directory dir) async {
    try {
      await dir.delete(recursive: true);
    } on PathNotFoundException {
      // War schon weg.
    }
  }

  /// Teil von „Alle Daten löschen".
  Future<void> wipe() async {
    await ready();
    for (final j in [..._jobs.values]) {
      j.stop();
      await j.done.future;
    }
    _have.clear();
    _errors.clear();
    await _delete(_dir ??= await _root());
    notifyListeners();
  }
}
