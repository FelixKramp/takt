// Mitschnitt & DB-Speicherung des Standard-Herzfrequenzdienstes (0x2A37) eines
// Bands, dessen Firmware den WHOOP-Datenkanal sperrt (edge#673).
//
// Schreibt jede 0x2A37-Messung (Puls, RR, Kontakt) plus Band-Akku je Minute
// als JSON-Zeile nach `Android/data/<paket>/files/takt_hrs/JJJJ-MM-TT.jsonl`
// UND übergibt gültige Puls-/RR-Batches über [onPersistBatch] direkt an
// Takt/SQLite (`decoded_onehz` / `decoded_rr`), damit Schlaf, HRV, Ruhepuls,
// Strain, Batterie und Workouts weiterlaufen.
//
// Zeilenformat (eine JSON-Zeile je Eintrag):
//   {"t":<epoch ms>,"hr":81,"rr":[723,730],"c":true}   eine Messung
//   {"t":<epoch ms>,"bat":63.0}                         Band-Akku, je Flush
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/models.dart' show Sample;

/// Minimum/maximum physiological heart rate (bpm) and RR interval (ms)
/// accepted from standard BLE 0x2A37 notifications.
const int kStandardHrMinBpm = 25;
const int kStandardHrMaxBpm = 230;
const int kStandardRrMinMs = 250;
const int kStandardRrMaxMs = 2500;
const int kStandardMaxRrPerSec = 8;
const int _kMaxBufferedSamples = 3600;

class StandardHrRecorder {
  StandardHrRecorder({
    required this.batteryPct,
    this.onPersistBatch,
    Future<Directory> Function()? baseDir,
    this.flushEvery = const Duration(seconds: 60),
    DateTime Function()? now,
  })  : _baseDir = baseDir ?? defaultBaseDir,
        _now = now ?? DateTime.now;

  static Future<Directory> defaultBaseDir() async =>
      (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
      await getApplicationSupportDirectory();

  final double? Function() batteryPct;
  final Future<int> Function(List<Sample> samples)? onPersistBatch;
  final Future<Directory> Function() _baseDir;
  final Duration flushEvery;
  final DateTime Function() _now;

  final List<String> _pending = [];
  final List<Sample> _pendingSamples = [];
  Timer? _timer;
  Future<void>? _flushFuture;
  bool _flushAgain = false;
  int _epoch = 0;

  /// Eine 0x2A37-Messung vormerken. Schreibt nicht sofort, sondern gesammelt.
  void add({required int hr, required List<int> rrMs, bool? contact}) {
    final nowMs = _now().millisecondsSinceEpoch;
    _pending.add(jsonEncode({
      't': nowMs,
      'hr': hr,
      if (rrMs.isNotEmpty) 'rr': rrMs,
      'c': ?contact,
    }));
    if (contact != false &&
        hr >= kStandardHrMinBpm &&
        hr <= kStandardHrMaxBpm) {
      final cleanRr = <int>[
        for (final r in rrMs)
          if (r >= kStandardRrMinMs && r <= kStandardRrMaxMs) r,
      ];
      _pendingSamples.add(Sample(
        tsEpoch: nowMs ~/ 1000,
        counter: 0,
        hr: hr,
        rrIntervalsMs: cleanRr,
      ));
      if (_pendingSamples.length > _kMaxBufferedSamples) {
        _pendingSamples.removeRange(
            0, _pendingSamples.length - _kMaxBufferedSamples);
      }
    }
    _timer ??= Timer.periodic(flushEvery, (_) => unawaited(flush()));
  }

  /// Gesammelte Zeilen an die Tagesdatei anhängen und an [onPersistBatch]
  /// übergeben. Fehler stören nie die Bluetooth-Verbindung.
  Future<void> flush() async {
    while (_flushFuture != null) {
      _flushAgain = true;
      await _flushFuture;
      if (_pending.isEmpty && _pendingSamples.isEmpty) return;
    }
    if (_pending.isEmpty && _pendingSamples.isEmpty) return;
    final run = _runFlush();
    _flushFuture = run;
    try {
      await run;
    } finally {
      if (identical(_flushFuture, run)) _flushFuture = null;
    }
  }

  Future<void> _runFlush() async {
    do {
      _flushAgain = false;
      final epoch = _epoch;
      final now = _now();
      final bat = batteryPct();
      final lines = _pending.isEmpty
          ? const <String>[]
          : [
              ..._pending,
              if (bat != null)
                jsonEncode({'t': now.millisecondsSinceEpoch, 'bat': bat}),
            ];
      _pending.clear();

      final samples = _pendingSamples.isEmpty
          ? const <Sample>[]
          : List<Sample>.from(_pendingSamples);
      _pendingSamples.clear();

      if (lines.isNotEmpty && _epoch == epoch) {
        try {
          final dir = Directory('${(await _baseDir()).path}/takt_hrs');
          if (_epoch == epoch) {
            await dir.create(recursive: true);
            final day = '${now.year.toString().padLeft(4, '0')}-'
                '${now.month.toString().padLeft(2, '0')}-'
                '${now.day.toString().padLeft(2, '0')}';
            await File('${dir.path}/$day.jsonl')
                .writeAsString('${lines.join('\n')}\n', mode: FileMode.append);
          }
        } catch (_) {
          // Bewusst still: ein voller Speicher darf den Live-Puls nicht kosten.
        }
      }

      final persist = onPersistBatch;
      if (persist != null && samples.isNotEmpty && _epoch == epoch) {
        try {
          await persist(samples);
        } on StateError {
          // ResetGate refusal ('data reset in progress'): never re-buffer
          // pre-reset samples into a post-reset database.
        } catch (_) {
          if (_epoch == epoch) {
            // Transient DB error (e.g. busy): keep bounded buffer for retry
            // unless we'd exceed cap; JSONL backfill also covers recovery.
            final combined = [...samples, ..._pendingSamples];
            _pendingSamples
              ..clear()
              ..addAll(combined.length > _kMaxBufferedSamples
                  ? combined.sublist(combined.length - _kMaxBufferedSamples)
                  : combined);
          }
        }
      }
    } while (_flushAgain && (_pending.isNotEmpty || _pendingSamples.isNotEmpty));
  }

  /// Timer stoppen und Rest schreiben (Verbindungsende). Wartet auch auf einen
  /// bereits laufenden [flush], damit nichts nach dem Teardown weiterläuft.
  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    await flush();
  }

  /// Laufende Puffer und Timer für einen Daten-Reset (`resetAllData`) verwerfen
  /// und einen ggf. noch laufenden Flush abwarten, ohne noch zu schreiben.
  Future<void> discardPending() async {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _flushAgain = false;
    _pending.clear();
    _pendingSamples.clear();
    final inflight = _flushFuture;
    if (inflight != null) {
      try {
        await inflight;
      } catch (_) {}
    }
    _pending.clear();
    _pendingSamples.clear();
  }

  /// Löscht alle gespeicherten `takt_hrs/*.jsonl`-Dateien (z. B. beim
  /// vollständigen Daten-Reset).
  static Future<void> deleteAllRecordings({
    Future<Directory> Function()? baseDir,
  }) async {
    final root = await (baseDir ?? defaultBaseDir)();
    final dir = Directory('${root.path}/takt_hrs');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  /// Liest alle noch nicht importierten 0x2A37-Zeilen (`t > afterMs`) aus den
  /// täglichen `.jsonl`-Dateien in [taktHrsDir], fasst sie je Sekunde zusammen
  /// und liefert die sortierten [Sample]s samt dem höchsten Zeitstempel (ms).
  static ({List<Sample> samples, int maxTsMs}) loadSamplesFromDirSync(
    String taktHrsDirPath, {
    int afterMs = 0,
  }) {
    final dir = Directory(taktHrsDirPath);
    if (!dir.existsSync()) {
      return (samples: const <Sample>[], maxTsMs: afterMs);
    }
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    final bySec = <int, ({int hr, List<int> rr})>{};
    var maxTsMs = afterMs;

    for (final file in files) {
      List<String> lines;
      try {
        lines = file.readAsLinesSync();
      } catch (_) {
        continue;
      }
      for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty) continue;
        Object? decoded;
        try {
          decoded = jsonDecode(line);
        } catch (_) {
          continue;
        }
        if (decoded is! Map) continue;
        final tVal = decoded['t'];
        final hrVal = decoded['hr'];
        if (tVal is! num || hrVal is! num) continue;
        final tMs = tVal.toInt();
        if (tMs <= afterMs) continue;
        if (tMs > maxTsMs) maxTsMs = tMs;
        if (decoded['c'] == false) continue;
        final hr = hrVal.toInt();
        if (hr < kStandardHrMinBpm || hr > kStandardHrMaxBpm) continue;
        final sec = tMs ~/ 1000;
        if (sec <= 0) continue;
        final prev = bySec[sec];
        final rr = prev?.rr ?? <int>[];
        final rrList = decoded['rr'];
        if (rrList is List) {
          for (final item in rrList) {
            if (item is num) {
              final ms = item.toInt();
              if (ms >= kStandardRrMinMs &&
                  ms <= kStandardRrMaxMs &&
                  rr.length < kStandardMaxRrPerSec) {
                rr.add(ms);
              }
            }
          }
        }
        bySec[sec] = (hr: hr, rr: rr);
      }
    }

    if (bySec.isEmpty) {
      return (samples: const <Sample>[], maxTsMs: maxTsMs);
    }
    final secs = bySec.keys.toList()..sort();
    final samples = <Sample>[
      for (final sec in secs)
        Sample(
          tsEpoch: sec,
          counter: 0,
          hr: bySec[sec]!.hr,
          rrIntervalsMs: bySec[sec]!.rr,
        ),
    ];
    return (samples: samples, maxTsMs: maxTsMs);
  }
}
