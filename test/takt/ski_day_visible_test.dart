// Feature 25, A3 – Ein Trainingstag ohne Band bleibt in „Heute“ erreichbar.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/takt/today/activity_items.dart';
import 'package:openstrap_edge/takt/today/wake_day.dart';

import '../support/app_state_workout_harness.dart';

const _db = 'takt_ski_day_visible.db';

/// Kein Band: Was das Band messen würde, fehlt. Trainings kommen aus der Datenbank.
class _NoBandRepo extends LocalRepository {
  @override
  Future<List<String>> availableDays() => LocalDb.availableDayIds();
  @override
  Future<List<String>> sessionDays() => LocalDb.sessionDayIds();
  @override
  Future<Map<String, dynamic>> getToday() async => const {};
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
  @override
  Future<Map<String, dynamic>> getDayOverview(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayStrain(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDaySteps(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      const {};
}

Future<int> _session(String id, DateTime start,
    {String type = 'skiing', String status = 'done'}) async {
  final s = start.millisecondsSinceEpoch ~/ 1000;
  await LocalDb.putSession({
    'id': id,
    'start_ts': s,
    'end_ts': status == 'live' ? null : s + 6 * 3600,
    'type': type,
    'status': status,
    'source': 'manual',
    'created_at': s * 1000,
  });
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => workoutDbSetUp(_db));
  tearDown(() => workoutDbTearDown(_db));

  final now = DateTime(2027, 1, 2, 10);
  final yesterday = dayLabelOf(DateTime(2027, 1, 1));

  test('A3: gestern Ski ohne Band, heute nichts: der Tag steht im Schalter, '
      'Band-Werte fehlen statt geschätzt zu sein', () async {
    final start = await _session('ski1', DateTime(2027, 1, 1, 9, 30));
    final repo = _NoBandRepo();
    final today = await loadTaktDay(repo, now: now);
    expect(today.availableDays, [dayLabelOf(now), yesterday]);
    expect(today.dayId, dayLabelOf(now));

    final day = await loadTaktDay(repo, selectedDay: yesterday, now: now);
    expect(day.dayId, yesterday);
    for (final m in [
      day.data.sleepMin, day.data.readiness, day.data.rhr, day.data.strain,
      day.data.steps, day.hrv,
    ]) {
      expect(m.value, isNull);
    }
    expect(day.strainPeak, isNull);
    final items = todayActivities(
      [{'id': 'ski1', 'type': 'skiing', 'status': 'done', 'start_ts': start}],
      DateTime.parse(day.dayId),
      fromSec: day.window.fromSec,
      toSec: day.window.toSec,
    );
    expect(items.single.id, 'ski1');
  });

  test('A3: gilt für jede Sportart, ein laufendes Training zählt noch nicht',
      () async {
    await _session('w1', DateTime(2026, 12, 20, 18), type: 'strength');
    await _session('w2', DateTime(2026, 11, 3, 7), type: 'running');
    await _session('w3', DateTime(2026, 11, 3, 19), type: 'yoga');
    await _session('w4', DateTime(2026, 12, 1, 7), status: 'live');
    final d = await loadTaktDay(_NoBandRepo(), now: now);
    expect(d.availableDays, ['2027-01-02', '2026-12-20', '2026-11-03']);
  });
}
