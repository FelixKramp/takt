import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/standard_hr_recorder.dart';
import 'package:openstrap_edge/data/models.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hrs_rec'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('writes samples and one battery line per flush into the day file',
      () async {
    final rec = StandardHrRecorder(
      batteryPct: () => 63.0,
      baseDir: () async => tmp,
      now: () => DateTime(2026, 12, 9, 23, 30),
    );
    rec.add(hr: 58, rrMs: const [1030, 1012], contact: true);
    rec.add(hr: 57, rrMs: const [], contact: false);
    await rec.close();

    final f = File('${tmp.path}/takt_hrs/2026-12-09.jsonl');
    final lines = f.readAsLinesSync().map(jsonDecode).toList();
    expect(lines, hasLength(3));
    expect(lines[0], containsPair('hr', 58));
    expect(lines[0]['rr'], [1030, 1012]);
    expect(lines[1], containsPair('c', false));
    expect(lines[1].containsKey('rr'), isFalse);
    expect(lines[2], containsPair('bat', 63.0));
  });

  test('appends across flushes and writes nothing when empty', () async {
    final rec = StandardHrRecorder(
      batteryPct: () => null,
      baseDir: () async => tmp,
      now: () => DateTime(2026, 12, 10, 2, 0),
    );
    await rec.flush();
    expect(Directory('${tmp.path}/takt_hrs').existsSync(), isFalse);
    rec.add(hr: 52, rrMs: const [1150]);
    await rec.flush();
    rec.add(hr: 51, rrMs: const [1170]);
    await rec.close();
    final f = File('${tmp.path}/takt_hrs/2026-12-10.jsonl');
    expect(f.readAsLinesSync(), hasLength(2));
  });

  test('TAKT: onPersistBatch receives filtered physiological samples and retries after transient failure',
      () async {
    var shouldFail = true;
    final persisted = <Sample>[];
    var sec = 1796900000;
    final rec = StandardHrRecorder(
      batteryPct: () => 50.0,
      baseDir: () async => tmp,
      now: () => DateTime.fromMillisecondsSinceEpoch((sec++) * 1000),
      onPersistBatch: (batch) async {
        if (shouldFail) throw Exception('db busy');
        persisted.addAll(batch);
        return batch.length;
      },
    );
    rec.add(hr: 62, rrMs: const [950, 100, 3200, 970], contact: true);
    rec.add(hr: 60, rrMs: const [1000], contact: false); // off-skin dropped
    rec.add(hr: 10, rrMs: const [1000]); // implausible HR dropped
    await rec.flush();
    expect(persisted, isEmpty, reason: 'failed flush re-buffers sample');

    shouldFail = false;
    rec.add(hr: 64, rrMs: const [940]);
    await rec.close();
    expect(persisted, hasLength(2));
    expect(persisted[0].hr, 62);
    expect(persisted[0].rrIntervalsMs, [950, 970]);
    expect(persisted[1].hr, 64);
    expect(persisted[1].rrIntervalsMs, [940]);
  });

  test('TAKT: StateError (ResetGate refusal) never re-buffers pre-reset samples',
      () async {
    var failWithReset = true;
    final persisted = <Sample>[];
    var sec = 1796901000;
    final rec = StandardHrRecorder(
      batteryPct: () => 50.0,
      baseDir: () async => tmp,
      now: () => DateTime.fromMillisecondsSinceEpoch((sec++) * 1000),
      onPersistBatch: (batch) async {
        if (failWithReset) throw StateError('data reset in progress');
        persisted.addAll(batch);
        return batch.length;
      },
    );
    rec.add(hr: 61, rrMs: const [980]);
    await rec.flush();
    expect(persisted, isEmpty);

    // After ResetGate lowers, a later flush must NOT replay the pre-reset row.
    failWithReset = false;
    rec.add(hr: 65, rrMs: const [920]);
    await rec.close();
    expect(persisted, hasLength(1));
    expect(persisted.single.hr, 65);
  });

  test('TAKT: discardPending drops buffers & awaits in-flight flush; deleteAllRecordings removes JSONL files',
      () async {
    final gate = Completer<void>();
    var persistCalls = 0;
    var sec = 1796902000;
    final rec = StandardHrRecorder(
      batteryPct: () => 48.0,
      baseDir: () async => tmp,
      now: () => DateTime.fromMillisecondsSinceEpoch((sec++) * 1000),
      onPersistBatch: (batch) async {
        persistCalls++;
        await gate.future;
        throw Exception('late failure after reset');
      },
    );
    rec.add(hr: 60, rrMs: const [1000]);
    final firstFlush = rec.flush();
    // Wait until onPersistBatch is awaiting gate.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    rec.add(hr: 62, rrMs: const [970]);

    var discardDone = false;
    final discardFut = rec.discardPending().then((_) => discardDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(discardDone, isFalse, reason: 'discardPending awaits in-flight flush');

    gate.complete();
    await Future.wait([firstFlush, discardFut]);
    expect(discardDone, isTrue);

    // Neither the in-flight failed batch nor the queued sample may resurface.
    await rec.flush();
    expect(persistCalls, 1,
        reason: 'no second persist call after discardPending');

    // JSONL directory created by firstFlush is removed by deleteAllRecordings.
    final hrsDir = Directory('${tmp.path}/takt_hrs');
    expect(hrsDir.existsSync(), isTrue);
    await StandardHrRecorder.deleteAllRecordings(baseDir: () async => tmp);
    expect(hrsDir.existsSync(), isFalse);
  });

  test('TAKT: close() awaits an already in-flight flush before returning',
      () async {
    final gate = Completer<void>();
    var finishedPersist = false;
    final rec = StandardHrRecorder(
      batteryPct: () => 55.0,
      baseDir: () async => tmp,
      now: () => DateTime(2026, 12, 10, 3, 0),
      onPersistBatch: (batch) async {
        await gate.future;
        finishedPersist = true;
        return batch.length;
      },
    );
    rec.add(hr: 59, rrMs: const [1010]);
    final flushFut = rec.flush();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    var closeDone = false;
    final closeFut = rec.close().then((_) => closeDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(closeDone, isFalse, reason: 'close must wait for in-flight flush');

    gate.complete();
    await Future.wait([flushFut, closeFut]);
    expect(finishedPersist, isTrue);
    expect(closeDone, isTrue);
  });

  test('TAKT: loadSamplesFromDirSync reads JSONL incrementally, filters junk, and coalesces same second',
      () async {
    final dir = Directory('${tmp.path}/takt_hrs')..createSync(recursive: true);
    final t0 = DateTime(2026, 12, 10, 1, 0, 0).millisecondsSinceEpoch;
    File('${dir.path}/2026-12-10.jsonl').writeAsStringSync([
      jsonEncode({'t': t0, 'hr': 55, 'rr': [1090]}),
      jsonEncode({'t': t0 + 400, 'hr': 56, 'rr': [1070, 50]}), // same second
      jsonEncode({'t': t0 + 1000, 'hr': 57, 'c': false, 'rr': [1050]}), // off-skin
      jsonEncode({'t': t0 + 2000, 'bat': 38.0}), // battery line
      'not valid json {',
      jsonEncode({'t': t0 + 3000, 'hr': 58, 'rr': [1030, 1040]}),
    ].join('\n'));

    final first = StandardHrRecorder.loadSamplesFromDirSync(dir.path);
    expect(first.samples, hasLength(2));
    expect(first.samples[0].tsEpoch, t0 ~/ 1000);
    expect(first.samples[0].hr, 56);
    expect(first.samples[0].rrIntervalsMs, [1090, 1070]);
    expect(first.samples[1].tsEpoch, (t0 + 3000) ~/ 1000);
    expect(first.samples[1].rrIntervalsMs, [1030, 1040]);
    expect(first.maxTsMs, t0 + 3000);

    // Incremental cursor skips everything <= maxTsMs.
    final second = StandardHrRecorder.loadSamplesFromDirSync(
      dir.path,
      afterMs: first.maxTsMs,
    );
    expect(second.samples, isEmpty);
    expect(second.maxTsMs, first.maxTsMs);
  });
}
