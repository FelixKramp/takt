// Feature 19: Karte „Vier Wochen“ im Körperalter-Screen (WO4–WO7, WO9).
// Zeigt Wochensatz, vier Kennzahlenblöcke (Strain, Schlaf, Ruhepuls, HRV) mit
// Wochenbalken, Zahl und Kalenderwoche sowie optionalem Basis-Modus-Hinweis.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/decimal_text.dart' show displayFixed;
import '../../ui2/grammar.dart' show Surface;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'week_overview.dart';

/// Karte „Vier Wochen“ (WO4–WO7, WO9).
/// Zeigt einen kompakten Ladezustand, solange [overview] noch null ist und
/// [loading] true ist, ohne den umgebenden Screen zu blockieren.
class TaktFourWeeksCard extends StatelessWidget {
  const TaktFourWeeksCard({
    super.key,
    required this.overview,
    this.loading = false,
  });

  final WeekOverview? overview;
  final bool loading;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final blue = p.dark ? Pult.blueOnDark : Pult.blue;
    final orange = Pult.orangeFor(p.dark);

    return Surface(
      key: const ValueKey('takt-body-age-weeks-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            de ? 'Vier Wochen' : 'Four weeks',
            style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: S.x2),
          if (loading && overview == null)
            Text(
              de ? 'Wochen werden geladen …' : 'Loading weeks …',
              key: const ValueKey('takt-weeks-loading'),
              style: F.cap.copyWith(color: p.ink3),
            )
          else if (overview == null || !overview!.hasAnyValue)
            Text(
              de
                  ? 'Noch keine abgeschlossenen Tage in den letzten vier Wochen.'
                  : 'No finished days in the last four weeks yet.',
              key: const ValueKey('takt-weeks-empty'),
              style: F.cap.copyWith(color: p.ink3),
            )
          else ...[
            if (overview!.sentence(de) case final s?) ...[
              Text(
                s,
                key: const ValueKey('takt-weeks-sentence'),
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: S.x3),
            ],
            _MetricsGrid(
              weeks: overview!.weeks,
              de: de,
              p: p,
              blue: blue,
              orange: orange,
            ),
            if (overview!.hasModeTransition) ...[
              const SizedBox(height: S.x3),
              Text(
                de
                    ? '* Basis-Modus (nur Puls/HRV) – mit Voll-Wochen nur bedingt vergleichbar.'
                    : '* Basic mode (HR/HRV only) – not directly comparable with full weeks.',
                key: const ValueKey('takt-weeks-basis-note'),
                style: F.over.copyWith(color: p.ink2),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MetricsGrid extends StatelessWidget {
  const _MetricsGrid({
    required this.weeks,
    required this.de,
    required this.p,
    required this.blue,
    required this.orange,
  });

  final List<WeekBucket> weeks;
  final bool de;
  final P p;
  final Color blue;
  final Color orange;

  static String _fmtSleep(double hours) {
    final totalMin = (hours * 60).round();
    final h = totalMin ~/ 60;
    final m = (totalMin % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext c) {
    final scale = MediaQuery.textScalerOf(c).scale(1.0);
    final tiles = [
      _MetricBarsTile(
        key: const ValueKey('takt-weeks-metric-strain'),
        title: 'Strain',
        unit: '',
        weeks: weeks,
        de: de,
        p: p,
        activeColor: p.ink,
        valueOf: (w) => w.strain,
        format: (v) => displayFixed(v, 1),
      ),
      _MetricBarsTile(
        key: const ValueKey('takt-weeks-metric-sleep'),
        title: de ? 'Schlaf' : 'Sleep',
        unit: de ? 'Std.' : 'h',
        weeks: weeks,
        de: de,
        p: p,
        activeColor: blue,
        valueOf: (w) => w.sleepHours,
        format: _fmtSleep,
      ),
      _MetricBarsTile(
        key: const ValueKey('takt-weeks-metric-rhr'),
        title: de ? 'Ruhepuls' : 'Resting HR',
        unit: 'bpm',
        weeks: weeks,
        de: de,
        p: p,
        activeColor: orange,
        valueOf: (w) => w.rhr,
        format: (v) => '${v.round()}',
        narrowRange: true,
      ),
      _MetricBarsTile(
        key: const ValueKey('takt-weeks-metric-hrv'),
        title: 'HRV',
        unit: 'ms',
        weeks: weeks,
        de: de,
        p: p,
        activeColor: orange,
        valueOf: (w) => w.rmssd,
        format: (v) => '${v.round()}',
      ),
    ];

    return LayoutBuilder(
      builder: (c, box) {
        final twoCols = box.maxWidth >= 460 && scale < 1.35;
        if (!twoCols) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(height: S.x3),
                tiles[i],
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tiles[0]),
                const SizedBox(width: S.x3),
                Expanded(child: tiles[1]),
              ],
            ),
            const SizedBox(height: S.x3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tiles[2]),
                const SizedBox(width: S.x3),
                Expanded(child: tiles[3]),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _MetricBarsTile extends StatelessWidget {
  const _MetricBarsTile({
    super.key,
    required this.title,
    required this.unit,
    required this.weeks,
    required this.de,
    required this.p,
    required this.activeColor,
    required this.valueOf,
    required this.format,
    this.narrowRange = false,
  });

  final String title;
  final String unit;
  final List<WeekBucket> weeks;
  final bool de;
  final P p;
  final Color activeColor;
  final double? Function(WeekBucket) valueOf;
  final String Function(double) format;
  final bool narrowRange;

  @override
  Widget build(BuildContext c) {
    final vals = [for (final w in weeks) ?valueOf(w)];
    final maxVal = vals.isEmpty ? 1.0 : vals.reduce(math.max);
    final minVal = vals.isEmpty ? 0.0 : vals.reduce(math.min);
    final barGray = p.ink3.withValues(alpha: 0.38);
    final basisAccent = Pult.orangeFor(p.dark);
    final basisBorderForCurrent =
        activeColor == basisAccent ? p.ink : basisAccent;

    double fraction(double v) {
      if (maxVal <= 0) return 0.2;
      if (narrowRange && maxVal > minVal) {
        final floor = math.max(0.0, minVal * 0.85);
        final span = maxVal - floor;
        if (span > 0) return ((v - floor) / span).clamp(0.22, 1.0);
      }
      return (v / maxVal).clamp(0.18, 1.0);
    }

    return Container(
      padding: const EdgeInsets.all(S.x3),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rSm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.over.copyWith(
                    color: p.ink2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: S.x1),
                Text(unit, style: F.over.copyWith(color: p.ink3)),
              ],
            ],
          ),
          const SizedBox(height: S.x2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < weeks.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                Expanded(
                  child: _WeekBarColumn(
                    week: weeks[i],
                    value: valueOf(weeks[i]),
                    formatted: valueOf(weeks[i]) == null
                        ? '–'
                        : format(valueOf(weeks[i])!),
                    barFraction: valueOf(weeks[i]) == null
                        ? null
                        : fraction(valueOf(weeks[i])!),
                    barColor: weeks[i].isCurrent ? activeColor : barGray,
                    basisBorder: weeks[i].markedBasisMode
                        ? (weeks[i].isCurrent
                            ? basisBorderForCurrent
                            : basisAccent)
                        : null,
                    de: de,
                    p: p,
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

class _WeekBarColumn extends StatelessWidget {
  const _WeekBarColumn({
    required this.week,
    required this.value,
    required this.formatted,
    required this.barFraction,
    required this.barColor,
    required this.basisBorder,
    required this.de,
    required this.p,
  });

  final WeekBucket week;
  final double? value;
  final String formatted;
  final double? barFraction;
  final Color barColor;
  final Color? basisBorder;
  final bool de;
  final P p;

  @override
  Widget build(BuildContext c) {
    const maxBarHeight = 36.0;
    final kwText = '${week.weekLabel(de)}${week.markedBasisMode ? '*' : ''}';
    final semantic = de
        ? '${week.weekLabel(true)}: ${value == null ? 'kein Wert' : formatted}'
            '${week.markedBasisMode ? ', Basis-Modus' : ''}'
        : '${week.weekLabel(false)}: ${value == null ? 'no data' : formatted}'
            '${week.markedBasisMode ? ', basic mode' : ''}';

    return Semantics(
      label: semantic,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StripeDodge(
            line: true,
            child: Text(
              formatted,
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: F.over.copyWith(
                color: value == null
                    ? p.ink3
                    : (week.isCurrent ? p.ink : p.ink2),
                fontWeight: week.isCurrent ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: S.x1),
          SizedBox(
            height: maxBarHeight,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: barFraction == null
                  ? Container(
                      height: 2,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: p.line,
                        borderRadius: R.rPill,
                      ),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 44),
                      child: Container(
                        height: math.max(6.0, maxBarHeight * barFraction!),
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: barColor,
                          borderRadius: R.rSm,
                          border: basisBorder == null
                              ? null
                              : Border.all(color: basisBorder!, width: 1.4),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: S.x1),
          StripeDodge(
            line: true,
            child: Text(
              kwText,
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: F.over.copyWith(
                color: week.isCurrent ? p.ink : p.ink3,
                fontWeight: week.isCurrent ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
