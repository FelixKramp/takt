// Wasser- & Koffein-Schnelltracker als zwei getrennte Karten für den Heute-Screen.
// Speichern direkt in `journal_metric` unter den eingebauten Schlüsseln
// `water_ml` und `caffeine_mg` (inkl. Uhrzeit der letzten Dosis), sodass
// Backups, Export und Schlaf-Korrelationen ohne extra Tabelle mitlaufen.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/db.dart' show LocalDb;
import '../../data/journal_fields.dart' show JournalMetricValue;
import '../../state/clock_format.dart' show formatClockMinute;
import '../../state/prefs.dart';
import '../../ui2/grammar.dart' show Pressable, Surface;
import '../../ui2/revision.dart';
import '../../ui2/theme.dart';
import '../now.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';

const _kWaterGoalKey = 'takt.water.goal_ml';
const List<int> kWaterPresetsMl = [250, 500, 750];
const List<int> kWaterGoalsMl = [2000, 2500, 3000, 3500];
const int kDefaultWaterGoalMl = 2500;
const int kMaxWaterMl = 6000;
const int kMaxCaffeineMg = 1000;

class CaffeinePreset {
  const CaffeinePreset({
    required this.key,
    required this.labelDe,
    required this.labelEn,
    required this.subDe,
    required this.subEn,
    required this.mg,
  });

  final String key;
  final String labelDe;
  final String labelEn;
  final String subDe;
  final String subEn;
  final int mg;

  String label(bool de) => de ? labelDe : labelEn;
  String sub(bool de) => de ? subDe : subEn;
}

const List<CaffeinePreset> kCaffeinePresets = [
  CaffeinePreset(
    key: 'coffee',
    labelDe: 'Kaffee',
    labelEn: 'Coffee',
    subDe: 'Tasse',
    subEn: 'Cup',
    mg: 95,
  ),
  CaffeinePreset(
    key: 'espresso',
    labelDe: 'Espresso',
    labelEn: 'Espresso',
    subDe: 'Shot',
    subEn: 'Shot',
    mg: 65,
  ),
  CaffeinePreset(
    key: 'cola',
    labelDe: 'Cola',
    labelEn: 'Cola',
    subDe: '0,33 l',
    subEn: '330 ml',
    mg: 35,
  ),
  CaffeinePreset(
    key: 'redbull',
    labelDe: 'Red Bull',
    labelEn: 'Red Bull',
    subDe: '0,25 l',
    subEn: '250 ml',
    mg: 80,
  ),
];

/// Formatiert eine Wassermenge kompakt: unter 1 l in ml, ab 1 l in Litern
/// (mit zwei Nachkommastellen nur bei Viertellitern wie 1,25 l).
String formatWaterAmount(int ml, bool de) {
  if (ml < 1000) return '$ml ml';
  final liters = ml / 1000.0;
  final decimals = (ml % 250 == 0 && ml % 500 != 0) ? 2 : 1;
  final raw = liters.toStringAsFixed(decimals);
  final numStr = de ? raw.replaceAll('.', ',') : raw;
  return de ? '$numStr l' : '$numStr L';
}

/// Gemeinsame koaleszierende Schreib-Kette für `journal_metric`, damit schnelle
/// Tipps auf Wasser und Koffein sich weder überschreiben noch unnötige
/// Transaktionen aufstauen.
final Map<(String, String), JournalMetricValue?> _pendingMetrics = {};
Future<void>? _metricFlush;

Future<void> _writeSingleMetric(
  String day,
  String field,
  JournalMetricValue? value,
) {
  _pendingMetrics[(day, field)] = value;
  return _metricFlush ??= _drainMetricQueue();
}

Future<void> _drainMetricQueue() async {
  try {
    while (_pendingMetrics.isNotEmpty) {
      final batch = Map<(String, String), JournalMetricValue?>.of(_pendingMetrics);
      _pendingMetrics.clear();
      final byDay = <String, Map<String, JournalMetricValue?>>{};
      for (final e in batch.entries) {
        (byDay[e.key.$1] ??= {})[e.key.$2] = e.value;
      }
      for (final entry in byDay.entries) {
        try {
          final existing = await LocalDb.journalMetricsForDay(entry.key);
          final updated = Map<String, JournalMetricValue>.of(existing);
          for (final f in entry.value.entries) {
            if (f.value != null && f.value!.value > 0) {
              updated[f.key] = f.value!;
            } else {
              updated.remove(f.key);
            }
          }
          await LocalDb.putJournalMetrics(entry.key, updated);
        } catch (_) {}
      }
    }
  } finally {
    _metricFlush = null;
  }
}

/// Wartet in Tests auf alle ausstehenden Wasser-/Koffein-Schreibvorgänge.
@visibleForTesting
Future<void> flushIntakeWrites() async {
  while (_metricFlush != null || _pendingMetrics.isNotEmpty) {
    await (_metricFlush ?? _drainMetricQueue());
  }
}

/// Eigenständige Karte zum 1-Tap-Wasser-Tracking am gezeigten Tag.
class TaktWaterCard extends StatefulWidget {
  const TaktWaterCard({super.key, required this.day});

  final String day;

  @override
  State<TaktWaterCard> createState() => _TaktWaterCardState();
}

class _TaktWaterCardState extends State<TaktWaterCard> with RevisionReload {
  int _waterMl = 0;
  int _waterGoalMl = kDefaultWaterGoalMl;
  final List<int> _undo = [];

  @override
  void initState() {
    super.initState();
    _waterGoalMl = _readGoal();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant TaktWaterCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) {
      _undo.clear();
      unawaited(_load());
    }
  }

  @override
  void reload() => unawaited(_load());

  int _readGoal() {
    final v = Prefs.getInt(_kWaterGoalKey, kDefaultWaterGoalMl);
    return kWaterGoalsMl.contains(v) ? v : kDefaultWaterGoalMl;
  }

  Future<void> _load() async {
    final token = beginRead(#water);
    try {
      final metrics = await LocalDb.journalMetricsForDay(widget.day);
      if (!stillNewest(#water, token)) return;
      setState(() {
        _waterMl = (metrics['water_ml']?.value ?? 0).round().clamp(0, kMaxWaterMl);
        _waterGoalMl = _readGoal();
      });
    } catch (_) {}
  }

  void _add(int deltaMl) {
    HapticFeedback.lightImpact();
    final next = (_waterMl + deltaMl).clamp(0, kMaxWaterMl);
    final applied = next - _waterMl;
    if (applied <= 0) return;
    beginRead(#water);
    _undo.add(applied);
    setState(() => _waterMl = next);
    unawaited(_writeSingleMetric(widget.day, 'water_ml', JournalMetricValue(next.toDouble())));
  }

  void _undoLast() {
    if (_waterMl <= 0) return;
    HapticFeedback.selectionClick();
    beginRead(#water);
    final step = _undo.isNotEmpty ? _undo.removeLast() : 250;
    final next = (_waterMl - step).clamp(0, kMaxWaterMl);
    setState(() => _waterMl = next);
    unawaited(_writeSingleMetric(
      widget.day,
      'water_ml',
      next > 0 ? JournalMetricValue(next.toDouble()) : null,
    ));
  }

  void _cycleGoal() {
    HapticFeedback.selectionClick();
    final idx = kWaterGoalsMl.indexOf(_waterGoalMl);
    final next = kWaterGoalsMl[(idx + 1) % kWaterGoalsMl.length];
    Prefs.setInt(_kWaterGoalKey, next);
    setState(() => _waterGoalMl = next);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final accent = p.dark ? Pult.blueOnDark : Pult.blue;
    final frac = (_waterMl / _waterGoalMl).clamp(0.0, 1.0);

    return Surface(
      key: const ValueKey('takt-water-card'),
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.droplets, size: 17, color: accent),
              const SizedBox(width: S.x2),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: S.x2,
                  runSpacing: 4,
                  children: [
                    Text(
                      de ? 'Wasser' : 'Water',
                      style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                    ),
                    Pressable(
                      key: const ValueKey('takt-water-goal'),
                      onTap: _cycleGoal,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: R.rPill,
                          border: Border.all(color: p.line),
                        ),
                        child: StripeDodge(
                          line: true,
                          child: Text(
                            '${de ? 'Ziel' : 'Goal'} ${formatWaterAmount(_waterGoalMl, de)}',
                            style: F.over.copyWith(color: p.ink2),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: S.x2),
              if (_waterMl > 0) ...[
                Pressable(
                  key: const ValueKey('takt-water-undo'),
                  onTap: _undoLast,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(LucideIcons.undo2, size: 15, color: p.ink3),
                  ),
                ),
                const SizedBox(width: S.x1),
              ],
              StripeDodge(
                line: true,
                align: 1,
                child: Text(
                  formatWaterAmount(_waterMl, de),
                  key: const ValueKey('takt-water-total'),
                  style: Pult.digits(22, _waterMl >= _waterGoalMl ? p.on(C.green) : p.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          ClipRRect(
            borderRadius: R.rPill,
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 6,
              backgroundColor: p.track,
              valueColor: AlwaysStoppedAnimation<Color>(
                _waterMl >= _waterGoalMl ? C.green : accent,
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          Row(
            children: [
              for (var i = 0; i < kWaterPresetsMl.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                Expanded(
                  child: _QuickAddButton(
                    key: ValueKey('takt-water-add-${kWaterPresetsMl[i]}'),
                    title: '+${kWaterPresetsMl[i]} ml',
                    accent: accent,
                    onTap: () => _add(kWaterPresetsMl[i]),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Eigenständige Karte zum 1-Tap-Koffein-Tracking am gezeigten Tag.
class TaktCaffeineCard extends StatefulWidget {
  const TaktCaffeineCard({
    super.key,
    required this.day,
    this.isToday = true,
  });

  final String day;
  final bool isToday;

  @override
  State<TaktCaffeineCard> createState() => _TaktCaffeineCardState();
}

class _TaktCaffeineCardState extends State<TaktCaffeineCard> with RevisionReload {
  int _caffeineMg = 0;
  int? _caffeineAtMin;
  final List<({int mg, int? prevAtMin})> _undo = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant TaktCaffeineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) {
      _undo.clear();
      unawaited(_load());
    }
  }

  @override
  void reload() => unawaited(_load());

  Future<void> _load() async {
    final token = beginRead(#caffeine);
    try {
      final metrics = await LocalDb.journalMetricsForDay(widget.day);
      if (!stillNewest(#caffeine, token)) return;
      setState(() {
        _caffeineMg = (metrics['caffeine_mg']?.value ?? 0).round().clamp(0, kMaxCaffeineMg);
        _caffeineAtMin = _caffeineMg > 0 ? metrics['caffeine_mg']?.atMinuteOfDay : null;
      });
    } catch (_) {}
  }

  void _add(int mg) {
    HapticFeedback.lightImpact();
    final next = (_caffeineMg + mg).clamp(0, kMaxCaffeineMg);
    final applied = next - _caffeineMg;
    if (applied <= 0) return;
    beginRead(#caffeine);
    final now = taktNow();
    final nextAt = widget.isToday ? now.hour * 60 + now.minute : _caffeineAtMin;
    _undo.add((mg: applied, prevAtMin: _caffeineAtMin));
    setState(() {
      _caffeineMg = next;
      _caffeineAtMin = nextAt;
    });
    unawaited(_writeSingleMetric(
      widget.day,
      'caffeine_mg',
      JournalMetricValue(next.toDouble(), atMinuteOfDay: nextAt),
    ));
  }

  void _undoLast() {
    if (_caffeineMg <= 0) return;
    HapticFeedback.selectionClick();
    beginRead(#caffeine);
    var step = 50;
    int? nextAt = _caffeineAtMin;
    if (_undo.isNotEmpty) {
      final last = _undo.removeLast();
      step = last.mg;
      nextAt = last.prevAtMin;
    }
    final next = (_caffeineMg - step).clamp(0, kMaxCaffeineMg);
    if (next == 0) nextAt = null;
    setState(() {
      _caffeineMg = next;
      _caffeineAtMin = nextAt;
    });
    unawaited(_writeSingleMetric(
      widget.day,
      'caffeine_mg',
      next > 0 ? JournalMetricValue(next.toDouble(), atMinuteOfDay: nextAt) : null,
    ));
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final accent = Pult.orangeFor(p.dark);
    final lastTime = _caffeineAtMin != null ? formatClockMinute(_caffeineAtMin!) : null;

    return Surface(
      key: const ValueKey('takt-caffeine-card'),
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.coffee, size: 17, color: accent),
              const SizedBox(width: S.x2),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: S.x2,
                  runSpacing: 2,
                  children: [
                    Text(
                      de ? 'Koffein' : 'Caffeine',
                      style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                    ),
                    if (lastTime != null)
                      StripeDodge(
                        line: true,
                        child: Text(
                          de ? 'zuletzt $lastTime' : 'last $lastTime',
                          key: const ValueKey('takt-caffeine-last'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: F.over.copyWith(color: p.ink3),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: S.x2),
              if (_caffeineMg > 0) ...[
                Pressable(
                  key: const ValueKey('takt-caffeine-undo'),
                  onTap: _undoLast,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(LucideIcons.undo2, size: 15, color: p.ink3),
                  ),
                ),
                const SizedBox(width: S.x1),
              ],
              StripeDodge(
                line: true,
                align: 1,
                child: Text(
                  '$_caffeineMg mg',
                  key: const ValueKey('takt-caffeine-total'),
                  style: Pult.digits(22, _caffeineMg >= 400 ? Pult.orangeFor(p.dark) : p.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          Row(
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                Expanded(
                  child: _QuickAddButton(
                    key: ValueKey('takt-caffeine-add-${kCaffeinePresets[i].key}'),
                    title: kCaffeinePresets[i].label(de),
                    subtitle: '${kCaffeinePresets[i].sub(de)} · ${kCaffeinePresets[i].mg} mg',
                    accent: accent,
                    onTap: () => _add(kCaffeinePresets[i].mg),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              for (var i = 2; i < 4; i++) ...[
                if (i > 2) const SizedBox(width: S.x2),
                Expanded(
                  child: _QuickAddButton(
                    key: ValueKey('takt-caffeine-add-${kCaffeinePresets[i].key}'),
                    title: kCaffeinePresets[i].label(de),
                    subtitle: '${kCaffeinePresets[i].sub(de)} · ${kCaffeinePresets[i].mg} mg',
                    accent: accent,
                    onTap: () => _add(kCaffeinePresets[i].mg),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickAddButton extends StatelessWidget {
  const _QuickAddButton({
    super.key,
    required this.title,
    this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x2 + 1),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: R.rSm,
          border: Border.all(color: p.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            StripeDodge(
              line: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(
                  color: subtitle == null ? accent : p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 1),
              StripeDodge(
                line: true,
                child: Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.over.copyWith(color: p.ink2),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
