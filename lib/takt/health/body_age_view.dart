// Feature 10: Karte und Detailansicht des Körperalters im Takt-Design
// (K1–K6, Spec: docs/features/10-koerperalter/spec.md).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/decimal_text.dart' show displayFixed;
import '../../ui2/charts.dart' show AxisSpec;
import '../../ui2/grammar.dart' show ChartFrame, Pressable, Section, Surface;
import '../../ui2/profile/profile.dart' show openProfile;
import '../../ui2/screens/home_screen.dart' show go, pad, repoOf;
import '../../ui2/theme.dart';
import '../claude/claude_screen.dart' show TaktClaudeScreen;
import '../detail/value_card.dart';
import '../header.dart';
import '../look.dart';
import '../now.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import '../takt_text.dart';
import 'body_age.dart';
import 'body_age_order.dart';
import 'body_age_radar.dart';
import 'body_age_weeks.dart';
import 'week_overview.dart';

String formatSignedYears(double years, bool de, {bool short = false}) {
  final absVal = years.abs();
  if (absVal < 0.05) {
    final z = de ? '0,0' : '0.0';
    return short ? '±$z ${de ? 'J.' : 'y'}' : (de ? '±$z Jahre' : '±$z years');
  }
  final sign = years < 0 ? '−' : '+';
  final numStr = displayFixed(absVal, 1);
  return short
      ? '$sign$numStr ${de ? 'J.' : 'y'}'
      : (de ? '$sign$numStr Jahre' : '$sign$numStr years');
}

/// Formatiert das Alterungstempo (z.B. „0,85×“ oder „2,10×“).
String formatPaceOfAging(double pace, bool de) {
  final numStr = displayFixed(pace, 2);
  return '$numStr×';
}

/// Kurze Erklärung des Alterungstempos (z.B. „15% langsamer als normal“).
String paceDescription(double pace, bool de) {
  final pct = ((pace - 1.0) * 100).round();
  if (pct.abs() <= 2) {
    return de ? 'Normales Tempo (1:1)' : 'Normal pace (1:1)';
  }
  if (pct < 0) {
    final absPct = pct.abs();
    return de
        ? '$absPct% langsamer als normal'
        : '$absPct% slower than normal';
  } else {
    return de
        ? '$pct% schneller als normal'
        : '$pct% faster than normal';
  }
}

/// Ampelfarbe für das Alterungstempo: grün bei < 0.98, orange bei > 1.02.
Color paceStatusColor(double pace, P p) {
  if (pace < 0.98) return p.on(C.green);
  if (pace > 1.02) return Pult.orangeFor(p.dark);
  return p.ink2;
}

/// Kompakte Karte für das Körperalter oben im Gesundheit-Tab.
/// Tippen öffnet [TaktBodyAgeDetail] (oder das Profil, wenn das Alter fehlt).
class TaktBodyAgeCard extends StatelessWidget {
  const TaktBodyAgeCard({
    super.key,
    required this.snapshot,
    this.onOpenProfile,
  });

  final BodyAgeSnapshot snapshot;
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final title = de ? 'Körperalter' : 'Body age';
    final t = TaktText.of(c);

    // Randfall Spec: Kein Alter im Profil hinterlegt -> Hinweis mit Weg zum Profil.
    if (!snapshot.hasAge) {
      return TaktLook(
        child: Surface(
          key: const ValueKey('takt-body-age-missing-age'),
          onTap: onOpenProfile ?? () => openProfile(c),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: S.x1),
                  StripeDodge(
                    line: true,
                    child: Text(
                      de
                          ? 'Alter im Profil eintragen, um das Körperalter zu berechnen.'
                          : 'Add your age in Profile to calculate your body age.',
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ]),
        ),
      );
    }

    // K4: Unter 14 Tagen erscheint „noch X Tage“ statt einer Zahl.
    if (!snapshot.hasEnoughDays) {
      final rem = snapshot.missingDays;
      final waitText = de
          ? (rem == 1 ? 'Noch 1 Tag bis zum Körperalter' : 'Noch $rem Tage bis zum Körperalter')
          : (rem == 1 ? '1 more day needed' : '$rem more days needed');
      return TaktLook(
        child: Surface(
          key: const ValueKey('takt-body-age-calibrating'),
          onTap: () => go(c, TaktLook(child: TaktBodyAgeDetail(snapshot: snapshot))),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: S.x1),
                  StripeDodge(
                    line: true,
                    child: Text(
                      '$waitText (${snapshot.dataDays}/$kBodyAgeMinDays)',
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ]),
        ),
      );
    }

    // K4: Mindestens ein Faktor braucht einen Messwert, sonst gibt es kein Ergebnis.
    if (!snapshot.hasFactors) {
      return TaktLook(
        child: Surface(
          key: const ValueKey('takt-body-age-no-factors'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: S.x1),
              StripeDodge(
                line: true,
                child: Text(t.bodyAgeNoFactors, style: F.cap.copyWith(color: p.ink2)),
              ),
            ],
          ),
        ),
      );
    }

    // K1: Körperalter mit einer Nachkommastelle und Abweichung zum echten Alter.
    final ageStr = displayFixed(snapshot.bodyAge!, 1);
    final diffStr = formatSignedYears(snapshot.diffYears, de);
    final diffColor = snapshot.diffYears < -0.05
        ? p.on(C.green)
        : snapshot.diffYears > 0.05
            ? Pult.orangeFor(p.dark)
            : p.ink2;
    final prevDelta = snapshot.prevWeekDelta;
    final topFactor = snapshot.topLever;

    return TaktLook(
      child: Surface(
        key: const ValueKey('takt-body-age-card'),
        onTap: () => go(c, TaktLook(child: TaktBodyAgeDetail(snapshot: snapshot))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: F.cap.copyWith(color: p.ink2)),
                      const SizedBox(height: S.x1),
                      StripeDodge(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            ageStr,
                            key: const ValueKey('takt-body-age-value'),
                            style: Pult.digits(40, p.ink),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: S.x3),
                Flexible(
                  flex: 6,
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StripeDodge(
                      line: true,
                      align: 1,
                      child: Text(
                        diffStr,
                        key: const ValueKey('takt-body-age-diff'),
                        style: F.body.copyWith(
                          color: diffColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (snapshot.paceOfAging != null) ...[
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        align: 1,
                        child: Text(
                          '${de ? 'Tempo' : 'Pace'} ${formatPaceOfAging(snapshot.paceOfAging!, de)}',
                          key: const ValueKey('takt-body-age-pace'),
                          style: F.cap.copyWith(
                            color: paceStatusColor(snapshot.paceOfAging!, p),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (prevDelta != null) ...[
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        align: 1,
                        child: Text(
                          de
                              ? '${formatSignedYears(prevDelta, true, short: true)} zur Vorwoche'
                              : '${formatSignedYears(prevDelta, false, short: true)} vs last week',
                          style: F.cap.copyWith(color: p.ink3),
                        ),
                      ),
                    ],
                  ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.x3),
            TaktBodyAgeStrip(snapshot: snapshot),
            if (topFactor != null) ...[
              const SizedBox(height: S.x2),
              Divider(color: p.line, height: 1),
              const SizedBox(height: S.x2),
              Row(children: [
                Expanded(
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      de
                          ? 'Größter Hebel: ${topFactor.label(true)} (bis zu ${formatSignedYears(-topFactor.potentialYears, true, short: true)})'
                          : 'Top lever: ${topFactor.label(false)} (up to ${formatSignedYears(-topFactor.potentialYears, false, short: true)})',
                      style: F.cap.copyWith(color: p.ink2),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
              ]),
            ],
            const SizedBox(height: S.x2),
            Text(
              t.bodyAgeDisclaimer,
              key: const ValueKey('takt-body-age-card-disclaimer'),
              style: F.over.copyWith(color: p.ink3),
            ),
          ],
        ),
      ),
    );
  }
}


/// Detailansicht des Körperalters mit allen sieben Faktoren (K2) und
/// aufklappbarer Studien-Herleitung je Faktor (K3) sowie Wochenüberblick
/// (Feature 19: Faktoren-Radar und Vier Wochen).
class TaktBodyAgeDetail extends StatefulWidget {
  const TaktBodyAgeDetail({
    super.key,
    required this.snapshot,
    this.initialWeeks,
    this.weekLoader,
  });

  final BodyAgeSnapshot snapshot;

  /// Vorab geladene 4-Wochen-Daten (Tests & Bildschirmfotos).
  final WeekOverview? initialWeeks;

  /// Optionaler asynchroner Loader für „Vier Wochen“ (Standard: Repository).
  final Future<WeekOverview> Function()? weekLoader;

  @override
  State<TaktBodyAgeDetail> createState() => _TaktBodyAgeDetailState();
}

class _TaktBodyAgeDetailState extends State<TaktBodyAgeDetail> {
  WeekOverview? _weeks;
  bool _weeksLoading = false;
  bool _hasWeeksSource = false;
  bool _weeksStarted = false;
  final Set<String> _openFactors = {};
  final Map<String, GlobalKey> _factorKeys = {};

  @override
  void initState() {
    super.initState();
    _weeks = widget.initialWeeks;
    if (_weeks != null) _hasWeeksSource = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_weeksStarted || _weeks != null) return;
    _weeksStarted = true;
    _startWeeksLoad();
  }

  void _startWeeksLoad() {
    Future<WeekOverview> Function()? loader = widget.weekLoader;
    if (loader == null) {
      try {
        final repo = repoOf(context);
        if (repo == null) return;
        final now = taktNow();
        loader = () => loadWeekOverview(repo, now: now);
      } catch (_) {
        // Isolierte Tests ohne AppState-Provider: kein Loader, kein Fehler.
        return;
      }
    }
    _hasWeeksSource = true;
    _weeksLoading = true;
    Future<WeekOverview>.sync(loader).then((loaded) {
      if (!mounted) return;
      setState(() {
        _weeks = loaded;
        _weeksLoading = false;
      });
    }).catchError((_) {
      if (!mounted) return;
      setState(() {
        _weeksLoading = false;
      });
    });
  }

  void _focusFactor(String factorKey) {
    if (BodyAgeOrder.hidden.value.contains(BodyAgeSection.factors)) return;
    setState(() => _openFactors.add(factorKey));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _factorKeys[factorKey]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: motion(context, Motion.base),
        alignment: 0.15,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final s = widget.snapshot;
    final t = TaktText.of(c);
    final radar = computeRadar(s);

    final refAgeStr = s.exactAge != null ? displayFixed(s.exactAge!, 1) : '${s.realAge}';
    final subLines = <String>[
      if (s.ready)
        de
            ? '${formatSignedYears(s.diffYears, true)} gegenüber $refAgeStr Jahren'
            : '${formatSignedYears(s.diffYears, false)} vs age $refAgeStr',
      if (s.ready && s.prevWeekDelta != null)
        de
            ? '${formatSignedYears(s.prevWeekDelta!, true, short: true)} zur Vorwoche'
            : '${formatSignedYears(s.prevWeekDelta!, false, short: true)} vs last week',
      if (s.ready && s.prevWeekDelta == null)
        de ? '30-Tage-Schnitt' : '30-day average',
      if (s.ready) t.bodyAgeWeekNote,
    ];

    final whyNotReady = !s.hasAge
        ? (de
            ? 'Trage dein Alter im Profil ein, um das Körperalter zu berechnen.'
            : 'Add your age in Profile to calculate your body age.')
        : (!s.hasEnoughDays
            ? (de
                ? 'Noch ${s.missingDays} Tage bis zum Körperalter (${s.dataDays}/$kBodyAgeMinDays Tage in den letzten 30 Tagen).'
                : '${s.missingDays} more days needed (${s.dataDays}/$kBodyAgeMinDays days in the last 30 days).')
            : (!s.hasFactors ? t.bodyAgeNoFactors : null));

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: pad,
          children: [
            TaktHeader(de ? 'körperalter' : 'body age', back: true),
            const SizedBox(height: S.x2),
            TaktValueCard(
              value: s.ready ? displayFixed(s.bodyAge!, 1) : null,
              unit: de ? 'Jahre' : 'years',
              when: subLines.isEmpty ? null : subLines.join('\n'),
              why: whyNotReady,
            ),
            if (s.ready) ...[
              const SizedBox(height: S.x3),
              Surface(
                key: const ValueKey('takt-body-age-corridor-card'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kBodyAgeTargetCorridor
                          ? (de ? 'Zielkorridor & Einstufung' : 'Target corridor & rating')
                          : (de ? 'Einordnung' : 'Position'),
                      style: F.cap.copyWith(
                        color: p.ink2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: S.x3),
                    TaktBodyAgeStrip(snapshot: s),
                  ],
                ),
              ),
            ],
            ValueListenableBuilder<List<BodyAgeSection>>(
              valueListenable: BodyAgeOrder.current,
              builder: (c, order, _) => ValueListenableBuilder<Set<BodyAgeSection>>(
                valueListenable: BodyAgeOrder.hidden,
                builder: (c, hidden, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final id in normalizeBodyAgeOrder(order))
                      if (!hidden.contains(id))
                        ...switch (id) {
                          BodyAgeSection.pace => [
                              if (s.ready && s.paceOfAging != null) ...[
                                const SizedBox(height: S.x3),
                                Surface(
                                  key: const ValueKey('takt-body-age-pace-card'),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: p.card2,
                                          borderRadius: R.rSm,
                                        ),
                                        child: Icon(
                                          LucideIcons.gauge,
                                          size: 20,
                                          color: paceStatusColor(s.paceOfAging!, p),
                                        ),
                                      ),
                                      const SizedBox(width: S.x3),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    de ? 'Alterungstempo' : 'Pace of aging',
                                                    style: F.body.copyWith(
                                                      color: p.ink,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: S.x2),
                                                Flexible(
                                                  child: StripeDodge(
                                                    line: true,
                                                    align: 1,
                                                    child: Text(
                                                      formatPaceOfAging(s.paceOfAging!, de),
                                                      key: const ValueKey(
                                                          'takt-body-age-detail-pace'),
                                                      style: Pult.digits(
                                                        22,
                                                        paceStatusColor(s.paceOfAging!, p),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            StripeDodge(
                                              line: true,
                                              child: Text(
                                                paceDescription(s.paceOfAging!, de),
                                                style: F.cap.copyWith(color: p.ink2),
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            StripeDodge(
                                              line: true,
                                              child: Text(
                                                t.bodyAgePaceNote,
                                                style: F.over.copyWith(color: p.ink3),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          BodyAgeSection.recent => [
                              if (s.ready &&
                                  s.recentDiffYears != null &&
                                  s.chronologicalAge != null) ...[
                                const SizedBox(height: S.x4),
                                Surface(
                                  key: const ValueKey('takt-body-age-recent-total'),
                                  child: StripeDodge(
                                    line: true,
                                    child: Text(
                                      de
                                          ? 'Letzte 7 Tage: Hältst du sie, läge dein Körperalter bei '
                                              '${displayFixed(s.chronologicalAge! + s.recentDiffYears!, 1)} '
                                              '(30 Tage: ${displayFixed(s.bodyAge!, 1)}).'
                                          : 'Last 7 days: if you keep them up, your body age would be '
                                              '${displayFixed(s.chronologicalAge! + s.recentDiffYears!, 1)} '
                                              '(30 days: ${displayFixed(s.bodyAge!, 1)}).',
                                      style: F.cap.copyWith(
                                          color: p.ink, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          BodyAgeSection.radar => [
                              if (radar != null) ...[
                                const SizedBox(height: S.x3),
                                TaktBodyAgeRadarCard(
                                  data: radar,
                                  onSelectFactor: _focusFactor,
                                ),
                              ],
                            ],
                          BodyAgeSection.weeks => [
                              if (_hasWeeksSource) ...[
                                const SizedBox(height: S.x3),
                                TaktFourWeeksCard(
                                  overview: _weeks,
                                  loading: _weeksLoading,
                                ),
                              ],
                            ],
                          BodyAgeSection.history => [
                              if (s.ready) ...[
                                const SizedBox(height: S.x3),
                                TaktBodyAgeHistoryCard(snapshot: s),
                              ],
                            ],
                          BodyAgeSection.tips => [
                              if (s.ready) ...[
                                const SizedBox(height: S.x3),
                                TaktBodyAgeTipsCard(snapshot: s),
                              ],
                            ],
                          BodyAgeSection.factors => [
                              const SizedBox(height: S.x5),
                              Section(
                                de ? 'Faktoren (letzte 30 Tage)' : 'Factors (last 30 days)',
                                Surface(
                                  pad: const EdgeInsets.symmetric(horizontal: S.x4),
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < s.factors.length; i++) ...[
                                        if (i > 0) Divider(color: p.line, height: 1),
                                        KeyedSubtree(
                                          key: _factorKeys.putIfAbsent(
                                            s.factors[i].key,
                                            GlobalKey.new,
                                          ),
                                          child: _FactorRow(
                                            factor: s.factors[i],
                                            de: de,
                                            showYears: s.ready,
                                            recent: s.recent[s.factors[i].key],
                                            expanded: _openFactors
                                                .contains(s.factors[i].key),
                                            onToggle: () => setState(() {
                                              final k = s.factors[i].key;
                                              if (!_openFactors.remove(k)) {
                                                _openFactors.add(k);
                                              }
                                            }),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          BodyAgeSection.method => [
                              const SizedBox(height: S.x4),
                              Surface(
                                key: const ValueKey('takt-body-age-method'),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    StripeDodge(
                                      line: true,
                                      child: Text(
                                        t.bodyAgeOwnApprox,
                                        key: const ValueKey('takt-body-age-own-approx'),
                                        style: F.cap.copyWith(
                                            color: p.ink2, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    const SizedBox(height: S.x2),
                                    Text(
                                      t.bodyAgeDisclaimer,
                                      key: const ValueKey('takt-body-age-disclaimer'),
                                      style: F.cap.copyWith(
                                          color: p.ink2, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                        },
                    buildBodyAgeArrangeButton(c),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grafischer Zielkorridor für einen einzelnen Lebensstil-Faktor (wie _TaktStrip im Schlaf-Tab):
/// Zeigt den optimalen Bereich (Zielband), den Wertebereich und die Position
/// des Nutzers als Dot.
class _FactorCorridorStrip extends StatelessWidget {
  const _FactorCorridorStrip({required this.factor, required this.de, this.recent});

  final BodyAgeFactor factor;
  final bool de;

  /// Zweiter Punkt (hohl) für die letzten sieben Tage.
  final BodyAgeFactor? recent;

  (double lo, double hi, double bandLo, double bandHi) _bounds() {
    switch (factor.key) {
      case 'sleep_duration':
        return (4.5, 10.5, 7.0, 8.0);
      case 'sleep_regularity':
        return (40.0, 100.0, 75.0, 100.0);
      case 'resting_hr':
        return (40.0, 90.0, 40.0, 58.0);
      case 'steps':
        return (1500.0, 12000.0, 8000.0, 10000.0);
      case 'moderate_activity':
        return (0.0, 300.0, 150.0, 300.0);
      case 'intensive_activity':
        return (0.0, 120.0, 45.0, 120.0);
      case 'strength':
        return (0.0, 90.0, 30.0, 60.0);
      default:
        return (0.0, 100.0, 40.0, 60.0);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final (lo, hi, bandLo, bandHi) = _bounds();
    final span = hi - lo;
    double f(double v) => span <= 0 ? .5 : ((v - lo) / span).clamp(0.0, 1.0);

    final mark = factor.value;
    final hasVal = !factor.absent && mark != null && mark.isFinite;

    final insideOptimal = hasVal && mark >= bandLo && mark <= bandHi;
    final dotColor = insideOptimal
        ? p.on(C.green)
        : (factor.yearsShift > 0.05 ? Pult.orangeFor(p.dark) : p.ink2);

    return LayoutBuilder(
      key: ValueKey('takt-factor-corridor-${factor.key}'),
      builder: (c, box) {
        final w = box.maxWidth;
        final bandLeft = (f(bandLo) * w).toDouble();
        final bandWidth = math.max(6.0, (f(bandHi) - f(bandLo)) * w).toDouble();
        const dot = 14.0;
        final dotLeft = hasVal
            ? (f(mark) * w - dot / 2).clamp(0.0, math.max(0.0, w - dot)).toDouble()
            : 0.0;

        final corridorColor = p.on(C.green).withValues(alpha: 0.22);
        final rv = recent?.value;
        final hasRecent = recent != null && rv != null && rv.isFinite;
        final recentLeft = hasRecent
            ? (f(rv) * w - dot / 2).clamp(0.0, math.max(0.0, w - dot)).toDouble()
            : 0.0;
        final recentColor =
            hasRecent ? _recentColor(p, recent!, factor) : p.ink2;

        return SizedBox(
          height: dot,
          width: w,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: 3,
                width: w,
                height: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.card2,
                    borderRadius: R.rPill,
                  ),
                ),
              ),
              Positioned(
                left: bandLeft.clamp(0.0, w),
                top: 3,
                width: bandWidth.clamp(0.0, math.max(0.0, w - bandLeft)),
                height: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: corridorColor,
                    borderRadius: R.rPill,
                    border: Border.all(
                      color: p.on(C.green).withValues(alpha: 0.35),
                      width: 1,
                    ),
                  ),
                ),
              ),
              if (hasVal && hasRecent) ...[
                // Verbindung vom 30-Tage-Punkt zum 7-Tage-Punkt: die Richtung.
                Positioned(
                  left: math.min(dotLeft, recentLeft) + dot / 2,
                  top: dot / 2 - 1,
                  width: (dotLeft - recentLeft).abs(),
                  height: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: recentColor.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ],
              if (hasRecent)
                Positioned(
                  left: recentLeft,
                  top: 0,
                  width: dot,
                  height: dot,
                  child: Container(
                    key: ValueKey('takt-factor-dot-recent-${factor.key}'),
                    decoration: BoxDecoration(
                      color: p.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: recentColor, width: 2.5),
                    ),
                  ),
                ),
              if (hasVal)
                Positioned(
                  left: dotLeft,
                  top: 0,
                  width: dot,
                  height: dot,
                  child: Container(
                    key: ValueKey('takt-factor-dot-${factor.key}'),
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.card, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: dotColor.withValues(alpha: 0.4),
                          blurRadius: 4,
                          spreadRadius: 0.5,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FactorRow extends StatefulWidget {
  const _FactorRow({
    required this.factor,
    required this.de,
    required this.showYears,
    this.recent,
    this.expanded,
    this.onToggle,
  });

  final BodyAgeFactor factor;
  final bool de;

  /// Im Kalibrierungszustand (<14 Tage) stehen keine Jahre.
  final bool showYears;

  /// Derselbe Faktor, nur aus den letzten sieben Tagen gerechnet. Er steht als
  /// zweiter Punkt auf demselben Balken, ohne Aufklappen.
  final BodyAgeFactor? recent;

  /// Optional von außen gesteuerter Aufklapp-Zustand (z. B. Tipp im Radar).
  final bool? expanded;
  final VoidCallback? onToggle;

  @override
  State<_FactorRow> createState() => _FactorRowState();
}

class _FactorRowState extends State<_FactorRow> {
  bool _localOpen = false;
  bool get _open => widget.expanded ?? _localOpen;

  void _toggle() {
    if (widget.onToggle != null) {
      widget.onToggle!();
    } else {
      setState(() => _localOpen = !_localOpen);
    }
  }

  @override
  Widget build(BuildContext c) {
    final factor = widget.factor;
    final de = widget.de;
    final showYears = widget.showYears;
    final recent = widget.recent;
    final p = P.of(c);
    final shiftStr = factor.absent
        ? (de ? '0,0 J.' : '0.0 y')
        : formatSignedYears(factor.yearsShift, de, short: true);
    final shiftColor = factor.absent
        ? p.ink3
        : factor.yearsShift < -0.05
            ? p.on(C.green)
            : factor.yearsShift > 0.05
                ? Pult.orangeFor(p.dark)
                : p.ink2;
    final r = showYears ? recent : null;

    return Padding(
      key: ValueKey('takt-body-age-factor-${factor.key}'),
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            key: ValueKey('takt-body-age-toggle-${factor.key}'),
            behavior: HitTestBehavior.opaque,
            onTap: r == null ? null : _toggle,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        factor.label(de),
                        style: F.body.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      StripeDodge(
                        line: true,
                        child: Text(
                          de
                              ? '${factor.formattedValue(true)} · Ziel: ${factor.target(true)}'
                              : '${factor.formattedValue(false)} · Target: ${factor.target(false)}',
                          style: F.cap.copyWith(color: p.ink2),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: S.x2),
                if (showYears)
                  StripeDodge(
                    line: true,
                    align: 1,
                    child: Text(
                      shiftStr,
                      style: F.body.copyWith(
                        color: shiftColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (r != null) ...[
                  const SizedBox(width: S.x1),
                  Icon(
                    _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    key: ValueKey('takt-body-age-chevron-${factor.key}'),
                    size: 18,
                    color: p.ink2,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: S.x2),
          _FactorCorridorStrip(factor: factor, recent: r, de: de),
          if (r != null && _open) ...[
            const SizedBox(height: S.x3),
            Container(
              key: ValueKey('takt-body-age-week-${factor.key}'),
              width: double.infinity,
              padding: const EdgeInsets.all(S.x3),
              decoration: BoxDecoration(color: p.card2, borderRadius: R.rSm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    de ? 'Letzte 7 Tage' : 'Last 7 days',
                    style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: S.x2),
                  _WeekLine(
                    key: ValueKey('takt-body-age-recent-${factor.key}'),
                    filled: false,
                    color: _recentColor(p, r, factor),
                    label: de ? '7 Tage' : '7 days',
                    value: r.formattedValue(de),
                    years: formatSignedYears(r.yearsShift, de, short: true),
                    p: p,
                  ),
                  const SizedBox(height: S.x1),
                  _WeekLine(
                    filled: true,
                    color: shiftColor,
                    label: de ? '30 Tage' : '30 days',
                    value: factor.formattedValue(de),
                    years: shiftStr,
                    p: p,
                  ),
                  const SizedBox(height: S.x1),
                  StripeDodge(
                    line: true,
                    child: Text(
                      de ? 'Ziel: ${factor.target(true)}' : 'Target: ${factor.target(false)}',
                      style: F.over.copyWith(color: p.ink3),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (showYears && factor.capped) ...[
            const SizedBox(height: S.x1),
            StripeDodge(
              line: true,
              child: Text(
                key: ValueKey('takt-body-age-capped-${factor.key}'),
                de
                    ? 'Begrenzt: Rechnerisch ${formatSignedYears(factor.rawYears, true, short: true)}, angezeigt $shiftStr.'
                    : 'Capped: ${formatSignedYears(factor.rawYears, false, short: true)} by the formula, shown as $shiftStr.',
                style: F.over.copyWith(color: p.ink3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Farbe eines Punktes: grün im Zielbereich-Sinne (weniger Jahre), orange bei mehr.
Color _recentColor(P p, BodyAgeFactor recent, BodyAgeFactor base) {
  final d = recent.yearsShift - base.yearsShift;
  return d < -0.05
      ? p.on(C.green)
      : d > 0.05
          ? Pult.orangeFor(p.dark)
          : p.ink2;
}

/// Eine Zeile im Dropdown: Punkt (voll oder hohl), Zeitraum, Wert, Wirkung in Jahren.
class _WeekLine extends StatelessWidget {
  const _WeekLine({
    super.key,
    required this.filled,
    required this.color,
    required this.label,
    required this.value,
    required this.years,
    required this.p,
  });

  final bool filled;
  final Color color;
  final String label;
  final String value;
  final String years;
  final P p;

  @override
  Widget build(BuildContext c) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: filled ? color : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
        ),
        const SizedBox(width: S.x2),
        Expanded(
          child: StripeDodge(
            line: true,
            child: Text('$label · $value', style: F.cap.copyWith(color: p.ink)),
          ),
        ),
        const SizedBox(width: S.x2),
        StripeDodge(
          line: true,
          align: 1,
          child: Text(
            years,
            style: F.cap.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

/// Grafische Leiste für das Körperalter (wie _TaktStrip im Schlaf-Tab):
/// Zeigt den Zielkorridor (Optimaler Bereich), das chronologische Alter
/// als Markierung und das aktuelle Körperalter als Dot.
class TaktBodyAgeStrip extends StatelessWidget {
  const TaktBodyAgeStrip({
    super.key,
    required this.snapshot,
    this.showLabels = true,
  });

  final BodyAgeSnapshot snapshot;
  final bool showLabels;

  @override
  Widget build(BuildContext c) {
    if (!snapshot.ready) return const SizedBox();
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';

    final chrono = snapshot.chronologicalAge!;
    final body = snapshot.bodyAge!;
    // Zielkorridor nur mit dem Schalter [kBodyAgeTargetCorridor] (Befund 4).
    const corridor = kBodyAgeTargetCorridor;
    final optLo = snapshot.optimalAgeMin;
    final optHi = snapshot.optimalAgeMax;

    final double lo, hi;
    if (corridor) {
      lo = math.min(math.min(body - 1.5, optLo - 1.0), chrono - 6.5);
      hi = math.max(math.max(body + 1.5, chrono + 3.5), optHi + 4.5);
    } else {
      lo = math.min(body, chrono) - 2.5;
      hi = math.max(body, chrono) + 2.5;
    }
    final span = hi - lo;
    double f(double v) => span <= 0 ? .5 : ((v - lo) / span).clamp(0.0, 1.0);

    final diff = body - chrono;
    Color dotColor;
    if (corridor && body <= optHi) {
      dotColor = p.on(C.green);
    } else if (diff < -0.05) {
      dotColor = p.on(C.green);
    } else if (diff > 0.05) {
      dotColor = Pult.orangeFor(p.dark);
    } else {
      dotColor = p.ink2;
    }

    String verdict;
    if (corridor && body <= optHi) {
      final d = diff.abs();
      verdict = de
          ? 'Im optimalen Zielbereich (${displayFixed(d, 1)} Jahre jünger)'
          : 'In optimal target range (${displayFixed(d, 1)} years younger)';
    } else if (corridor && body < chrono) {
      final toOpt = body - optHi;
      verdict = de
          ? '${displayFixed(-diff, 1)} Jahre jünger · Noch ${displayFixed(toOpt, 1)} J. bis zum Optimum'
          : '${displayFixed(-diff, 1)} years younger · ${displayFixed(toOpt, 1)} y to optimal target';
    } else if (corridor && diff >= 0.05) {
      verdict = de
          ? '${displayFixed(diff, 1)} Jahre über deinem Alter · Ziel: ${displayFixed(optLo, 1)}–${displayFixed(optHi, 1)} J.'
          : '${displayFixed(diff, 1)} years above actual age · Target: ${displayFixed(optLo, 1)}–${displayFixed(optHi, 1)} y';
    } else if (diff < -0.05) {
      verdict = de
          ? '${displayFixed(-diff, 1)} Jahre jünger als dein Alter'
          : '${displayFixed(-diff, 1)} years younger than your age';
    } else if (diff > 0.05) {
      verdict = de
          ? '${displayFixed(diff, 1)} Jahre über deinem Alter'
          : '${displayFixed(diff, 1)} years above your age';
    } else {
      verdict = de ? 'So alt wie dein Alter' : 'As old as your age';
    }

    const dotSize = 18.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLabels) ...[
          Row(
            children: [
              if (corridor)
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: p.on(C.green),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: StripeDodge(
                          line: true,
                          child: Text(
                            de
                                ? 'Optimal ${displayFixed(optLo, 1)}–${displayFixed(optHi, 1)} J.'
                                : 'Optimal ${displayFixed(optLo, 1)}–${displayFixed(optHi, 1)} y',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: F.over.copyWith(
                              color: p.on(C.green),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (corridor) const SizedBox(width: S.x2),
              Flexible(
                child: StripeDodge(
                  line: true,
                  align: corridor ? 1 : 0,
                  child: Text(
                    de
                        ? 'Echtes Alter ${displayFixed(chrono, 1)} J.'
                        : 'Actual age ${displayFixed(chrono, 1)} y',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.over.copyWith(color: p.ink3),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
        ],
        ExcludeSemantics(
          child: LayoutBuilder(
            builder: (c, box) {
              final w = box.maxWidth;
              final leftCorridor = f(optLo) * w;
              final rightCorridor = f(optHi) * w;
              final widthCorridor = math.max(12.0, rightCorridor - leftCorridor);
              final xChrono = (f(chrono) * w).clamp(0.0, w);
              final xBody = (f(body) * w - dotSize / 2).clamp(0.0, w - dotSize);

              return SizedBox(
                height: 22,
                width: w,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Hintergrund-Schiene
                    Positioned(
                      left: 0,
                      top: 5,
                      width: w,
                      height: 12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.card2,
                          borderRadius: R.rPill,
                        ),
                      ),
                    ),
                    // 2. Zielkorridor (Optimaler Bereich), nur mit Schalter
                    if (corridor)
                    Positioned(
                      left: leftCorridor,
                      top: 5,
                      width: widthCorridor,
                      height: 12,
                      child: Container(
                        key: const ValueKey('takt-body-age-corridor'),
                        decoration: BoxDecoration(
                          color: p.on(C.green).withValues(alpha: 0.22),
                          borderRadius: R.rPill,
                          border: Border.all(
                            color: p.on(C.green).withValues(alpha: 0.55),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    // 3. Echtes Alter (Referenz-Linie)
                    Positioned(
                      left: (xChrono - 1.0).clamp(0.0, w - 2.0),
                      top: 1,
                      width: 2,
                      height: 20,
                      child: Container(
                        key: const ValueKey('takt-body-age-chrono-line'),
                        decoration: BoxDecoration(
                          color: p.ink3,
                          borderRadius: R.rPill,
                        ),
                      ),
                    ),
                    // 4. Körperalter-Marker (Dot)
                    Positioned(
                      left: xBody,
                      top: 2,
                      width: dotSize,
                      height: dotSize,
                      child: Container(
                        key: const ValueKey('takt-body-age-dot'),
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.card, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: dotColor.withValues(alpha: 0.35),
                              blurRadius: 4,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: S.x2),
        StripeDodge(
          line: true,
          child: Text(
            verdict,
            key: const ValueKey('takt-body-age-verdict'),
            style: F.cap.copyWith(
              color: dotColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Wochenverlauf des Alterungstempos (Pace of Aging, z. B. 0,92× → 0,80×),
/// damit die Entwicklung des Tempos direkt gegen 1,00× sichtbar wird.
class TaktBodyAgeHistoryCard extends StatelessWidget {
  const TaktBodyAgeHistoryCard({super.key, required this.snapshot});

  final BodyAgeSnapshot snapshot;

  static String _shortDate(String monday, bool de) {
    final dt = DateTime.tryParse(monday);
    if (dt == null) return monday;
    return de ? '${dt.day}.${dt.month}.' : '${dt.month}/${dt.day}';
  }

  static String _signedPaceDelta(double delta) {
    if (delta.abs() < 0.005) return '±${displayFixed(0.0, 2)}×';
    final sign = delta < 0 ? '−' : '+';
    return '$sign${displayFixed(delta.abs(), 2)}×';
  }

  /// Kompakte Y-Achse für Alterungstempo, die die 1,00×-Referenzlinie immer
  /// einschließt, kleine Schritte (z. B. 0,80× vs. 0,92×) aber sauber spreizt.
  static AxisSpec _paceAxis(List<double> paces) {
    var lo = paces.reduce(math.min);
    var hi = paces.reduce(math.max);
    if (lo > 1.0) lo = 1.0;
    if (hi < 1.0) hi = 1.0;
    final span = math.max(0.08, hi - lo);
    final pad = math.max(0.03, span * 0.18);
    // Auf 0,05-Schritte runden, damit Ticks sauber lesbar sind.
    final minVal = ((lo - pad) * 20).floor() / 20.0;
    final maxVal = ((hi + pad) * 20).ceil() / 20.0;
    return AxisSpec(
      min: math.max(0.40, minVal),
      max: math.max(minVal + 0.10, maxVal),
      ticks: 3,
      format: (v) => '${displayFixed(v, 2)}×',
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final pts = snapshot.history;

    if (pts.length < 2) {
      return Surface(
        key: const ValueKey('takt-body-age-history-empty'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              de ? 'Alterungstempo-Verlauf' : 'Pace of aging trend',
              style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: S.x2),
            StripeDodge(
              line: true,
              child: Text(
                de
                    ? 'Erste Woche festgehalten. Ab nächster Woche siehst du hier, wie sich dein Alterungstempo im Verlauf verändert.'
                    : 'First week recorded. Starting next week you will see how your pace of aging changes over time.',
                style: F.cap.copyWith(color: p.ink2, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }

    final first = pts.first;
    final prev = pts[pts.length - 2];
    final last = pts.last;
    final paces = <double>[
      for (final e in pts) paceOfAgingForDiff(e.diffYears),
    ];
    final prevPace = paces[paces.length - 2];
    final lastPace = paces.last;
    final weekDelta = lastPace - prevPace;
    final deltaColor = weekDelta < -0.005
        ? p.on(C.green)
        : (weekDelta > 0.005 ? Pult.orangeFor(p.dark) : p.ink2);
    final lineColor = lastPace <= 1.0 ? p.on(C.green) : Pult.orangeFor(p.dark);
    final axis = _paceAxis(paces);
    final trendWord = weekDelta < -0.005
        ? (de ? 'langsamer' : 'slower')
        : (weekDelta > 0.005
            ? (de ? 'schneller' : 'faster')
            : (de ? 'unverändert' : 'unchanged'));

    return Surface(
      key: const ValueKey('takt-body-age-history-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: S.x2,
            runSpacing: S.x1,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  de
                      ? 'Alterungstempo (${pts.length} Wochen)'
                      : 'Pace of aging (${pts.length} weeks)',
                  style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
                ),
              ),
              StripeDodge(
                line: true,
                align: 1,
                child: Text(
                  '${_signedPaceDelta(weekDelta)} $trendWord',
                  key: const ValueKey('takt-body-age-history-delta'),
                  style: F.cap.copyWith(color: deltaColor, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x1),
          StripeDodge(
            line: true,
            child: Text(
              de
                  ? 'Vorwoche (${_shortDate(prev.monday, true)}): ${formatPaceOfAging(prevPace, true)} → Jetzt: ${formatPaceOfAging(lastPace, true)}'
                  : 'Last week (${_shortDate(prev.monday, false)}): ${formatPaceOfAging(prevPace, false)} → Now: ${formatPaceOfAging(lastPace, false)}',
              key: const ValueKey('takt-body-age-history-compare'),
              style: F.over.copyWith(color: p.ink3),
            ),
          ),
          const SizedBox(height: S.x3),
          KeyedSubtree(
            key: const ValueKey('takt-body-age-history-chart'),
            child: ChartFrame(
              title: de ? 'Alterungstempo' : 'Pace of aging',
              unit: de ? '1,00× = normal' : '1.00× = normal',
              height: 132,
              yAxis: axis,
              xLabels: [_shortDate(first.monday, de), _shortDate(last.monday, de)],
              series: [for (final v in paces) v],
              child: CustomPaint(
                size: Size.infinite,
                painter: _PaceHistoryPainter(
                  paces: paces,
                  axis: axis,
                  lineColor: lineColor,
                  goodColor: p.on(C.green),
                  warnColor: Pult.orangeFor(p.dark),
                  refColor: p.ink3,
                  dotInk: p.card,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaceHistoryPainter extends CustomPainter {
  const _PaceHistoryPainter({
    required this.paces,
    required this.axis,
    required this.lineColor,
    required this.goodColor,
    required this.warnColor,
    required this.refColor,
    required this.dotInk,
  });

  final List<double> paces;
  final AxisSpec axis;
  final Color lineColor;
  final Color goodColor;
  final Color warnColor;
  final Color refColor;
  final Color dotInk;

  @override
  void paint(Canvas canvas, Size size) {
    if (paces.isEmpty || size.width <= 0 || size.height <= 0) return;

    double yOf(double v) => size.height * (1.0 - axis.t(v));
    double xOf(int i) =>
        paces.length == 1 ? size.width * 0.5 : (i / (paces.length - 1)) * size.width;

    // 1,00×-Referenzlinie (gestrichelt)
    final yRef = yOf(1.0);
    final refPaint = Paint()
      ..color = refColor.withValues(alpha: 0.45)
      ..strokeWidth = 1.0;
    const dash = 5.0;
    const gap = 4.0;
    var dx = 0.0;
    while (dx < size.width) {
      canvas.drawLine(
        Offset(dx, yRef),
        Offset(math.min(dx + dash, size.width), yRef),
        refPaint,
      );
      dx += dash + gap;
    }

    // Sanfte Füllung zwischen Kurve und 1,00×-Referenzlinie
    if (paces.length >= 2) {
      final area = Path()..moveTo(xOf(0), yRef);
      for (var i = 0; i < paces.length; i++) {
        area.lineTo(xOf(i), yOf(paces[i]));
      }
      area
        ..lineTo(xOf(paces.length - 1), yRef)
        ..close();
      canvas.drawPath(
        area,
        Paint()..color = lineColor.withValues(alpha: 0.10),
      );
    }

    // Kurve
    final path = Path();
    for (var i = 0; i < paces.length; i++) {
      final pt = Offset(xOf(i), yOf(paces[i]));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Punkte je Woche (grün <= 1,00×, orange > 1,00×)
    for (var i = 0; i < paces.length; i++) {
      final pt = Offset(xOf(i), yOf(paces[i]));
      final isLast = i == paces.length - 1;
      final dotColor = paces[i] <= 1.0 ? goodColor : warnColor;
      final r = isLast ? 4.8 : 3.4;
      canvas.drawCircle(pt, r + 1.5, Paint()..color = dotInk);
      canvas.drawCircle(pt, r, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(_PaceHistoryPainter old) =>
      old.paces != paces ||
      old.axis != axis ||
      old.lineColor != lineColor ||
      old.goodColor != goodColor ||
      old.warnColor != warnColor ||
      old.refColor != refColor ||
      old.dotInk != dotInk;
}

/// Ein konkreter Alltags-Tipp für einen Körperalter-Faktor.
class BodyAgeTip {
  const BodyAgeTip({
    required this.key,
    required this.title,
    required this.badge,
    required this.summary,
    required this.advice,
    required this.slippedThisWeek,
  });

  final String key;
  final String title;
  final String badge;
  final String summary;
  final String advice;
  final bool slippedThisWeek;
}

String _everydayAdvice(String key, bool de) => switch (key) {
      'resting_hr' => de
          ? 'Spätes Essen und Koffein nach 14 Uhr meiden, 2–3×/Woche lockeres Zone-2-Ausdauertraining (30–45 Min) und nach harten Tagen genug Erholung einplanen.'
          : 'Avoid late meals and caffeine after 2 pm, add 2–3 easy Zone-2 cardio sessions (30–45 min) per week, and recover well after hard days.',
      'steps' => de
          ? 'Nach dem Mittag- oder Abendessen 10 Min gehen (~1.000 Schritte), Telefonate im Laufen erledigen, eine Station früher aussteigen oder Treppe statt Aufzug nehmen.'
          : 'Walk 10 min after lunch or dinner (~1,000 steps), take calls while walking, get off one stop early, or pick stairs over elevators.',
      'sleep_duration' => de
          ? 'Bettzeit 20–30 Min vorziehen, Handy 30 Min vorher weglegen und abends kühl und dunkel schlafen.'
          : 'Move bedtime 20–30 min earlier, put screens away 30 min before bed, and keep the room cool and dark.',
      'sleep_regularity' => de
          ? 'Aufstehzeit auch am Wochenende innerhalb von ±45 Min halten und morgens direkt 10 Min Tageslicht holen.'
          : 'Keep wake time within ±45 min on weekends too and get 10 min of outdoor daylight soon after waking.',
      'moderate_activity' => de
          ? 'Zügiges Gehen, lockeres Radfahren oder leichtes Joggen in Zone 2 — schon ~25 Min pro Tag decken das Wochenziel.'
          : 'Brisk walking, easy cycling or light jogging in Zone 2 — around 25 min a day covers the weekly target.',
      'intensive_activity' => de
          ? '1–2× pro Woche 15–25 Min zügige Belastung oder Intervalle einbauen (z. B. flotte Läufe oder Spielsport).'
          : 'Add 1–2 sessions of 15–25 min vigorous work or intervals per week (e.g. tempo runs or team sports).',
      'strength' => de
          ? '2× pro Woche 20–30 Min Grundübungen (Liegestütze, Kniebeugen, Rudern/Klimmzüge oder Studio).'
          : 'Twice a week, 20–30 min of compound strength work (push-ups, squats, rows/pull-ups or gym).',
      _ => de
          ? 'Konstanz über die nächsten Wochen zahlt direkt auf diesen Faktor ein.'
          : 'Consistency over the coming weeks feeds directly into this factor.',
    };

String _tipHeading(String key, String fallback, bool de) => switch (key) {
      'resting_hr' => de ? 'Ruhepuls senken' : 'Lower resting HR',
      'steps' => de ? 'Mehr Schritte im Alltag' : 'More daily steps',
      'sleep_duration' => de ? 'Schlafdauer stabilisieren' : 'Stabilize sleep duration',
      'sleep_regularity' => de ? 'Festere Schlafzeiten' : 'Steadier sleep schedule',
      'moderate_activity' => de ? 'Mehr Zone-2-Bewegung' : 'More Zone-2 movement',
      'intensive_activity' => de ? 'Intensive Reize setzen' : 'Add vigorous sessions',
      'strength' => de ? 'Krafttraining einbauen' : 'Add strength training',
      _ => fallback,
    };

/// Wählt bis zu 3 konkrete Empfehlungen: Faktoren, die in den letzten 7 Tagen
/// gegenüber dem 30-Tage-Schnitt abgefallen sind, stehen zuerst; danach die
/// größten verbleibenden Hebel.
List<BodyAgeTip> bodyAgeTips(BodyAgeSnapshot s, {required bool de}) {
  final scored = <({BodyAgeFactor f, BodyAgeFactor? rec, bool slipped, double score})>[];
  for (final f in s.factors) {
    if (f.absent) continue;
    final rec = s.recent[f.key];
    final weekDrop = rec == null ? 0.0 : (rec.yearsShift - f.yearsShift);
    final slipped = weekDrop > 0.12;
    if (!slipped && f.potentialYears < 0.1) continue;
    scored.add((
      f: f,
      rec: rec,
      slipped: slipped,
      score: (slipped ? 10.0 + weekDrop : 0.0) + f.potentialYears,
    ));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));

  return [
    for (final item in scored.take(3))
      BodyAgeTip(
        key: item.f.key,
        title: _tipHeading(item.f.key, item.f.label(de), de),
        badge: item.slipped
            ? (de ? 'Diese Woche schwächer' : 'Weaker this week')
            : (de
                ? 'Hebel −${displayFixed(item.f.potentialYears, 1)} J.'
                : 'Lever −${displayFixed(item.f.potentialYears, 1)} y'),
        summary: item.slipped && item.rec != null
            ? (de
                ? '7 Tage: ${item.rec!.formattedValue(true)} · 30 Tage: ${item.f.formattedValue(true)}'
                : '7d: ${item.rec!.formattedValue(false)} · 30d: ${item.f.formattedValue(false)}')
            : (de
                ? '30 Tage: ${item.f.formattedValue(true)} · Ziel: ${item.f.target(true)}'
                : '30d: ${item.f.formattedValue(false)} · Target: ${item.f.target(false)}'),
        advice: _everydayAdvice(item.f.key, de),
        slippedThisWeek: item.slipped,
      ),
  ];
}

/// Empfehlungen-Karte im Körperalter-Detail mit konkreten Alltagstipps und
/// direktem Sprung zu „Mit Claude auswerten“ (mit 7T/30T-Vergleich).
class TaktBodyAgeTipsCard extends StatelessWidget {
  const TaktBodyAgeTipsCard({super.key, required this.snapshot});

  final BodyAgeSnapshot snapshot;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final tips = bodyAgeTips(snapshot, de: de);

    return Surface(
      key: const ValueKey('takt-body-age-tips-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.lightbulb, size: 16, color: Pult.orangeFor(p.dark)),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  de ? 'Empfehlungen' : 'Recommendations',
                  style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          if (tips.isEmpty)
            Text(
              de
                  ? 'Alle Faktoren liegen im Zielbereich und sind stabil — Konstanz halten.'
                  : 'All factors are on target and steady — keep your consistency.',
              style: F.cap.copyWith(color: p.ink2, height: 1.4),
            )
          else
            for (var i = 0; i < tips.length; i++) ...[
              if (i > 0) ...[
                const SizedBox(height: S.x2),
                Divider(height: 1, color: p.line),
                const SizedBox(height: S.x2),
              ],
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: S.x2,
                runSpacing: S.x1,
                children: [
                  StripeDodge(
                    line: true,
                    child: Text(
                      tips[i].title,
                      style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: tips[i].slippedThisWeek
                          ? p.wash(C.orange, strength: 0.8)
                          : p.bg,
                      borderRadius: R.rPill,
                      border: Border.all(
                        color: tips[i].slippedThisWeek
                            ? Pult.orange.withValues(alpha: 0.45)
                            : p.line,
                      ),
                    ),
                    child: StripeDodge(
                      line: true,
                      child: Text(
                        tips[i].badge,
                        style: F.over.copyWith(
                          color: tips[i].slippedThisWeek
                              ? Pult.orangeFor(p.dark)
                              : p.on(C.green),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              StripeDodge(
                line: true,
                child: Text(
                  tips[i].summary,
                  style: F.over.copyWith(color: p.ink3),
                ),
              ),
              const SizedBox(height: 4),
              StripeDodge(
                line: true,
                child: Text(
                  tips[i].advice,
                  style: F.cap.copyWith(color: p.ink2, height: 1.4),
                ),
              ),
            ],
          const SizedBox(height: S.x3),
          Divider(height: 1, color: p.line),
          const SizedBox(height: S.x2),
          Pressable(
            key: const ValueKey('takt-body-age-ask-claude'),
            onTap: () => go(c, const TaktClaudeScreen(initialPreset: 3)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x1),
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, size: 15, color: Pult.orangeFor(p.dark)),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: Text(
                      de
                          ? 'Mit Claude vertiefen & Tipps holen'
                          : 'Discuss & get tips with Claude',
                      style: F.cap.copyWith(
                        color: Pult.orangeFor(p.dark),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 16, color: Pult.orangeFor(p.dark)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}


