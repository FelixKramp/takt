// TAKT (Feature 18): Auswahl gespeicherter Gym-Trainingspläne direkt im
// Krafttraining-Setup (`ActivitySetup`, sobald `Track.sets`).

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ui2/grammar.dart' show Pressable, Surface;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'plan_models.dart';
import 'plan_sheet.dart';
import 'plan_store.dart';

class TaktPlanSetupSection extends StatefulWidget {
  const TaktPlanSetupSection({
    super.key,
    required this.selected,
    required this.onChanged,
    this.initialPlans,
  });

  final TaktWorkoutPlan? selected;
  final ValueChanged<TaktWorkoutPlan?> onChanged;

  /// Optional für Widget-Tests ohne SQLite.
  final List<TaktWorkoutPlan>? initialPlans;

  @override
  State<TaktPlanSetupSection> createState() => _TaktPlanSetupSectionState();
}

class _TaktPlanSetupSectionState extends State<TaktPlanSetupSection> {
  List<TaktWorkoutPlan> _plans = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialPlans != null) {
      _plans = List<TaktWorkoutPlan>.of(widget.initialPlans!);
      _loaded = true;
    } else {
      TaktPlanStore.revision.addListener(_onStoreRevision);
      _reload();
    }
  }

  @override
  void dispose() {
    if (widget.initialPlans == null) {
      TaktPlanStore.revision.removeListener(_onStoreRevision);
    }
    super.dispose();
  }

  void _onStoreRevision() {
    if (mounted && widget.initialPlans == null) {
      _reload();
    }
  }

  Future<void> _reload({String? selectId}) async {
    try {
      final list = await TaktPlanStore.loadAll();
      if (!mounted) return;
      setState(() {
        _plans = list;
        _loaded = true;
      });
      if (selectId != null) {
        final match = list.where((p) => p.id == selectId).firstOrNull;
        widget.onChanged(match);
      } else if (widget.selected != null) {
        // Gegen SQLite abgleichen (bearbeitete Pläne aktualisieren, gelöschte abwählen).
        final match = list.where((p) => p.id == widget.selected!.id).firstOrNull;
        if (match == null) {
          widget.onChanged(null);
        } else if (match.updatedAt != widget.selected!.updatedAt ||
            match.name != widget.selected!.name ||
            match.exercises.length != widget.selected!.exercises.length) {
          widget.onChanged(match);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _openCreateOrImport({TaktWorkoutPlan? edit}) async {
    final saved = await Navigator.of(context).push<List<TaktWorkoutPlan>>(
      MaterialPageRoute(
        builder: (_) => TaktPlanImportScreen(initialPlan: edit),
      ),
    );
    if (!mounted) return;
    if (widget.initialPlans != null) {
      if (saved == null || saved.isEmpty) return;
      setState(() {
        for (final s in saved) {
          final idx = _plans.indexWhere((p) => p.id == s.id);
          if (idx >= 0) {
            _plans[idx] = s;
          } else {
            _plans = [..._plans, s];
          }
        }
      });
      widget.onChanged(saved.first);
    } else {
      await _reload(
        selectId: saved != null && saved.isNotEmpty ? saved.first.id : null,
      );
    }
  }

  Future<void> _deletePlan(TaktWorkoutPlan plan) async {
    if (widget.initialPlans == null) {
      await TaktPlanStore.delete(plan.id);
    }
    if (!mounted) return;
    setState(() {
      _plans = [for (final p in _plans) if (p.id != plan.id) p];
    });
    if (widget.selected?.id == plan.id) {
      widget.onChanged(null);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);

    return Surface(
      key: const ValueKey('takt-plan-setup-section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.clipboardList, size: 16, color: accent),
              const SizedBox(width: S.x2),
              Expanded(
                child: StripeDodge(
                  line: true,
                  child: Text(
                    'Trainingsplan',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F.body.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Pressable(
            key: const ValueKey('takt-plan-new-btn'),
            onTap: () => _openCreateOrImport(),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: S.x3,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: R.rSm,
                border: Border.all(color: accent),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.sparkles, size: 13, color: accent),
                  const SizedBox(width: 5),
                  Flexible(
                    child: StripeDodge(
                      line: true,
                      child: Text(
                        'Plan / Claude',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.over.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          _PlanOptionTile(
            key: const ValueKey('takt-plan-option-free'),
            title: 'Freies Training',
            subtitle: 'Übungen flexibel im Workout wählen',
            selected: widget.selected == null,
            accent: accent,
            onTap: () => widget.onChanged(null),
          ),
          if (_loaded && _plans.isEmpty) ...[
            const SizedBox(height: S.x2),
            StripeDodge(
              line: true,
              child: Text(
                'Noch kein Plan gespeichert — tippe auf „Plan / Claude“, um einen einzusprechen oder erstellen zu lassen.',
                style: F.cap.copyWith(color: p.ink3, height: 1.4),
              ),
            ),
          ],
          for (final plan in _plans) ...[
            const SizedBox(height: S.x2),
            _PlanOptionTile(
              key: ValueKey('takt-plan-option-${plan.id}'),
              title: plan.name,
              subtitle:
                  '${plan.exercises.length} Übungen · ${plan.totalSets} Sätze'
                  '${plan.goal != null ? ' · ${plan.goal}' : ''}',
              selected: widget.selected?.id == plan.id,
              accent: accent,
              onTap: () => widget.onChanged(plan),
              onEdit: () => _openCreateOrImport(edit: plan),
              onDelete: () => _deletePlan(plan),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanOptionTile extends StatelessWidget {
  const _PlanOptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2 + 2),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.12) : p.card2,
          borderRadius: R.rSm,
          border: Border.all(color: selected ? accent : p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  selected ? LucideIcons.circleCheck : LucideIcons.circle,
                  size: 18,
                  color: selected ? accent : p.ink3,
                ),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StripeDodge(
                        line: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: F.body.copyWith(
                            color: p.ink,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        child: Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: F.over.copyWith(color: p.ink3),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (onEdit != null || onDelete != null) ...[
              const SizedBox(height: S.x1),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onEdit != null)
                    Pressable(
                      semanticLabel: 'Plan bearbeiten',
                      onTap: onEdit,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(LucideIcons.pencil, size: 15, color: p.ink2),
                      ),
                    ),
                  if (onDelete != null)
                    Pressable(
                      semanticLabel: 'Plan löschen',
                      onTap: onDelete,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(LucideIcons.trash2, size: 15, color: p.ink3),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
