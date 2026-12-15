// TAKT (Feature 18): Eigenständiger Bereich „Training“ unter Gesundheit.
// Hier liegen alle Gym-Trainingspläne losgelöst vom Workout-Start:
// schnell zwischen Plänen switchen, Übungen sortieren & direkt anpassen,
// per Claude/Diktat neue Pläne anlegen oder mit 1 Tipp direkt starten.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../ui2/activity/catalogue.dart' show exerciseByKey;
import '../../ui2/activity/exercise_picker.dart'
    show ExercisePickMode, showExercisePicker;
import '../../ui2/grammar.dart' show BigButton, Pressable, Surface;
import '../../ui2/screens/workout_screen.dart' show taktStrengthSetupForPlan;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'plan_models.dart';
import 'plan_sheet.dart';
import 'plan_store.dart';

/// Geschätzte Trainingsdauer in Minuten (ca. 40 s Satz + geplante Pause).
int estimatePlanMinutes(TaktWorkoutPlan plan) {
  var totalSec = 0;
  for (final e in plan.exercises) {
    totalSec += e.targetSets * (40 + e.restSec);
  }
  return (totalSec / 60).round().clamp(5, 180);
}

class TaktTrainingTab extends StatefulWidget {
  const TaktTrainingTab({
    super.key,
    this.initialPlans,
    this.onStartPlan,
  });

  /// Optional für Widget-Tests ohne SQLite.
  final List<TaktWorkoutPlan>? initialPlans;

  /// Optionaler Override für Tests beim Tipp auf „Training starten“.
  final Future<void> Function(TaktWorkoutPlan plan)? onStartPlan;

  @override
  State<TaktTrainingTab> createState() => _TaktTrainingTabState();
}

class _TaktTrainingTabState extends State<TaktTrainingTab> {
  List<TaktWorkoutPlan> _plans = const [];
  String? _selectedId;
  int? _expandedExerciseIndex;
  bool _loaded = false;
  bool _starting = false;
  bool _modalOpen = false;
  String? _notice;

  // Serialisiert schnelle Inline-Taps (Sätze/Wdh./Pause/Sortieren) in SQLite.
  Future<void> _writeQueue = Future<void>.value();
  int _suppressRevisionEvents = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialPlans != null) {
      _plans = List<TaktWorkoutPlan>.of(widget.initialPlans!);
      _selectedId = _plans.isEmpty ? null : _plans.first.id;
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
    if (_suppressRevisionEvents > 0) {
      _suppressRevisionEvents--;
      return;
    }
    if (mounted && widget.initialPlans == null) {
      _reload(selectId: _selectedId);
    }
  }

  TaktWorkoutPlan? get _activePlan {
    if (_plans.isEmpty) return null;
    for (final p in _plans) {
      if (p.id == _selectedId) return p;
    }
    return _plans.first;
  }

  Future<void> _reload({String? selectId}) async {
    try {
      final list = await TaktPlanStore.loadAll();
      if (!mounted) return;
      setState(() {
        _plans = list;
        _loaded = true;
        if (selectId != null && list.any((p) => p.id == selectId)) {
          _selectedId = selectId;
        } else if (_selectedId == null ||
            !list.any((p) => p.id == _selectedId)) {
          _selectedId = list.isEmpty ? null : list.first.id;
        }
        final active = _activePlan;
        if (_expandedExerciseIndex != null &&
            (active == null ||
                _expandedExerciseIndex! >= active.exercises.length)) {
          _expandedExerciseIndex = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _applyAndQueueSave(
    TaktWorkoutPlan updated, {
    int? expandedIndex,
    bool updateExpanded = false,
    String? notice,
    bool updateNotice = false,
  }) {
    final withTs = updated.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _plans = [
        for (final p in _plans) p.id == withTs.id ? withTs : p,
      ];
      if (updateExpanded) _expandedExerciseIndex = expandedIndex;
      if (updateNotice) _notice = notice;
    });
    if (widget.initialPlans != null) return;

    _writeQueue = _writeQueue.then((_) async {
      try {
        _suppressRevisionEvents++;
        await TaktPlanStore.save(withTs);
      } catch (_) {
        if (_suppressRevisionEvents > 0) _suppressRevisionEvents--;
        if (!mounted) return;
        setState(() => _notice = 'Änderung konnte nicht gespeichert werden.');
        await _reload(selectId: _selectedId);
      }
    });
  }

  Future<void> _openCreateOrEdit({TaktWorkoutPlan? edit}) async {
    if (_modalOpen) return;
    _modalOpen = true;
    try {
      final saved = await Navigator.of(context).push<List<TaktWorkoutPlan>>(
        MaterialPageRoute(
          builder: (_) => TaktPlanImportScreen(
            initialPlan: edit,
            initialSavedPlans: widget.initialPlans != null ? _plans : null,
          ),
        ),
      );
      if (!mounted) return;
      if (widget.initialPlans != null) {
        if (saved != null && saved.isNotEmpty) {
          setState(() {
            for (final s in saved) {
              final idx = _plans.indexWhere((p) => p.id == s.id);
              if (idx >= 0) {
                _plans[idx] = s;
              } else {
                _plans = [..._plans, s];
              }
            }
            _selectedId = saved.first.id;
            _expandedExerciseIndex = null;
            _notice = null;
          });
        }
        return;
      }
      await _reload(
        selectId: saved != null && saved.isNotEmpty
            ? saved.first.id
            : _selectedId,
      );
    } finally {
      _modalOpen = false;
    }
  }

  Future<void> _duplicateActive() async {
    final active = _activePlan;
    if (active == null || _modalOpen) return;
    _modalOpen = true;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      var copyId = 'plan_${now}_copy';
      var suffix = 2;
      while (_plans.any((p) => p.id == copyId)) {
        copyId = 'plan_${now}_copy_$suffix';
        suffix++;
      }
      final maxOrder = _plans.fold<int>(
        -1,
        (best, p) => math.max(best, p.sortOrder),
      );
      final copy = active.copyWith(
        id: copyId,
        name: '${active.name} (Kopie)',
        sortOrder: maxOrder + 1,
        createdAt: now,
        updatedAt: now,
      );
      if (widget.initialPlans == null) {
        _suppressRevisionEvents++;
        await TaktPlanStore.save(copy);
        if (!mounted) return;
      }
      setState(() {
        _plans = [..._plans, copy];
        _selectedId = copy.id;
        _expandedExerciseIndex = null;
        _notice = 'Kopie „${copy.name}“ erstellt.';
      });
    } catch (_) {
      if (_suppressRevisionEvents > 0) _suppressRevisionEvents--;
      if (mounted) {
        setState(() => _notice = 'Plan konnte nicht dupliziert werden.');
      }
    } finally {
      _modalOpen = false;
    }
  }

  Future<void> _confirmAndDeleteActive() async {
    final active = _activePlan;
    if (active == null || _modalOpen) return;
    _modalOpen = true;
    try {
      final p = P.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: p.card,
          title: Text('Plan löschen?', style: F.t2.copyWith(color: p.ink)),
          content: Text(
            '„${active.name}“ wird dauerhaft entfernt. Deine bisherigen Trainingsdaten bleiben erhalten.',
            style: F.body.copyWith(color: p.ink2),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Abbrechen', style: F.body.copyWith(color: p.ink2)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Löschen', style: F.body.copyWith(color: p.on(C.red))),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      if (widget.initialPlans == null) {
        _suppressRevisionEvents++;
        await TaktPlanStore.delete(active.id);
        if (!mounted) return;
      }
      setState(() {
        _plans = [for (final item in _plans) if (item.id != active.id) item];
        _selectedId = _plans.isEmpty ? null : _plans.first.id;
        _expandedExerciseIndex = null;
        _notice = null;
      });
    } catch (_) {
      if (_suppressRevisionEvents > 0) _suppressRevisionEvents--;
      if (mounted) {
        setState(() => _notice = 'Plan konnte nicht gelöscht werden.');
      }
    } finally {
      _modalOpen = false;
    }
  }

  Future<void> _startActivePlan() async {
    final active = _activePlan;
    if (active == null || _starting || _modalOpen) return;
    if (widget.onStartPlan != null) {
      await widget.onStartPlan!(active);
      return;
    }
    AppState? app;
    try {
      app = context.read<AppState>();
    } catch (_) {
      return;
    }
    setState(() => _starting = true);
    try {
      final setup = await taktStrengthSetupForPlan(app, active);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => setup),
      );
      if (!mounted) return;
      if (widget.initialPlans == null) {
        await _reload(selectId: _selectedId);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _notice = 'Training konnte gerade nicht geöffnet werden.');
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _moveExercise(int from, int delta) {
    final active = _activePlan;
    if (active == null) return;
    final to = from + delta;
    if (to < 0 || to >= active.exercises.length) return;
    final next = List<PlanExercise>.of(active.exercises);
    final item = next.removeAt(from);
    next.insert(to, item);
    int? nextExpanded = _expandedExerciseIndex;
    if (_expandedExerciseIndex == from) {
      nextExpanded = to;
    } else if (_expandedExerciseIndex == to) {
      nextExpanded = from;
    }
    _applyAndQueueSave(
      active.copyWith(exercises: next),
      expandedIndex: nextExpanded,
      updateExpanded: true,
    );
  }

  void _updateExercise(int index, PlanExercise updated) {
    final active = _activePlan;
    if (active == null || index < 0 || index >= active.exercises.length) return;
    final next = List<PlanExercise>.of(active.exercises);
    next[index] = updated;
    _applyAndQueueSave(active.copyWith(exercises: next));
  }

  void _removeExercise(int index) {
    final active = _activePlan;
    if (active == null || index < 0 || index >= active.exercises.length) return;
    if (active.exercises.length <= 1) {
      setState(() => _notice =
          'Ein Plan braucht mindestens eine Übung — sonst kannst du den Plan löschen.');
      return;
    }
    final next = List<PlanExercise>.of(active.exercises)..removeAt(index);
    int? nextExpanded = _expandedExerciseIndex;
    if (_expandedExerciseIndex == index) {
      nextExpanded = null;
    } else if (_expandedExerciseIndex != null && _expandedExerciseIndex! > index) {
      nextExpanded = _expandedExerciseIndex! - 1;
    }
    _applyAndQueueSave(
      active.copyWith(exercises: next),
      expandedIndex: nextExpanded,
      updateExpanded: true,
      notice: null,
      updateNotice: true,
    );
  }

  Future<void> _addExerciseInline() async {
    final initialActive = _activePlan;
    if (initialActive == null || _modalOpen) return;
    _modalOpen = true;
    try {
      final initialKeys = {
        for (final e in initialActive.exercises) e.exerciseKey,
      };
      final picked = await showExercisePicker(
        context,
        mode: ExercisePickMode.add,
        selectedKeys: initialKeys,
      );
      if (picked == null || !mounted) return;
      // Plan frisch nach ID auflösen, falls er sich inzwischen geändert hat.
      final current =
          _plans.where((p) => p.id == initialActive.id).firstOrNull;
      if (current == null) return;
      final existing = {for (final e in current.exercises) e.exerciseKey};
      if (existing.contains(picked)) {
        setState(() =>
            _notice = 'Diese Übung ist in „${current.name}“ schon drin.');
        return;
      }
      final def = exerciseByKey(picked);
      final lang = Localizations.localeOf(context).languageCode;
      final added = PlanExercise(
        exerciseKey: picked,
        label: def?.labelFor(lang) ?? picked,
      );
      _applyAndQueueSave(
        current.copyWith(exercises: [...current.exercises, added]),
        notice: null,
        updateNotice: true,
      );
    } finally {
      _modalOpen = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);
    final active = _activePlan;

    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: S.x8),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (active == null) {
      return _buildEmpty(c, p, accent);
    }

    final estMin = estimatePlanMinutes(active);
    final goalSuffix = (active.goal != null && active.goal!.isNotEmpty)
        ? ' · ${active.goal!}'
        : '';

    return Column(
      key: const ValueKey('takt-training-tab'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Schneller Plan-Switcher + „+ Neu“
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _plans.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                _SwitcherChip(
                  key: ValueKey('takt-training-switch-$i-${_plans[i].id}'),
                  label: _plans[i].name,
                  selected: _plans[i].id == active.id,
                  accent: accent,
                  onTap: () => setState(() {
                    _selectedId = _plans[i].id;
                    _expandedExerciseIndex = null;
                    _notice = null;
                  }),
                ),
              ],
              const SizedBox(width: S.x2),
              _SwitcherChip(
                key: const ValueKey('takt-training-new-plan'),
                label: '+ Neu / Claude',
                selected: false,
                accent: accent,
                dashedHint: true,
                onTap: () => _openCreateOrEdit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: S.x4),

        if (_notice != null) ...[
          Surface(
            color: accent.withValues(alpha: 0.12),
            child: StripeDodge(
              line: true,
              child: Text(
                _notice!,
                style: F.cap.copyWith(color: p.ink, height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: S.x3),
        ],

        // 2. Aktiver Plan im Fokus (Hero-Karte + Start & Schnellaktionen)
        Surface(
          key: ValueKey('takt-training-active-${active.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  active.name,
                  style: F.t2.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(height: S.x1),
              StripeDodge(
                line: true,
                child: Text(
                  '${active.exercises.length} Übungen · ${active.totalSets} Sätze · ca. $estMin min$goalSuffix',
                  style: F.cap.copyWith(color: p.ink2),
                ),
              ),
              if (active.notes != null && active.notes!.isNotEmpty) ...[
                const SizedBox(height: S.x2),
                StripeDodge(
                  line: true,
                  child: Text(
                    active.notes!,
                    style: F.cap.copyWith(color: p.ink3, height: 1.4),
                  ),
                ),
              ],
              const SizedBox(height: S.x4),
              BigButton(
                _starting ? 'Wird geöffnet…' : 'Training starten',
                icon: LucideIcons.play,
                color: C.orange,
                onTap: _starting ? null : _startActivePlan,
              ),
              const SizedBox(height: S.x3),
              Wrap(
                spacing: S.x2,
                runSpacing: S.x2,
                children: [
                  _ActionPill(
                    key: const ValueKey('takt-training-edit-btn'),
                    icon: LucideIcons.pencil,
                    label: 'Bearbeiten',
                    onTap: () => _openCreateOrEdit(edit: active),
                  ),
                  _ActionPill(
                    key: const ValueKey('takt-training-dup-btn'),
                    icon: LucideIcons.copy,
                    label: 'Duplizieren',
                    onTap: _duplicateActive,
                  ),
                  _ActionPill(
                    key: const ValueKey('takt-training-del-btn'),
                    icon: LucideIcons.trash2,
                    label: 'Löschen',
                    danger: true,
                    onTap: _confirmAndDeleteActive,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: S.x4),

        // 3. Übungsliste (direkt antippbar zum schnellen Anpassen & Sortieren)
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  'Übungen im Plan',
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 2),
              StripeDodge(
                line: true,
                child: Text(
                  'Antippen zum Anpassen von Sätzen, Wdh., Pause oder Reihenfolge.',
                  style: F.over.copyWith(color: p.ink3),
                ),
              ),
              const SizedBox(height: S.x2),
              for (var i = 0; i < active.exercises.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.line),
                _TrainingExerciseTile(
                  key: ValueKey(
                      'takt-training-ex-$i-${active.exercises[i].exerciseKey}'),
                  index: i,
                  total: active.exercises.length,
                  exercise: active.exercises[i],
                  expanded: _expandedExerciseIndex == i,
                  accent: accent,
                  onToggle: () => setState(() {
                    _expandedExerciseIndex =
                        _expandedExerciseIndex == i ? null : i;
                  }),
                  onMoveUp: i > 0 ? () => _moveExercise(i, -1) : null,
                  onMoveDown: i < active.exercises.length - 1
                      ? () => _moveExercise(i, 1)
                      : null,
                  onChanged: (updated) => _updateExercise(i, updated),
                  onRemove: () => _removeExercise(i),
                ),
              ],
              const SizedBox(height: S.x3),
              Pressable(
                key: const ValueKey('takt-training-add-ex'),
                onTap: _addExerciseInline,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.plus, size: 15, color: accent),
                      const SizedBox(width: S.x1),
                      Flexible(
                        child: Text(
                          'Übung hinzufügen',
                          style: F.cap.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext c, P p, Color accent) => Surface(
        key: const ValueKey('takt-training-empty'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.dumbbell, size: 20, color: accent),
                const SizedBox(width: S.x2),
                Expanded(
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      'Deine Trainingspläne',
                      style: F.t2.copyWith(color: p.ink),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.x2),
            StripeDodge(
              line: true,
              child: Text(
                'Hier kannst du deine Gym-Pläne verwalten, direkt anpassen oder per Diktat & Claude erstellen — komplett losgelöst vom Workout-Start.',
                style: F.body.copyWith(color: p.ink2, height: 1.45),
              ),
            ),
            const SizedBox(height: S.x4),
            BigButton(
              'Plan anlegen',
              icon: LucideIcons.sparkles,
              color: C.orange,
              onTap: () => _openCreateOrEdit(),
            ),
          ],
        ),
      );
}

class _SwitcherChip extends StatelessWidget {
  const _SwitcherChip({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.dashedHint = false,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final bool dashedHint;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.18)
              : (dashedHint ? accent.withValues(alpha: 0.08) : p.card),
          borderRadius: R.rSm,
          border: Border.all(
            color: selected || dashedHint ? accent : p.line,
          ),
        ),
        child: Text(
          label,
          style: F.cap.copyWith(
            color: selected || dashedHint ? accent : p.ink2,
            fontWeight: selected || dashedHint ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final fg = danger ? p.on(C.red) : p.ink2;
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: 6),
        decoration: BoxDecoration(
          color: p.card2,
          borderRadius: R.rSm,
          border: Border.all(color: p.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.over.copyWith(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrainingExerciseTile extends StatelessWidget {
  const _TrainingExerciseTile({
    super.key,
    required this.index,
    required this.total,
    required this.exercise,
    required this.expanded,
    required this.accent,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final int total;
  final PlanExercise exercise;
  final bool expanded;
  final Color accent;
  final VoidCallback onToggle;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final ValueChanged<PlanExercise> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lang = Localizations.localeOf(c).languageCode;
    final name = exercise.label.trim().isNotEmpty
        ? exercise.label.trim()
        : (exerciseByKey(exercise.exerciseKey)?.labelFor(lang) ??
            exercise.exerciseKey);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${index + 1}.',
                  style: F.cap.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: S.x2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StripeDodge(
                        line: true,
                        child: Text(
                          name,
                          style: F.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        child: Text(
                          '${exercise.targetSummary} · ${exercise.restSec} s Pause'
                          '${exercise.targetKg != null ? ' · ${exercise.targetKg!.toStringAsFixed(exercise.targetKg! % 1 == 0 ? 0 : 1)} kg' : ''}',
                          style: F.over.copyWith(color: p.ink2),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        exercise.isCatalogExercise
                            ? 'Auto-Rep-Profil'
                            : 'Eigene Übung',
                        style: F.over.copyWith(
                          color: exercise.isCatalogExercise
                              ? p.on(C.green)
                              : p.ink3,
                        ),
                      ),
                      if (exercise.note != null && exercise.note!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        StripeDodge(
                          line: true,
                          child: Text(
                            exercise.note!,
                            style: F.over.copyWith(color: p.ink3),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: S.x2),
                Icon(
                  expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 16,
                  color: p.ink3,
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: S.x3),
            child: Wrap(
              spacing: S.x2,
              runSpacing: S.x2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _InlineStepper(
                  label: 'Sätze',
                  minusSemantic: 'Weniger Sätze',
                  plusSemantic: 'Mehr Sätze',
                  onMinus: () => onChanged(
                    exercise.copyWith(
                      targetSets: (exercise.targetSets - 1).clamp(1, 20),
                    ),
                  ),
                  onPlus: () => onChanged(
                    exercise.copyWith(
                      targetSets: (exercise.targetSets + 1).clamp(1, 20),
                    ),
                  ),
                ),
                _InlineStepper(
                  label: 'Wdh.',
                  minusSemantic: 'Weniger Wiederholungen',
                  plusSemantic: 'Mehr Wiederholungen',
                  onMinus: () {
                    final lo = (exercise.repMin - 1).clamp(1, 200);
                    final hi = (exercise.repMax - 1).clamp(lo, 200);
                    onChanged(exercise.copyWith(repMin: lo, repMax: hi));
                  },
                  onPlus: () {
                    final lo = (exercise.repMin + 1).clamp(1, 200);
                    final hi = (exercise.repMax + 1).clamp(lo, 200);
                    onChanged(exercise.copyWith(repMin: lo, repMax: hi));
                  },
                ),
                _InlineStepper(
                  label: 'Pause',
                  minusSemantic: 'Kürzere Pause',
                  plusSemantic: 'Längere Pause',
                  onMinus: () => onChanged(
                    exercise.copyWith(
                      restSec: (exercise.restSec - 15).clamp(15, 600),
                    ),
                  ),
                  onPlus: () => onChanged(
                    exercise.copyWith(
                      restSec: (exercise.restSec + 15).clamp(15, 600),
                    ),
                  ),
                ),
                if (onMoveUp != null)
                  Pressable(
                    semanticLabel: 'Übung nach oben',
                    onTap: onMoveUp,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(LucideIcons.arrowUp, size: 15, color: p.ink2),
                    ),
                  ),
                if (onMoveDown != null)
                  Pressable(
                    semanticLabel: 'Übung nach unten',
                    onTap: onMoveDown,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child:
                          Icon(LucideIcons.arrowDown, size: 15, color: p.ink2),
                    ),
                  ),
                Pressable(
                  semanticLabel: 'Übung entfernen',
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(LucideIcons.trash2, size: 15, color: p.on(C.red)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _InlineStepper extends StatelessWidget {
  const _InlineStepper({
    required this.label,
    required this.minusSemantic,
    required this.plusSemantic,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String minusSemantic;
  final String plusSemantic;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.card2,
        borderRadius: R.rSm,
        border: Border.all(color: p.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pressable(
            semanticLabel: minusSemantic,
            onTap: onMinus,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(LucideIcons.minus, size: 13, color: p.ink2),
            ),
          ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.over.copyWith(color: p.ink2),
            ),
          ),
          Pressable(
            semanticLabel: plusSemantic,
            onTap: onPlus,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(LucideIcons.plus, size: 13, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}
