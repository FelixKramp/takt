// TAKT (Feature 18): Schlanke Persistenz-Schicht für Gym-Trainingspläne.

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../data/db.dart';
import 'plan_models.dart';

class TaktPlanStore {
  const TaktPlanStore._();

  /// Steigt bei jeder Änderung an `takt_workout_plan`, damit offene Screens
  /// (z. B. Gesundheit → Training im IndexedStack) automatisch aktualisieren.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<List<TaktWorkoutPlan>> loadAll() async {
    final rows = await LocalDb.loadTaktWorkoutPlans();
    return [
      for (final row in rows) ?TaktWorkoutPlan.fromDbRow(row),
    ];
  }

  static Future<void> save(TaktWorkoutPlan plan) async {
    await LocalDb.saveTaktWorkoutPlan(plan.toDbRow());
    revision.value++;
  }

  static Future<void> saveAll(List<TaktWorkoutPlan> plans) async {
    for (final p in plans) {
      await LocalDb.saveTaktWorkoutPlan(p.toDbRow());
    }
    if (plans.isNotEmpty) revision.value++;
  }

  static Future<void> delete(String id) async {
    await LocalDb.deleteTaktWorkoutPlan(id);
    revision.value++;
  }
}
