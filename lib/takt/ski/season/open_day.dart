// Feature 25 – Einen Skitag öffnen, wie Heute es mit jedem Training macht.
import 'package:flutter/material.dart';

import '../../../ui2/activity/summary.dart' show ActivitySummary;
import '../../../ui2/screens/log_workout.dart' show appOf;
import '../../../ui2/screens/workout_screen.dart' show taktWorkoutResult;
import '../../look.dart';
import 'season_text.dart';

Future<void> openSkiDay(BuildContext c, String sessionId) async {
  final app = appOf(c);
  final nav = Navigator.of(c);
  final messenger = ScaffoldMessenger.maybeOf(c);
  final failed = SkiDayText.of(c).cannotOpen;
  Widget? page;
  try {
    final r = app == null ? null : await taktWorkoutResult(app, sessionId);
    if (r != null) {
      double? weight;
      try {
        weight =
            ((await app!.repo?.getProfile())?['weight_kg'] as num?)?.toDouble();
      } catch (_) {
        // Ohne Gewicht fehlt nur der Kaloriensatz.
      }
      page = ActivitySummary(r, weightKg: weight);
    }
  } catch (_) {
    // Unten gemeldet.
  }
  if (page == null) {
    messenger?.showSnackBar(SnackBar(content: Text(failed)));
    return;
  }
  if (!nav.mounted) return;
  await nav.push(
      MaterialPageRoute<void>(builder: (_) => TaktLook(child: page!)));
}
