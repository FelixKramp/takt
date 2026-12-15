import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/db.dart';
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../ui2/grammar.dart' show Pressable, Surface;
import '../../ui2/revision.dart';
import '../../ui2/screens/home_screen.dart' show repoOf;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'briefing_link.dart';
import 'journal_config.dart';
import 'journal_evidence.dart';
import 'journal_text.dart';
import 'morning_sheet_flow.dart';
import 'new_question_sheet.dart';

class JournalTab extends StatefulWidget {
  const JournalTab({super.key});

  @override
  State<JournalTab> createState() => _JournalTabState();
}

class _JournalTabState extends State<JournalTab> with RevisionReload {
  /// Gerätetest 14.11.: Der Tab bleibt im Gesundheit-Tab am Leben. Ohne
  /// Neuladen zeigte er nach einem Morgenblatt auf Heute oder einer neu
  /// berechneten Nacht weiter den alten Stand („Ja 0 von 5“).
  @override
  void reload() => _load();

  JournalConfig? _config;
  List<HabitAnalysis> _analyses = const [];
  String? _briefingLink;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = repoOf(context);
    final token = beginRead(#journal);
    JournalConfig? config;
    try {
      config = await JournalConfig.load();
      final briefingLink = await loadBriefingLink();

      final metricsByDay = await LocalDb.journalMetricsByDay();
      final imported = await LocalDb.importedDates();

      final outcomeMaps = <String, Map<String, double>>{};
      const outcomeKeys = ['readiness', 'rmssd', 'rhr', 'efficiency'];
      final allExcluded = Set<String>.of(imported);

      for (final key in outcomeKeys) {
        final notOurs = await LocalDb.metricNotOursDates(key);
        allExcluded.addAll(notOurs);

        final map = <String, double>{};
        final series = await LocalDb.metricSeries(key);
        for (final row in series) {
          final d = row['date'] as String?;
          final v = (row['value'] as num?)?.toDouble();
          if (d != null && v != null && !imported.contains(d) && !notOurs.contains(d)) {
            map[d] = v;
          }
        }
        outcomeMaps[key] = map;
      }

      List<Map<String, dynamic>> numericInsights = const [];
      if (repo != null) {
        try {
          final res = await repo.getJournalInsights();
          final numIns = res['numeric_insights'];
          if (numIns is List) {
            numericInsights = [
              for (final item in numIns)
                if (item is Map) item.cast<String, dynamic>(),
            ];
          }
        } catch (_) {}
      }

      // Rechnen der Evidenz:
      final rawMetrics = <String, Map<String, double>>{};
      for (final entry in metricsByDay.entries) {
        rawMetrics[entry.key] = {
          for (final f in entry.value.entries) f.key: f.value.value,
        };
      }

      final analyses = computeJournalEvidence(
        questions: config.activeQuestions,
        metricsByDay: rawMetrics,
        outcomeMaps: outcomeMaps,
        numericInsights: numericInsights,
        excludedDates: allExcluded,
      ).where((a) =>
          a.question.showInSheet ||
          a.yesCount > 0 ||
          a.noCount > 0 ||
          a.waitingCount > 0).toList();

      if (stillNewest(#journal, token)) {
        setState(() {
          _config = config;
          _briefingLink = briefingLink;
          _analyses = analyses;
          _loading = false;
        });
      }
    } catch (_) {
      if (stillNewest(#journal, token)) {
        setState(() {
          _config ??= config;
          _loading = false;
        });
      }
    }
  }

  Future<void> _openCompose() async {
    await openMorningSheetManually(context);
    _load();
  }

  Future<void> _editBriefingLink() async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BriefingLinkSheet(current: _briefingLink),
    );
    final link = await loadBriefingLink();
    if (mounted) setState(() => _briefingLink = link);
  }

  Future<void> _openNewQuestion() async {
    if (_config == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NewQuestionSheet(
        config: _config!,
        onCreated: (_) => _load(),
      ),
    );
    _load();
  }

  Future<void> _openEditQuestion(JournalQuestion q) async {
    if (_config == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EditQuestionSheet(
        config: _config!,
        question: q,
        onChanged: _load,
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final t = JournalText.of(context);

    if (_loading && _config == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(S.x5),
          child: CircularProgressIndicator(),
        ),
      );
    }

    final questions = _config?.questions ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Ganz oben: "Heute eintragen" Pult-Aktion (J27)
        Pressable(
          key: const ValueKey('journal-log-today-btn'),
          onTap: _openCompose,
          child: Container(
            padding: const EdgeInsets.all(S.x3),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: R.rMd,
              border: Border.all(color: Pult.orange.withValues(alpha: 0.45)),
              boxShadow: p.el(1),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Pult.orange,
                    borderRadius: R.rSm,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    LucideIcons.slidersHorizontal,
                    color: C.white,
                    size: 19,
                  ),
                ),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.logToday,
                        style: F.head.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        t.de ? 'Gestern & Befinden erfassen' : 'Log habits & mood',
                        style: F.cap.copyWith(color: p.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.chevronRight, size: 18, color: Pult.orangeFor(p.dark)),
              ],
            ),
          ),
        ),
        const SizedBox(height: S.x2),
        // Morgenbriefing (J28, J29): Link nach Google Drive
        if (_briefingLink != null)
          BriefingListenRow(url: _briefingLink!, onEdit: _editBriefingLink)
        else
          BriefingSetupRow(onTap: _editBriefingLink),
        const SizedBox(height: S.x4),

        // 2. Auswertung "Was tut mir gut" (J12-J17)
        Row(
          children: [
            Container(
              width: 4,
              height: 20,
              decoration: BoxDecoration(
                color: Pult.orange,
                borderRadius: R.rPill,
              ),
            ),
            const SizedBox(width: S.x2),
            Expanded(
              child: Text(t.whatHelpsMe, style: F.t2.copyWith(color: p.ink)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(t.disclaimer, style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),

        if (_analyses.isEmpty)
          Surface(
            pad: const EdgeInsets.all(S.x3),
            child: Text(
              t.tooFewDays,
              style: F.body.copyWith(color: p.ink2),
            ),
          )
        else ...[
          _ImpactHighlightsStrip(analyses: _analyses, t: t),
          for (final a in _analyses.where((e) => e.hasEnoughDays && e.readinessComparison != null)) ...[
            _HabitEvidenceCard(
              key: ValueKey('habit-card-${a.question.key}'),
              analysis: a,
              t: t,
              onEdit: () => _openEditQuestion(a.question),
            ),
            const SizedBox(height: S.x2),
          ],
          if (_analyses.any((e) => !e.hasEnoughDays || e.readinessComparison == null)) ...[
            if (_analyses.any((e) => e.hasEnoughDays && e.readinessComparison != null)) ...[
              const SizedBox(height: S.x2),
              Text(
                t.de ? 'NOCH AM SAMMELN' : 'STILL COLLECTING',
                style: F.over.copyWith(color: p.ink3),
              ),
              const SizedBox(height: S.x2),
            ],
            for (final a in _analyses.where((e) => !e.hasEnoughDays || e.readinessComparison == null)) ...[
              _HabitEvidenceCard(
                key: ValueKey('habit-card-${a.question.key}'),
                analysis: a,
                t: t,
                onEdit: () => _openEditQuestion(a.question),
              ),
              const SizedBox(height: S.x2),
            ],
          ],
        ],
        const SizedBox(height: S.x5),

        // 3. Fragenliste & Eigene Fragen (J9-J11, J27)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: S.x2,
          runSpacing: S.x2,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 4,
                  height: 20,
                  decoration: BoxDecoration(
                    color: p.on(C.teal),
                    borderRadius: R.rPill,
                  ),
                ),
                const SizedBox(width: S.x2),
                Flexible(
                  child: Text(
                    t.de ? 'Gewohnheiten' : 'Habits',
                    style: F.t2.copyWith(color: p.ink),
                  ),
                ),
              ],
            ),
            Pressable(
              key: const ValueKey('journal-add-custom-question-btn'),
              onTap: _openNewQuestion,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                decoration: BoxDecoration(
                  color: p.wash(C.orange, strength: 0.8),
                  borderRadius: R.rPill,
                  border: Border.all(color: Pult.orange.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.plus, size: 15, color: Pult.orangeFor(p.dark)),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        t.customQuestion,
                        style: F.cap.copyWith(
                          color: Pult.orangeFor(p.dark),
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
        const SizedBox(height: S.x3),

        for (final q in questions) ...[
          _QuestionConfigTile(
            question: q,
            t: t,
            onTap: () => _openEditQuestion(q),
            onToggleSheet: (val) async {
              await _config?.setShowInSheet(q.key, val);
              await _load();
            },
          ),
          const SizedBox(height: S.x2),
        ],
        const SizedBox(height: S.x5),
      ],
    );
  }
}

/// Kompakte Übersicht ganz oben: größter Batterie-Booster & größte Bremse.
class _ImpactHighlightsStrip extends StatelessWidget {
  const _ImpactHighlightsStrip({required this.analyses, required this.t});

  final List<HabitAnalysis> analyses;
  final JournalText t;

  @override
  Widget build(BuildContext context) {
    final evaluated = [
      for (final a in analyses)
        if (a.hasEnoughDays && a.readinessComparison != null) a,
    ];
    if (evaluated.isEmpty) return const SizedBox.shrink();

    HabitAnalysis? topBoost;
    HabitAnalysis? topDrain;
    for (final a in evaluated) {
      final d = a.readinessComparison!.diff;
      if (d > 0.5 && (topBoost == null || d > topBoost.readinessComparison!.diff)) {
        topBoost = a;
      }
      if (d < -0.5 && (topDrain == null || d < topDrain.readinessComparison!.diff)) {
        topDrain = a;
      }
    }
    if (topBoost == null && topDrain == null) return const SizedBox.shrink();

    final p = P.of(context);
    Widget tile({
      required Key key,
      required IconData icon,
      required String kicker,
      required HabitAnalysis item,
      required Color tone,
    }) {
      final diff = item.readinessComparison!.diff;
      final sign = diff >= 0 ? '+' : '−';
      final pct = '$sign${displayFixed(diff.abs(), 0)} %';
      return Expanded(
        child: Container(
          key: key,
          padding: const EdgeInsets.all(S.x3),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: R.rMd,
            border: Border.all(color: tone.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 13, color: p.on(tone)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      kicker,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.over.copyWith(color: p.on(tone)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              StripeDodge(
                line: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    pct,
                    maxLines: 1,
                    style: Pult.digits(24, p.on(tone)),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              StripeDodge(
                line: true,
                child: Text(
                  item.question.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Row(
        children: [
          if (topBoost != null)
            tile(
              key: const ValueKey('journal-top-booster'),
              icon: LucideIcons.trendingUp,
              kicker: t.de ? 'BOOSTER' : 'TOP BOOST',
              item: topBoost,
              tone: C.teal,
            ),
          if (topBoost != null && topDrain != null) const SizedBox(width: S.x2),
          if (topDrain != null)
            tile(
              key: const ValueKey('journal-top-drain'),
              icon: LucideIcons.trendingDown,
              kicker: t.de ? 'BREMSE' : 'TOP DRAIN',
              item: topDrain,
              tone: C.red,
            ),
        ],
      ),
    );
  }
}

class _HabitEvidenceCard extends StatefulWidget {
  const _HabitEvidenceCard({
    super.key,
    required this.analysis,
    required this.t,
    required this.onEdit,
  });

  final HabitAnalysis analysis;
  final JournalText t;
  final VoidCallback onEdit;

  @override
  State<_HabitEvidenceCard> createState() => _HabitEvidenceCardState();
}

class _HabitEvidenceCardState extends State<_HabitEvidenceCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final analysis = widget.analysis;
    final t = widget.t;
    final q = analysis.question;
    final rComp = analysis.readinessComparison;
    final evaluated = analysis.hasEnoughDays && rComp != null;

    if (!evaluated) {
      return Surface(
        onTap: widget.onEdit,
        pad: const EdgeInsets.all(S.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      q.label,
                      style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
              ],
            ),
            const SizedBox(height: S.x2),
            _DayProgressPips(
              yesLabel: t.yes,
              noLabel: t.no,
              yesCount: analysis.yesCount,
              noCount: analysis.noCount,
            ),
            const SizedBox(height: S.x1 + 2),
            StripeDodge(
              line: true,
              child: Text(
                t.countStatus(analysis.yesCount, 5, analysis.noCount, 5),
                style: F.cap.copyWith(color: p.ink3),
              ),
            ),
            if (analysis.waitingCount > 0) ...[
              const SizedBox(height: S.x1),
              StripeDodge(
                line: true,
                child: Text(
                  t.waiting(analysis.waitingCount),
                  key: ValueKey('journal-waiting-${analysis.question.key}'),
                  style: F.cap.copyWith(color: p.ink3),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final diff = rComp.diff;
    final isPos = diff > 0.5;
    final isNeg = diff < -0.5;
    final Color rawTone = switch (analysis.impact) {
      HabitImpact.helps => C.teal,
      HabitImpact.costs => C.red,
      _ => isPos ? C.teal : (isNeg ? C.red : p.ink3),
    };
    final Color accentInk = switch (analysis.impact) {
      HabitImpact.helps => p.on(C.teal),
      HabitImpact.costs => p.on(C.red),
      _ => isPos ? p.on(C.teal) : (isNeg ? p.on(C.red) : p.ink2),
    };
    final String badgeText = switch (analysis.impact) {
      HabitImpact.helps => t.helps,
      HabitImpact.costs => t.costs,
      HabitImpact.noDifference => t.noDifference,
      HabitImpact.tooFewDays => t.tooFewDays,
    };
    final String heroPct = diff.abs() < 0.5
        ? '±0 %'
        : '${diff > 0 ? '+' : '−'}${displayFixed(diff.abs(), 0)} %';

    return Surface(
      key: ValueKey('journal-impact-card-${q.key}'),
      onTap: () => setState(() => _expanded = !_expanded),
      pad: const EdgeInsets.all(S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Zeile 1: Gewohnheit + klares Batterie-Hero-Delta im Fokus
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StripeDodge(
                      line: true,
                      child: Text(
                        q.label,
                        style: F.head.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rawTone,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            badgeText,
                            style: F.cap.copyWith(
                              color: accentInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: S.x2),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StripeDodge(
                    line: true,
                    align: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        heroPct,
                        maxLines: 1,
                        key: ValueKey('journal-impact-pct-${q.key}'),
                        style: Pult.digits(26, accentInk),
                      ),
                    ),
                  ),
                  Text(
                    t.de ? 'Batterie' : 'Battery',
                    style: F.over.copyWith(color: p.ink3),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: S.x2 + 2),

          // Zeile 2: Tug-of-War Impact-Balken ab Mitte (0 %)
          _ImpactTugBar(
            key: ValueKey('journal-impact-bar-${q.key}'),
            diffPct: diff,
            positiveColor: p.on(C.teal),
            negativeColor: p.on(C.red),
          ),

          // Zeile 3: Neben-Effekte (HRV, Ruhepuls, Schlaf) ohne Tages-Ballast
          _SubMetricsRow(analysis: analysis, t: t),

          // Optional aufklappbare Details (nur wenn der Nutzer sie sehen will)
          if (_expanded) ...[
            const SizedBox(height: S.x2 + 2),
            Divider(color: p.line, height: 1),
            const SizedBox(height: S.x2),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: S.x2,
              runSpacing: S.x1,
              children: [
                StripeDodge(
                  line: true,
                  child: Text(
                    t.de
                        ? 'Mit: ${displayFixed(rComp.yesAvg, 0)} % (${analysis.yesCount} T.) · Ohne: ${displayFixed(rComp.noAvg, 0)} % (${analysis.noCount} T.)'
                        : 'With: ${displayFixed(rComp.yesAvg, 0)}% (${analysis.yesCount}d) · Without: ${displayFixed(rComp.noAvg, 0)}% (${analysis.noCount}d)',
                    key: ValueKey('journal-impact-details-${q.key}'),
                    style: F.cap.copyWith(color: p.ink2),
                  ),
                ),
                Pressable(
                  onTap: widget.onEdit,
                  child: Text(
                    t.de ? 'Bearbeiten' : 'Edit',
                    style: F.cap.copyWith(
                      color: Pult.orangeFor(p.dark),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (analysis.waitingCount > 0) ...[
            const SizedBox(height: S.x1 + 2),
            StripeDodge(
              line: true,
              child: Text(
                t.waiting(analysis.waitingCount),
                key: ValueKey('journal-waiting-${analysis.question.key}'),
                style: F.cap.copyWith(color: p.ink3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Zentrierter Tug-of-War-Balken für den Batterie-Einfluss (−15 % bis +15 %):
/// Positive Effekte wachsen nach rechts (Teal), negative nach links (Rot).
class _ImpactTugBar extends StatelessWidget {
  const _ImpactTugBar({
    super.key,
    required this.diffPct,
    required this.positiveColor,
    required this.negativeColor,
  });

  final double diffPct;
  final Color positiveColor;
  final Color negativeColor;

  static const double _maxScale = 15.0;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final mag = (diffPct.abs() / _maxScale).clamp(0.0, 1.0);
    final positive = diffPct >= 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final half = w / 2;
        if (half <= 6) return const SizedBox(height: 12);
        final barW = mag < 0.02 ? 0.0 : (mag * (half - 2)).clamp(4.0, half - 2);
        final left = positive ? half + 1 : half - 1 - barW;
        final barColor = positive ? positiveColor : negativeColor;

        return SizedBox(
          height: 12,
          width: w,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 6,
                decoration: BoxDecoration(
                  color: p.track,
                  borderRadius: R.rPill,
                ),
              ),
              if (barW > 0)
                Positioned(
                  left: left,
                  width: barW,
                  height: 6,
                  child: Container(
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: R.rPill,
                    ),
                  ),
                ),
              // 0-%-Mittelmarke
              Positioned(
                left: half - 1,
                width: 2,
                height: 12,
                child: Container(
                  decoration: BoxDecoration(
                    color: p.ink3.withValues(alpha: 0.65),
                    borderRadius: R.rPill,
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

class _DayProgressPips extends StatelessWidget {
  const _DayProgressPips({
    required this.yesLabel,
    required this.noLabel,
    required this.yesCount,
    required this.noCount,
  });

  final String yesLabel;
  final String noLabel;
  final int yesCount;
  final int noCount;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    Widget row(String label, int count, Color lit) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: F.cap.copyWith(color: p.ink2, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Container(
              width: 11,
              height: 6,
              decoration: BoxDecoration(
                color: i < count ? lit : p.track,
                borderRadius: R.rPill,
              ),
            ),
          ],
        ],
      );
    }

    return Wrap(
      spacing: S.x3,
      runSpacing: S.x1,
      children: [
        row(yesLabel, yesCount, Pult.orange),
        row(noLabel, noCount, p.ink2),
      ],
    );
  }
}

class _SubMetricsRow extends StatelessWidget {
  const _SubMetricsRow({required this.analysis, required this.t});

  final HabitAnalysis analysis;
  final JournalText t;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final items = <Widget>[];

    Widget chip(String label, String deltaText, {required bool? positive}) {
      final Color valColor = positive == null
          ? p.ink2
          : (positive ? p.on(C.teal) : p.on(C.red));
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: R.rSm,
          border: Border.all(color: p.line),
        ),
        child: StripeDodge(
          line: true,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$label ', style: F.over.copyWith(color: p.ink3)),
                TextSpan(
                  text: deltaText,
                  style: F.cap.copyWith(color: valColor, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final hrv = analysis.hrvComparison;
    if (hrv != null) {
      final sign = hrv.diff >= 0 ? '+' : '−';
      items.add(chip(
        t.hrv,
        '$sign${displayFixed(hrv.diff.abs(), 1)} ms',
        positive: hrv.diff.abs() < 0.5 ? null : hrv.diff > 0,
      ));
    }

    final rhr = analysis.rhrComparison;
    if (rhr != null) {
      final sign = rhr.diff >= 0 ? '+' : '−';
      items.add(chip(
        t.rhr,
        '$sign${displayFixed(rhr.diff.abs(), 1)} bpm',
        positive: rhr.diff.abs() < 0.3 ? null : rhr.diff < 0,
      ));
    }

    final eff = analysis.efficiencyComparison;
    if (eff != null) {
      final sign = eff.diff >= 0 ? '+' : '−';
      items.add(chip(
        t.sleepEfficiency,
        '$sign${displayFixed(eff.diff.abs(), 1)} %',
        positive: eff.diff.abs() < 0.5 ? null : eff.diff > 0,
      ));
    }

    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: S.x2),
      child: Wrap(
        spacing: S.x1 + 2,
        runSpacing: S.x1,
        children: items,
      ),
    );
  }
}

class _QuestionConfigTile extends StatelessWidget {
  const _QuestionConfigTile({
    required this.question,
    required this.t,
    required this.onTap,
    required this.onToggleSheet,
  });

  final JournalQuestion question;
  final JournalText t;
  final VoidCallback onTap;
  final void Function(bool) onToggleSheet;

  @override
  Widget build(BuildContext context) {
    final p = P.of(context);
    final active = question.showInSheet && !question.hidden;

    return Surface(
      onTap: onTap,
      pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? Pult.orange : p.line,
            ),
          ),
          const SizedBox(width: S.x2),
          if (question.isPrivate) ...[
            Icon(LucideIcons.lock, size: 15, color: p.ink3),
            const SizedBox(width: S.x1),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StripeDodge(
                  line: true,
                  child: Text(
                    question.label,
                    style: F.body.copyWith(
                      color: question.hidden ? p.ink2 : p.ink,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      decoration: question.hidden ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                if (question.customLabel != null && question.customLabel!.isNotEmpty)
                  StripeDodge(
                    line: true,
                    child: Text(
                      '(${question.defaultLabel})',
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: S.x2),
          Switch.adaptive(
            value: active,
            activeTrackColor: Pult.orange,
            onChanged: question.hidden ? null : onToggleSheet,
          ),
        ],
      ),
    );
  }
}
