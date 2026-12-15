// TAKT (Feature 18): Kompakte Plan-Leiste im Live-Krafttraining.
// Frei springbar (Gerät besetzt -> einfach nächste Übung antippen), zeigt
// Satz-Fortschritt je Übung, Ziel-Bereich und Technik-Hinweis.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ui2/activity/catalogue.dart' show exerciseByKey;
import '../../ui2/grammar.dart' show Pressable, Surface;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'plan_models.dart';

class TaktPlanLiveBar extends StatelessWidget {
  const TaktPlanLiveBar({
    super.key,
    required this.plan,
    required this.activeKey,
    required this.completedSetsByKey,
    required this.onSelectExercise,
  });

  final TaktWorkoutPlan plan;
  final String activeKey;
  final Map<String, int> completedSetsByKey;
  final ValueChanged<String> onSelectExercise;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lang = Localizations.localeOf(c).languageCode;
    final totalTarget = plan.totalSets;
    final uniqueKeys = {for (final e in plan.exercises) e.exerciseKey};
    final totalDone = uniqueKeys.fold<int>(
      0,
      (sum, k) => sum + (completedSetsByKey[k] ?? 0),
    );
    final activeEx = plan.exerciseForKey(activeKey);
    final accent = Pult.orangeFor(p.dark);

    return Surface(
      key: const ValueKey('takt-plan-live-bar'),
      pad: const EdgeInsets.all(S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.listChecks, size: 15, color: accent),
              const SizedBox(width: S.x2),
              Expanded(
                child: StripeDodge(
                  line: true,
                  child: Text(
                    plan.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: S.x2),
              Flexible(
                child: StripeDodge(
                  line: true,
                  child: Text(
                    '$totalDone / $totalTarget Sätze',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.over.copyWith(
                      color: totalDone >= totalTarget && totalTarget > 0
                          ? p.on(C.green)
                          : p.ink2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2 + 2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < plan.exercises.length; i++) ...[
                  if (i > 0) const SizedBox(width: S.x2),
                  _ExercisePill(
                    key: ValueKey('takt-plan-pill-$i-${plan.exercises[i].exerciseKey}'),
                    exercise: plan.exercises[i],
                    displayName: _labelFor(plan.exercises[i], lang),
                    done: completedSetsByKey[plan.exercises[i].exerciseKey] ?? 0,
                    active: plan.exercises[i].exerciseKey == activeKey,
                    accent: accent,
                    onTap: () => onSelectExercise(plan.exercises[i].exerciseKey),
                  ),
                ],
              ],
            ),
          ),
          if (activeEx != null) ...[
            const SizedBox(height: S.x2 + 2),
            Wrap(
              spacing: S.x3,
              runSpacing: S.x1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StripeDodge(
                  line: true,
                  child: Text(
                    'Ziel ${activeEx.targetSummary}',
                    style: F.cap.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                StripeDodge(
                  line: true,
                  child: Text(
                    'Pause ${activeEx.restSec} s',
                    style: F.cap.copyWith(color: p.ink2),
                  ),
                ),
                if (activeEx.note != null && activeEx.note!.isNotEmpty)
                  StripeDodge(
                    line: true,
                    child: Text(
                      activeEx.note!,
                      style: F.cap.copyWith(color: p.ink3),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _labelFor(PlanExercise e, String lang) {
    if (e.label.trim().isNotEmpty) return e.label.trim();
    return exerciseByKey(e.exerciseKey)?.labelFor(lang) ?? e.exerciseKey;
  }
}

class _ExercisePill extends StatelessWidget {
  const _ExercisePill({
    super.key,
    required this.exercise,
    required this.displayName,
    required this.done,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final PlanExercise exercise;
  final String displayName;
  final int done;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final finished = done >= exercise.targetSets;
    final borderColor = active
        ? accent
        : (finished ? p.on(C.green).withValues(alpha: 0.6) : p.line);
    final bgColor = active
        ? accent.withValues(alpha: 0.16)
        : (finished ? p.on(C.green).withValues(alpha: 0.10) : p.card2);
    final textColor = active
        ? p.ink
        : (finished ? p.on(C.green) : p.ink2);

    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: 6),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: R.rSm,
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (finished) ...[
              Icon(LucideIcons.check, size: 13, color: p.on(C.green)),
              const SizedBox(width: 4),
            ],
            StripeDodge(
              line: true,
              child: Text(
                displayName,
                style: F.cap.copyWith(
                  color: textColor,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: S.x2),
            StripeDodge(
              line: true,
              child: Text(
                '$done/${exercise.targetSets}',
                style: F.over.copyWith(
                  color: active ? accent : p.ink3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
