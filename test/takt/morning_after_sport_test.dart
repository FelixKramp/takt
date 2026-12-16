// Morgen nach Abendsport (16.12.): Der Nachtpuls bleibt erhöht, die Nacht wurde
// im Basis-Modus (nur Puls) erst abends erkannt, und die Eingabe von Hand war
// morgens nicht erreichbar. Alle Werte hier sind erfunden.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Puls je Sekunde, relativ zu Mitternacht: ruhiger Tag, Training am Abend,
/// Nacht 01:00 bis 07:30 knapp über der alten Grenze.
int sportHr(int s) {
  final wave = (3 * math.sin(s / 700.0)).round();
  if (s >= 3600 && s < 27000) return 64 + (wave * 0.7).round();
  if (s >= -12600 && s < -9000) return 150 + wave; // 20:30–21:30 Training
  if (s >= -9000 && s < 3600) return 90 + wave; // Ausklang
  if (s >= 27000) return 88 + wave; // wach
  return (s ~/ 3600).isEven ? 69 + wave : 80 + wave; // Tag
}

Substrate hrOnly(DateTime midnight, int fromS, int toS, int Function(int) f) {
  final mid = midnight.millisecondsSinceEpoch ~/ 1000;
  final n = toS - fromS;
  final z = List<double>.filled(n, 0), i0 = List<int>.filled(n, 0);
  return Substrate(
    tsSec: [for (var i = 0; i < n; i++) mid + fromS + i],
    hr: [for (var i = 0; i < n; i++) f(fromS + i)],
    rrTsMs: const [], rrMs: const [],
    ax: z, ay: z, az: z,
    spo2Red: i0, spo2Ir: i0, skinTemp: i0, skinContact: i0,
    deviceFamily: 'gen5',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mid = DateTime(2026, 12, 10);

  group('Nacht nach Abendsport', () {
    test('ist schon um 8 Uhr da und deckt die ganze Nacht ab', () {
      final day = calendarDays(hrOnly(mid, -43200, 8 * 3600, sportHr),
              allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isTrue);
      final w = day.sleep.window!;
      final m = mid.millisecondsSinceEpoch;
      expect((w.onsetMs! - m) / 3600000, closeTo(1.0, 0.25));
      expect((w.offsetMs! - m) / 3600000, closeTo(7.5, 0.25));
      expect(day.sleepSource, 'auto_fallback');
    });

    test('das Fenster bleibt über den Tag gleich', () {
      ({double on, double off}) at(int hour) {
        final w = calendarDays(hrOnly(mid, -43200, hour * 3600, sportHr),
                allowHrOnlySleep: true)
            .firstWhere((d) => d.date == '2026-12-10')
            .sleep
            .window!;
        return (on: w.onsetMs! / 60000, off: w.offsetMs! / 60000);
      }

      final early = at(8), late = at(16);
      expect(late.on, closeTo(early.on, 10));
      expect(late.off, closeTo(early.off, 10));
    });

    Substrate day0(int from, int to, int Function(int) f) => hrOnly(mid, from, to, f);
    bool slept(Substrate s) => calendarDays(s, allowHrOnlySleep: true)
        .firstWhere((d) => d.date == '2026-12-10')
        .hasSleep;

    test('Training bei lückenhaftem Vortag macht Wachsein nicht zu Schlaf', () {
      // Band erst ab 19:45, davon über eine Stunde Training, dann wach.
      for (final min in [60, 75]) {
        int hr(int s) {
          if (s < -12600) return 72;
          if (s < -12600 + min * 60) return 150;
          if (s < -3600) return 90;
          return 77 + (2 * math.sin(s / 800.0)).round();
        }
        for (final h in [6, 8, 16]) {
          expect(slept(day0(-15300, h * 3600, hr)), isFalse, reason: '$min min, $h Uhr');
        }
      }
    });

    test('viel Training am vollen Vortag hebt die Grenze nicht über den Wachpuls', () {
      int hr(int s) {
        if (s >= -7200) return 76 + (2 * math.sin(s / 800.0)).round();
        return (s ~/ 1800) % 3 == 0 ? 75 : 140;
      }
      expect(slept(day0(-43200, 9 * 3600, hr)), isFalse);
    });

    test('Abend auf dem Sofa ohne getragene Nacht wird nicht zur Nacht von heute', () {
      // Nacht ohne Band (Lücke), ab 19:30 ruhig bis Mitternacht.
      int hr(int s) => s >= 70200 ? 66 : sportHr(s);
      final a = day0(-43200, 0, sportHr);
      for (final end in [82800, 86400]) {
        final b = day0(9 * 3600, end, hr);
        final n = a.length + b.length;
        final z = List<double>.filled(n, 0), i0 = List<int>.filled(n, 0);
        final s = Substrate(
          tsSec: [...a.tsSec, ...b.tsSec], hr: [...a.hr, ...b.hr],
          rrTsMs: const [], rrMs: const [], ax: z, ay: z, az: z,
          spo2Red: i0, spo2Ir: i0, skinTemp: i0, skinContact: i0,
          deviceFamily: 'gen5',
        );
        expect(slept(s), isFalse, reason: 'Ende $end');
      }
    });

    test('ein ruhiger Abend wird kurz nach Mitternacht nicht zur Nacht', () {
      // 19:30–02:00 auf dem Sofa: unter der lockeren, über der strengen Grenze.
      int sofa(int s) => s >= -16200
          ? 64 + (2 * math.sin(s / 700.0)).round()
          : sportHr(s);
      final day = calendarDays(hrOnly(mid, -43200, 2 * 3600, sofa),
              allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isFalse);
    });

    test('eine durchwachte Nacht wird dadurch nicht zu Schlaf', () {
      int awake(int s) =>
          (s >= 0 && s < 27000 ? 76 : 80) + (4 * math.sin(s / 800.0)).round();
      final day = calendarDays(hrOnly(mid, -43200, 9 * 3600, awake),
              allowHrOnlySleep: true)
          .firstWhere((d) => d.date == '2026-12-10');
      expect(day.hasSleep, isFalse);
    });
  });

  group('Von Hand eingetragene Zeiten im Basis-Modus', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'takt_morning_after_sport_test.db';
    });
    Future<void> wipe() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(
          p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    }

    setUp(wipe);
    tearDownAll(wipe);

    test('ergeben sofort Schlaf, Ruhepuls und HRV', () async {
      final now = DateTime.now();
      final today = todayLabel(now);
      final m0 = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
      // Puls ohne jede Absenkung: die Automatik findet hier nichts.
      await LocalDb.commitStandardHrBatch([
        for (var s = -7200; s < 9 * 3600; s++)
          Sample(tsEpoch: m0 + s, counter: 0, hr: 70, rrIntervalsMs: [
            857 + (45 * math.sin(2 * math.pi * s / 5.0)).round(),
          ]),
      ], deviceFamily: 'gen5');
      const profile =
          Profile(ageYears: 18, sex: 'male', weightKg: 75, heightCm: 180);
      final repo = LocalRepositoryImpl(getProfileMap: () => {});
      final engine = DerivationEngine(log: (_) {});
      await engine.run(profile, heavy: true, force: true);
      expect((await repo.getDaySleepV2(today))['duration_min'], isNull);

      await LocalDb.putSleepOverride(
          dayId: today, onsetTs: m0 + 3600, offsetTs: m0 + 27000, source: 'manual');
      await engine.runDays(profile, {today}, force: true);

      final sleep = await repo.getDaySleepV2(today);
      expect(sleep['sleep_source'], 'manual');
      expect((sleep['duration_min'] as num).toDouble(), closeTo(390, 2));
      final row = await LocalDb.dayResult(today);
      expect(row?['rhr'], isNotNull);
      expect(row?['rmssd'], isNotNull);
    });
  });
}
