// TAKT: End-to-end tests for standard BLE HRS (0x2A37) persistence,
// HR-only unstaged sleep detection on firmware-50.43-locked WHOOP 5.0 bands,
// Today live-steps surfacing, and BleEngine integration.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_engine.dart';
import 'package:openstrap_edge/ble/ble_state.dart';
import 'package:openstrap_edge/ble/adapters/signals.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_edge/sync/reset_gate.dart';
import 'package:openstrap_edge/sync/sync_policy.dart';
import 'package:openstrap_edge/takt/today/wake_day.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'takt_standard_hr_pipeline_test.db';
  });

  setUp(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  group('LocalDb.commitStandardHrBatch & hasStandardHrInRange', () {
    test('persists HR+RR with null accel, hr1Hz/rr coverage, advances rec_ts_hw, and never overwrites full WHOOP rows',
        () async {
      final t0 = DateTime(2026, 12, 10, 2, 0, 0).millisecondsSinceEpoch ~/ 1000;

      // Seed real WHOOP rows: one with accel (t0+1), one with counter>0 and
      // ax==null (t0+3, e.g. gen5 packet without gravity), plus a secondary
      // sourced row (t0+4, counter==0, ax==null, source=='oura').
      await LocalDb.commitSyncBatch(
        [
          RawRecord(
            counter: 9001,
            hex: '',
            packetType: 0x2F,
            capturedAt: (t0 + 1) * 1000,
            recTs: t0 + 1,
          ),
          RawRecord(
            counter: 9002,
            hex: '',
            packetType: 0x2F,
            capturedAt: (t0 + 3) * 1000,
            recTs: t0 + 3,
          ),
        ],
        [
          Sample(
            tsEpoch: t0 + 1,
            counter: 9001,
            hr: 55,
            rrIntervalsMs: const [1090],
            ax: 0.0,
            ay: 0.0,
            az: 1.0,
          ),
          Sample(
            tsEpoch: t0 + 3,
            counter: 9002,
            hr: 53,
            rrIntervalsMs: const [1130],
          ),
        ],
        deviceFamily: 'gen5',
      );
      final dbBefore = await LocalDb.instance;
      await dbBefore.insert('decoded_onehz', {
        'device_id': LocalDb.kPrimaryDeviceId,
        'ts_ms': (t0 + 4) * 1000,
        'rec_ts': t0 + 4,
        'counter': 0,
        'hr': 52,
        'ax': null,
        'ay': null,
        'az': null,
        'device_family': 'oura_gen3',
        'source': 'oura',
      });

      final written = await LocalDb.commitStandardHrBatch([
        Sample(tsEpoch: t0, counter: 0, hr: 58, rrIntervalsMs: const [1030]),
        // Same second as real full WHOOP row — must NOT overwrite!
        Sample(tsEpoch: t0 + 1, counter: 0, hr: 99, rrIntervalsMs: const [606]),
        Sample(tsEpoch: t0 + 2, counter: 0, hr: 57, rrIntervalsMs: const [1050, 99]),
        // Same second as real WHOOP row with counter>0 and ax==null — must NOT overwrite!
        Sample(tsEpoch: t0 + 3, counter: 0, hr: 111, rrIntervalsMs: const [540]),
        // Same second as sourced secondary row — must NOT overwrite!
        Sample(tsEpoch: t0 + 4, counter: 0, hr: 122, rrIntervalsMs: const [500]),
        // Newer 0x2A37 sample advances rec_ts_hw past the seeded t0+3 row.
        Sample(tsEpoch: t0 + 5, counter: 0, hr: 56, rrIntervalsMs: const [1070]),
      ], deviceFamily: 'gen5', extraCursors: const {
        'hrs_jsonl_imported_ms': '1796900005000',
      });

      expect(written, 3,
          reason: 't0, t0+2, t0+5 written; full, counter>0, and sourced rows protected');
      expect(await LocalDb.hasStandardHrInRange(t0, t0 + 2), isTrue);
      expect(await LocalDb.hasStandardHrInRange(t0 + 1, t0 + 1), isFalse,
          reason: 'protected full WHOOP row has counter>0 and ax!=null');
      expect(await LocalDb.hasStandardHrInRange(t0 + 3, t0 + 3), isFalse,
          reason: 'real WHOOP row with counter>0 and ax==null is not 0x2A37');
      expect(await LocalDb.hasStandardHrInRange(t0 + 4, t0 + 4), isFalse,
          reason: 'non-null source row is not 0x2A37');
      expect(await LocalDb.getCursorInt('hrs_jsonl_imported_ms'), 1796900005000);

      final db = await LocalDb.instance;
      final rows = await db.query('decoded_onehz', orderBy: 'rec_ts ASC');
      expect(rows, hasLength(6));
      expect(rows[0]['hr'], 58);
      expect(rows[0]['ax'], isNull);
      expect(rows[0]['counter'], 0);
      expect(rows[0]['device_family'], 'gen5');
      expect(rows[0]['source'], isNull);

      // Full WHOOP row at t0 + 1 untouched.
      expect(rows[1]['hr'], 55);
      expect(rows[1]['az'], 1.0);
      expect(rows[1]['counter'], 9001);

      // Real WHOOP row with counter>0 and ax==null at t0 + 3 untouched.
      expect(rows[3]['hr'], 53);
      expect(rows[3]['counter'], 9002);

      // Sourced row at t0 + 4 untouched.
      expect(rows[4]['hr'], 52);
      expect(rows[4]['source'], 'oura');

      // RR outlier (99ms) dropped; valid 1050ms stored.
      final rr2 = await db.query('decoded_rr', where: 'rec_ts = ?', whereArgs: [t0 + 2]);
      expect(rr2, hasLength(1));
      expect(rr2.single['rr_ms'], 1050);

      // Coverage: hr1Hz & rrIntervals recorded; accel1Hz only at t0+1 (not t0+2).
      final hrCov = await LocalDb.coverageIntervals(InputSignal.hr1Hz, t0, t0 + 6);
      final rrCov = await LocalDb.coverageIntervals(InputSignal.rrIntervals, t0, t0 + 6);
      expect(hrCov, isNotEmpty);
      expect(rrCov, isNotEmpty);

      // rec_ts_hw advanced to t0+5; counter_hw untouched at 9002.
      expect(
        await LocalDb.getCursorInt(
            LocalDb.cursorKeyFor('rec_ts_hw', LocalDb.kPrimaryDeviceId)),
        t0 + 5,
      );
      expect(
        await LocalDb.getCursorInt(
            LocalDb.cursorKeyFor('counter_hw', LocalDb.kPrimaryDeviceId)),
        9002,
      );
    });

    test('extraCursors commits atomically even when all samples are empty/protected',
        () async {
      final written = await LocalDb.commitStandardHrBatch(
        const [],
        extraCursors: const {'hrs_jsonl_imported_ms': '1796900099000'},
      );
      expect(written, 0);
      expect(await LocalDb.getCursorInt('hrs_jsonl_imported_ms'), 1796900099000);
    });

    test('refuses to commit when ResetGate generation changed', () async {
      final staleGen = ResetGate.generation - 1;
      await expectLater(
        () => LocalDb.commitStandardHrBatch(
          [Sample(tsEpoch: 1796900000, counter: 0, hr: 60)],
          resetGeneration: staleGen,
        ),
        throwsStateError,
      );
    });
  });

  group('calendarDays HR-only sleep window (allowHrOnlySleep)', () {
    Substrate buildHrOnlyNight(DateTime dayMidnight) {
      // Previous day 21:00 -> day 18:00 (21 h of 1 Hz HR, no accel).
      // Awake ~82 bpm, asleep ~54 bpm from 01:00 to 08:00 (7 h).
      final mid = dayMidnight.millisecondsSinceEpoch ~/ 1000;
      final start = mid - 3 * 3600;
      final end = mid + 18 * 3600;
      final n = end - start;
      final ts = List<int>.generate(n, (i) => start + i);
      final hr = List<int>.generate(n, (i) {
        final t = start + i;
        return (t >= mid + 3600 && t < mid + 8 * 3600) ? 54 : 82;
      });
      final zerosD = List<double>.filled(n, 0.0);
      final zerosI = List<int>.filled(n, 0);
      return Substrate(
        tsSec: ts,
        hr: hr,
        rrTsMs: const [],
        rrMs: const [],
        ax: zerosD,
        ay: zerosD,
        az: zerosD,
        spo2Red: zerosI,
        spo2Ir: zerosI,
        skinTemp: zerosI,
        skinContact: zerosI,
        deviceFamily: 'gen5',
      );
    }

    test('allowHrOnlySleep=true detects unstaged HR-only sleep without fake stages; default false stays absent',
        () {
      final dayMid = DateTime(2026, 12, 10);
      final sub = buildHrOnlyNight(dayMid);

      final defaultDays = calendarDays(sub);
      final defDay = defaultDays.firstWhere((d) => d.date == '2026-12-10');
      expect(defDay.hasSleep, isFalse, reason: 'default preserves upstream refusal');

      final hrOnlyDays = calendarDays(sub, allowHrOnlySleep: true);
      final day = hrOnlyDays.firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isTrue);
      expect(day.sleepSource, 'auto_fallback');
      expect(day.sleep.tstSec, greaterThanOrEqualTo(6 * 3600));
      expect(day.sleep.lightSec, isNull, reason: 'no fabricated sleep stages');
      expect(day.sleep.deepSec, isNull);
      expect(day.sleep.remSec, isNull);
      expect(day.sleep.efficiencyPct, isNull);
      expect(day.sleepHiIdx, greaterThan(day.sleepLoIdx));
    });

    test('manual SleepWindowOverride also works on HR-only nights and refuses unobserved windows',
        () {
      final dayMid = DateTime(2026, 12, 10);
      final mid = dayMid.millisecondsSinceEpoch ~/ 1000;
      final sub = buildHrOnlyNight(dayMid);

      final manual = calendarDays(
        sub,
        allowHrOnlySleep: true,
        override: SleepWindowOverride(
          dayId: '2026-12-10',
          onsetSec: mid + 3600,
          offsetSec: mid + 8 * 3600,
          source: 'manual',
        ),
      ).firstWhere((d) => d.date == '2026-12-10');
      expect(manual.hasSleep, isTrue);
      expect(manual.sleepSource, 'manual');
      expect(manual.sleep.tstSec, 7 * 3600);

      // Override over a time window with NO HR recorded still refuses honestly.
      final emptyWindow = calendarDays(
        sub,
        allowHrOnlySleep: true,
        override: SleepWindowOverride(
          dayId: '2026-12-10',
          onsetSec: mid - 12 * 3600,
          offsetSec: mid - 4 * 3600,
          source: 'manual',
        ),
      ).firstWhere((d) => d.date == '2026-12-10');
      expect(emptyWindow.hasSleep, isFalse);
    });

    test('varying sleep HR (58->49->57 bpm) at morning cutoff uses daytime baseline instead of p30 truncation',
        () {
      // Single-day DerivationEngine slice: prev 12:00 .. today 09:00 (loS == 0).
      // Prior daytime (12:00..22:00) ~78 bpm, evening (22:00..23:00) ~72 bpm,
      // sleep (23:00..07:00 = 8 h) curves 58 -> 49 -> 57 bpm, awake 07:00..09:00 ~78 bpm.
      final dayMid = DateTime(2026, 12, 10);
      final mid = dayMid.millisecondsSinceEpoch ~/ 1000;
      final start = mid - 12 * 3600;
      final end = mid + 9 * 3600;
      final n = end - start;
      final ts = List<int>.generate(n, (i) => start + i);
      final hr = List<int>.generate(n, (i) {
        final t = start + i;
        if (t >= mid - 3600 && t < mid + 7 * 3600) {
          final frac = (t - (mid - 3600)) / (8 * 3600);
          return (58 - 9 * math.sin(math.pi * frac)).round();
        }
        if (t >= mid - 2 * 3600 && t < mid - 3600) return 72;
        return 78 + (i % 7) - 3;
      });
      final zerosD = List<double>.filled(n, 0.0);
      final zerosI = List<int>.filled(n, 0);
      final sub = Substrate(
        tsSec: ts,
        hr: hr,
        rrTsMs: const [],
        rrMs: const [],
        ax: zerosD,
        ay: zerosD,
        az: zerosD,
        spo2Red: zerosI,
        spo2Ir: zerosI,
        skinTemp: zerosI,
        skinContact: zerosI,
        deviceFamily: 'gen5',
      );

      final day = calendarDays(sub, allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isTrue);
      expect(day.sleep.tstSec, greaterThanOrEqualTo(7 * 3600 + 1800),
          reason: 'quiet daytime baseline detects full ~8 h night, not p30-truncated');
      expect(day.sleep.lightSec, isNull);
    });

    test('awake-only day with natural HR variation does not fabricate HR-only sleep',
        () {
      final dayMid = DateTime(2026, 12, 10);
      final mid = dayMid.millisecondsSinceEpoch ~/ 1000;
      final start = mid - 12 * 3600;
      final end = mid + 18 * 3600;
      final n = end - start;
      final ts = List<int>.generate(n, (i) => start + i);
      final hr = List<int>.generate(n, (i) {
        final t = start + i;
        final night = t >= mid - 2 * 3600 && t < mid + 7 * 3600;
        final wave = (3 * math.sin(i / 900.0)).round();
        return (night ? 73 : 78) + wave;
      });
      final zerosD = List<double>.filled(n, 0.0);
      final zerosI = List<int>.filled(n, 0);
      final sub = Substrate(
        tsSec: ts,
        hr: hr,
        rrTsMs: const [],
        rrMs: const [],
        ax: zerosD,
        ay: zerosD,
        az: zerosD,
        spo2Red: zerosI,
        spo2Ir: zerosI,
        skinTemp: zerosI,
        skinContact: zerosI,
        deviceFamily: 'gen5',
      );

      final day = calendarDays(sub, allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isFalse);
    });

    test('mixed day (daytime accel >= 50%, HR-only night) still detects unstaged HR-only sleep',
        () {
      // Previous afternoon + today daytime carry full accel (so overall slice
      // accelCoverage > 0.5), while the night itself is 0x2A37 HR-only (az == 0).
      final dayMid = DateTime(2026, 12, 10);
      final mid = dayMid.millisecondsSinceEpoch ~/ 1000;
      final start = mid - 12 * 3600; // prev 12:00
      final end = mid + 18 * 3600; // today 18:00 (30 h total; 22 h daytime with accel, 8 h night HR-only)
      final n = end - start;
      final ts = List<int>.generate(n, (i) => start + i);
      final hr = List<int>.filled(n, 82);
      final ax = List<double>.filled(n, 0.0);
      final ay = List<double>.filled(n, 0.0);
      final az = List<double>.filled(n, 0.0);
      for (var i = 0; i < n; i++) {
        final t = start + i;
        final isNight = t >= mid && t < mid + 8 * 3600;
        if (isNight) {
          hr[i] = 55;
        } else {
          // Moving daytime accel so van Hees does not stage daytime as sleep.
          ax[i] = math.sin(i * 0.5) * 0.8;
          ay[i] = math.cos(i * 0.5) * 0.6;
          az[i] = 0.9;
        }
      }
      final zerosI = List<int>.filled(n, 0);
      final sub = Substrate(
        tsSec: ts,
        hr: hr,
        rrTsMs: const [],
        rrMs: const [],
        ax: ax,
        ay: ay,
        az: az,
        spo2Red: zerosI,
        spo2Ir: zerosI,
        skinTemp: zerosI,
        skinContact: zerosI,
        deviceFamily: 'gen5',
      );

      expect(sub.accelPresentFraction(0, n), greaterThan(0.5));
      final day = calendarDays(sub, allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isTrue);
      expect(day.sleepSource, 'auto_fallback');
      expect(day.sleep.tstSec, greaterThanOrEqualTo(7 * 3600));
      expect(day.sleep.lightSec, isNull);
    });
  });

  group('Today live steps & end-to-end 0x2A37 DerivationEngine', () {
    test('getToday and loadTaktDay surface today phone pedometer steps even before any band data arrives',
        () async {
      final now = DateTime.now();
      final today = todayLabel(now);
      final mid = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
      await LocalDb.addLiveCoverage(
        mid + 9 * 3600,
        mid + 10 * 3600,
        4321,
        today,
        source: LocalDb.kStepSourcePhone,
      );
      await LocalDb.refreshComputeFreshness();

      final repo = LocalRepositoryImpl(getProfileMap: () => {});
      final todayMap = await repo.getToday();
      final stepsObj = (todayMap['daily'] as Map)['steps'] as Map?;
      expect(stepsObj?['value'], 4321);

      final loaded = await loadTaktDay(
        repo,
        selectedDay: today,
        now: DateTime(now.year, now.month, now.day, 12, 0),
      );
      expect(loaded.data.steps.value?.round(), 4321);
    });

    test('getToday does not clobber a larger strap step count with phone steps and leaves past days alone',
        () async {
      final now = DateTime.now();
      final today = todayLabel(now);
      final yesterday =
          todayLabel(DateTime(now.year, now.month, now.day - 1, 12));
      final mid =
          DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;

      await LocalDb.addLiveCoverage(
        mid + 9 * 3600,
        mid + 10 * 3600,
        4000,
        today,
        source: LocalDb.kStepSourcePhone,
      );
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'scalars': {'steps': 9100},
          'steps': {
            'value': 9100,
            'source': 'strap_counter',
            'spans': const <Map<String, Object?>>[],
          },
          'sleep': {
            'accounting': {
              'value': {'tst_sec': 27000},
            },
          },
        }),
        windowJson: jsonEncode({
          'sleep_onset_sec': mid,
          'sleep_offset_sec': mid + 7 * 3600 + 1800,
          'sleep_source': 'auto',
          'has_sleep': true,
        }),
        deviceFamily: 'gen5',
      );
      await LocalDb.addLiveCoverage(
        mid - 15 * 3600,
        mid - 14 * 3600,
        2500,
        yesterday,
        source: LocalDb.kStepSourcePhone,
      );
      await LocalDb.refreshComputeFreshness();

      final repo = LocalRepositoryImpl(getProfileMap: () => {});
      final todayMap = await repo.getToday();
      final stepsObj = (todayMap['daily'] as Map)['steps'] as Map?;
      expect(stepsObj?['value'], 9100,
          reason: 'higher derived strap_counter total must not be clobbered by lower phone steps');

      final pastSteps = await repo.getDaySteps(yesterday);
      expect(pastSteps['total'], 2500);
    });

    test('0x2A37 night + day derives Sleep, HRV, RHR, Strain, and Steps end-to-end',
        () async {
      final now = DateTime.now();
      final today = todayLabel(now);
      final mid = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;

      // Seed 14h of synthetic 0x2A37 HR+RR: 22:00..00:30 awake (82 bpm),
      // 00:30..07:30 asleep (62 bpm, ~960ms alternating ±30ms RR — realistic
      // <100% beat-time per wall second so rrCoverage never flags over-count),
      // 07:30..12:00 awake (88 bpm, with 30 min at 135 bpm for strain).
      final samples = <Sample>[];
      final start = mid - 2 * 3600;
      final end = mid + 12 * 3600;
      for (var t = start; t < end; t++) {
        final asleep = t >= mid + 1800 && t < mid + 7 * 3600 + 1800;
        final workout = t >= mid + 9 * 3600 && t < mid + 9 * 3600 + 1800;
        final hr = asleep ? 62 : (workout ? 135 : 86);
        // Realistic respiratory sinus arrhythmia (~5 s breathing wave, ±45 ms)
        // so successive RR diffs pass openstrap_analytics' lag-1 ACF jitter check.
        final rsa = (45 * math.sin(2 * math.pi * t / 5.0)).round();
        final rr = asleep
            ? [960 + rsa]
            : (workout ? [445, 445] : [695]);
        samples.add(Sample(tsEpoch: t, counter: 0, hr: hr, rrIntervalsMs: rr));
      }
      final written =
          await LocalDb.commitStandardHrBatch(samples, deviceFamily: 'gen5');
      expect(written, samples.length);

      await LocalDb.addLiveCoverage(
        mid + 8 * 3600,
        mid + 11 * 3600,
        6500,
        today,
        source: LocalDb.kStepSourcePhone,
      );

      // Seed 14 prior days of baseline history (like an existing user install)
      // so both Strain (needs >=3 quiet_hrr days) and Readiness/Battery compute.
      for (var d = 1; d <= 14; d++) {
        final priorDay =
            todayLabel(DateTime(now.year, now.month, now.day - d, 12));
        await LocalDb.putDayResult(
          dayId: priorDay,
          algoVersion: kAlgoVersion,
          payloadJson: '{}',
          windowJson: '{}',
          deviceFamily: 'gen5',
          series: {
            'quiet_hrr': 0.14 + (d % 4) * 0.01,
            'rhr': 60.0 + (d % 4) * 0.8,
            'rmssd': 45.0 + (d % 5) * 4.0,
            'ln_rmssd': math.log(45.0 + (d % 5) * 4.0),
          },
        );
      }

      final engine = DerivationEngine(log: (_) {});
      final derived = await engine.run(
        const Profile(ageYears: 18, sex: 'male', weightKg: 75, heightCm: 180),
        heavy: true,
        force: true,
      );
      expect(derived, greaterThanOrEqualTo(1));

      final repo = LocalRepositoryImpl(getProfileMap: () => {});
      final sleep = await repo.getDaySleepV2(today);
      expect((sleep['duration_min'] as num?)?.toDouble(), greaterThan(300));
      expect(sleep['sleep_source'], 'auto_fallback');

      num? unwrapNum(Object? v) =>
          v is num ? v : (v is Map ? v['value'] as num? : null);

      final overview = await repo.getDayOverview(today);
      final rhrVal = unwrapNum(overview['resting_hr']);
      expect(rhrVal, isNotNull);
      expect(rhrVal!, inInclusiveRange(58, 66));

      final hrv = await repo.getDayHeart(today);
      final rmssd = unwrapNum(hrv['rmssd']) ??
          (hrv['hrv'] is Map ? unwrapNum((hrv['hrv'] as Map)['rmssd']) : null);
      expect(rmssd, isNotNull);
      expect(rmssd!, greaterThan(20));

      final todayMap = await repo.getToday();
      final daily = todayMap['daily'] as Map;
      expect(unwrapNum(daily['steps']), 6500);
      expect(unwrapNum(daily['resting_hr']), inInclusiveRange(58, 66));

      final strainMap = await repo.getDayStrain(today);
      expect(unwrapNum(strainMap['strain']), greaterThan(0));
      expect(unwrapNum(daily['strain']), greaterThan(0));
      expect(unwrapNum(daily['readiness']), inInclusiveRange(1, 100));
    });
  });

  group('BleEngine standard-HR persistence wiring', () {
    test('hrsRecorder flush forwards to onStandardHrBatch with gen5 family and schedules onDataStored',
        () async {
      final tmp = Directory.systemTemp.createTempSync('ble_hrs_wire');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final received = <Sample>[];
      String? receivedFamily;
      var storedNotified = 0;

      final engine = BleEngine(
        onRecord: (_, _) async {},
        onState: (_) {},
        onDataStored: () => storedNotified++,
        onStandardHrBatch: (samples, {required deviceFamily}) async {
          received.addAll(samples);
          receivedFamily = deviceFamily;
          return samples.length;
        },
      )..debugHrsBaseDir = () async => tmp;

      engine.debugInstallFakeLink(
        onWrite: (_) async => true,
        band: BandProfile.gen5,
      );
      // 0x2A37 payload: flags=0x10 (RR present, uint8 HR), HR=66, RR=909ms (931 in 1/1024s)
      engine.debugReceiveStandardHr([0x10, 66, 0xA3, 0x03]);
      await engine.hrsRecorder.close();

      expect(received, hasLength(1));
      expect(received.single.hr, 66);
      expect(received.single.rrIntervalsMs, [909]);
      expect(receivedFamily, 'gen5');
      // _noteStored arms the debounced derive timer; dropping the link flushes it.
      await engine.debugDropLink();
      expect(storedNotified, 1);
    });

    test('stuck-strap detector stays quiet across >10 min & reconnect on 50.43, but trips on non-locked firmware',
        () {
      fakeAsync((async) {
        final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

        List<int> runScenario({required String firmware, required bool reconnect}) {
          final frames = <Uint8List>[];
          final logs = <String>[];
          final engine = BleEngine(
            onRecord: (_, _) async {},
            onState: (_) {},
            log: logs.add,
          );

          void installLink() {
            engine.debugInstallFakeLink(
              onWrite: (f) async {
                frames.add(f);
                final parsed = parseFrame(f, profile: BandProfile.gen5);
                if (parsed != null && parsed.valid && parsed.inner.length >= 3) {
                  final seq = parsed.inner[1];
                  final op = parsed.inner[2];
                  if (op == Cmd.getClock) {
                    Future<void>.microtask(() => engine.debugAbsorbDecoded(
                          Decoded('cmd_response', {
                            'opcode': Cmd.getClock,
                            'req_seq': seq,
                            'clock_epoch': nowSec,
                          }),
                        ));
                  } else if (op == Cmd.getDataRange) {
                    Future<void>.microtask(() => engine.debugAbsorbDecoded(
                          Decoded('cmd_response', {
                            'opcode': Cmd.getDataRange,
                            'req_seq': seq,
                            'range_oldest': nowSec - 7200,
                            'range_newest': nowSec,
                          }),
                        ));
                  }
                }
                return true;
              },
              band: BandProfile.gen5,
              listening: true,
            );
            engine.state.firmware = firmware;
            // Band claims history 2 h ahead of frontier (0) -> eligible for StuckStrapDetector.
            engine.debugAbsorbDecoded(Decoded('cmd_response', {
              'range_oldest': nowSec - 7200,
              'range_newest': nowSec,
            }));
          }

          installLink();
          engine.debugStartHistoricalRefresh();
          async.flushMicrotasks();
          // Timeout #1 (10 s) -> abort + retry settle + 0x16 floor -> Timeout #2 (10 s).
          async.elapse(const Duration(
              seconds: kHistoryFirstStartTimeoutSeconds + 2));
          async.flushMicrotasks();
          async.elapse(const Duration(
              seconds: kHistoricalAbortRetryDelaySeconds +
                  kHistoricalSendFloorSeconds +
                  kHistoryFirstStartTimeoutSeconds +
                  3));
          async.flushMicrotasks();

          if (isDataLockedFirmware(firmware)) {
            expect(engine.state.firmwareDataLocked, isTrue,
                reason: '50.43 latches firmwareDataLocked on timeout #2');
          }

          // Advance monotonic clock past the 10-minute stuck-strap threshold.
          async.elapse(const Duration(minutes: 11));
          async.flushMicrotasks();

          if (reconnect) {
            // Reconnect drops firmwareDataLocked back to false (as _setPhase does),
            // then first timeout on the fresh link runs _observeStuckStrap BEFORE
            // timeout #2 re-latches firmwareDataLocked.
            engine.debugDropLink();
            async.flushMicrotasks();
            expect(engine.state.firmwareDataLocked, isFalse);
            installLink();
          }

          // Drive one more unanswered SEND_HISTORICAL_DATA past the 0x16 floor + timeout #1.
          engine.debugStartHistoricalRefresh();
          async.flushMicrotasks();
          async.elapse(const Duration(
              seconds: kHistoricalSendFloorSeconds +
                  kHistoryFirstStartTimeoutSeconds +
                  2));
          async.flushMicrotasks();

          final timeouts = logs
              .where((l) => l.contains('no answer to SEND_HISTORICAL_DATA'))
              .length;
          expect(timeouts, greaterThanOrEqualTo(3),
              reason: 'all 3 first-start timeouts (2 pre-reconnect + 1 post-reconnect) must fire');

          final opcodes = <int>[];
          for (final raw in frames) {
            final parsed = parseFrame(raw, profile: BandProfile.gen5);
            if (parsed != null && parsed.valid && parsed.inner.length >= 3) {
              opcodes.add(parsed.inner[2]);
            }
          }
          if (isDataLockedFirmware(firmware)) {
            expect(engine.state.strapNeedsReboot, isFalse,
                reason: '50.43 band with 0 data chunks must never trip stuck-strap');
          } else {
            expect(engine.state.strapNeedsReboot, isTrue,
                reason: 'non-locked band must still trip stuck-strap after >10 min');
          }
          return opcodes;
        }

        final lockedOps =
            runScenario(firmware: '50.43.2.0', reconnect: true);
        expect(lockedOps, isNot(contains(Cmd.setClock)),
            reason: 'no defensive SET_CLOCK loop on 50.43 across reconnect');

        final unlockedOps =
            runScenario(firmware: '41.16.1.0', reconnect: true);
        expect(unlockedOps, contains(Cmd.setClock),
            reason: 'control proves the test genuinely exercises StuckStrapDetector');
      });
    });

    test('band prompts on a locked band start no offload and do not hold derivation (16.12.)',
        () async {
      Future<(List<Uint8List>, List<bool>)> prompt({required bool locked}) async {
        final frames = <Uint8List>[];
        final offload = <bool>[];
        final engine = BleEngine(
          onRecord: (_, _) async {},
          onState: (_) {},
          onOffloadState: offload.add,
        );
        engine.debugInstallFakeLink(
          onWrite: (f) async {
            frames.add(f);
            return true;
          },
          band: BandProfile.gen5,
          listening: true,
        );
        engine.state.firmwareDataLocked = locked;
        final inner = Uint8List(12);
        inner[0] = PacketType.event;
        inner[1] = 0x07;
        ByteData.sublistView(inner)
          ..setUint16(2, EventId.highFreqSyncPrompt, Endian.little)
          ..setUint32(4, 1786000000, Endian.little);
        engine.debugReceiveFrame(Frame(inner, true, true), role: 'events');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return (frames, offload);
      }

      final locked = await prompt(locked: true);
      expect(locked.$1, isEmpty);
      expect(locked.$2, isEmpty);
      final open = await prompt(locked: false);
      expect(open.$1, isNotEmpty, reason: 'control: an open band still answers');
    });

    test('requestForegroundSync skips SEND_HISTORICAL_DATA and offload lock once firmwareDataLocked is true',
        () async {
      final frames = <Uint8List>[];
      final offloadTransitions = <bool>[];
      final engine = BleEngine(
        onRecord: (_, _) async {},
        onState: (_) {},
        onOffloadState: offloadTransitions.add,
      );
      engine.debugInstallFakeLink(
        onWrite: (f) async {
          frames.add(f);
          return true;
        },
        band: BandProfile.gen5,
        listening: true,
      );
      engine.state.firmware = '50.43.2.0';
      engine.state.firmwareDataLocked = true;

      final sent = await engine.requestForegroundSync();
      expect(sent, isFalse);
      expect(frames, isEmpty,
          reason: 'locked band must not trigger redundant 0x16 timeouts');
      expect(offloadTransitions, isEmpty,
          reason: 'must not raise offloadActive and block DeriveScheduler');
    });
  });
}
