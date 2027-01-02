// Feature 25, B3 – Saison auf einen Blick: Summen und alle Skitage.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart'
    show NavBar, Pressable, StatusCard, SubTabs, Surface;
import '../../../ui2/theme.dart';
import '../../look.dart';
import '../../pult_tokens.dart';
import '../../stripe/stripe.dart';
import '../booklet/booklet_models.dart' show SkiSeason;
import '../booklet/booklet_widgets.dart' show line;
import '../gpx/gpx_import_button.dart';
import '../ski_live_view.dart' show formatSkiSpeed, skiSpeedUnit;
import '../ski_models.dart' show kGpxSource;
import '../ski_summary_views.dart' show SkiScoreTile;
import 'open_day.dart';
import 'season_store.dart';
import 'season_text.dart';

Future<void> openSkiSeason(BuildContext c) => Navigator.of(c).push(
    MaterialPageRoute<void>(builder: (_) => const TaktSkiSeasonScreen()));

/// Zeile, die zur Saison führt.
class SkiSeasonRow extends StatelessWidget {
  const SkiSeasonRow({super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c);
    return Surface(
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Pressable(
        key: const ValueKey('ski-season-open'),
        onTap: () => unawaited(openSkiSeason(c)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Row(children: [
            Icon(LucideIcons.calendarRange,
                size: 20, color: Pult.orangeFor(p.dark)),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.season, style: F.body.copyWith(color: p.ink)),
                  Text(t.seasonSub, style: F.over.copyWith(color: p.ink3)),
                ],
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ]),
        ),
      ),
    );
  }
}

typedef SeasonLoad = Future<List<SkiDay>> Function(
    {void Function(List<SkiDay>)? onUpdate});

class TaktSkiSeasonScreen extends StatefulWidget {
  const TaktSkiSeasonScreen({
    super.key,
    this.load = SeasonStore.load,
    this.open = openSkiDay,
    this.importer = const GpxImportBackend(),
    this.now,
  });

  final SeasonLoad load;
  final Future<void> Function(BuildContext c, String sessionId) open;
  final GpxImportBackend importer;
  final DateTime? now;

  @override
  State<TaktSkiSeasonScreen> createState() => _TaktSkiSeasonScreenState();
}

class _TaktSkiSeasonScreenState extends State<TaktSkiSeasonScreen> {
  late final SkiSeason _current = SkiSeason.of(widget.now ?? DateTime.now());
  late SkiSeason? _season = _current;
  List<SkiDay>? _days;
  bool _failed = false;
  String? _opening;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final run = ++_run;
    void show(List<SkiDay> d) {
      if (!mounted || run != _run) return;
      setState(() {
        _days = d;
        _failed = false;
      });
    }

    try {
      show(await widget.load(onUpdate: show));
    } catch (_) {
      if (mounted && run == _run) setState(() => _failed = true);
    }
  }

  Future<void> _open(SkiDay d) async {
    if (_opening != null) return;
    setState(() => _opening = d.sessionId);
    try {
      await widget.open(context, d.sessionId);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
    // Dort kann er korrigiert oder gelöscht worden sein.
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), days = _days;
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: Builder(builder: (_) => NavBar(t.season)),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
                  children: [
                    if (_failed)
                      StatusCard(t.t.failed, t.t.failedWhy,
                          fix: t.t.again, onFix: () => unawaited(_load()))
                    else if (days != null && days.isEmpty)
                      StatusCard(t.noDays, t.noDaysWhy,
                          icon: LucideIcons.mountainSnow)
                    else if (days != null)
                      ..._content(p, t, days),
                    if (days != null || _failed) ...[
                      const SizedBox(height: S.x6),
                      SkiImportButton(
                        backend: widget.importer,
                        onDone: () {
                          // Der neue Tag soll zu sehen sein, egal welche Saison.
                          setState(() => _season = null);
                          unawaited(_load());
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(P p, SkiDayText t, List<SkiDay> days) {
    final seasons = <SkiSeason?>[
      ...({_current, ?_season, for (final d in days) d.season}.toList()
        ..sort((a, b) => b.compareTo(a))),
      null,
    ];
    final list = [
      for (final d in days)
        if (_season == null || d.season == _season) d,
    ];
    final sum = SkiTotals.of(list);
    final most = list.fold(0.0, (m, d) => math.max(m, d.stats?.dropM ?? 0));
    final pending = list.any((d) => d.pending);
    return [
      SubTabs(
        [for (final s in seasons) s?.label ?? t.t.allTime],
        seasons.indexOf(_season),
        (i) => setState(() => _season = seasons[i]),
        key: const ValueKey('ski-season-tabs'),
        color: Pult.orange,
      ),
      const SizedBox(height: S.x3),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x6),
          child: Text(t.noDaysSeason,
              textAlign: TextAlign.center,
              style: F.body.copyWith(color: p.ink3)),
        )
      else ...[
        Surface(
          key: const ValueKey('ski-season-total'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                    child: Text(t.vert, style: F.cap.copyWith(color: p.ink2))),
                if (pending)
                  SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Pult.orangeFor(p.dark)),
                  ),
              ]),
              const SizedBox(height: S.x1),
              StripeDodge(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(sum.dropM == null ? '–' : t.drop(sum.dropM!),
                          style: Pult.digits(52, Pult.orangeFor(p.dark))),
                      if (sum.dropM != null) ...[
                        const SizedBox(width: S.x2),
                        Text(t.dropUnit, style: F.body.copyWith(color: p.ink3)),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final row in [
          [
            SkiScoreTile(
              label: t.days,
              value: '${sum.days}',
              unit: '',
              sub: sum.dropM == null || sum.vertDays == 0
                  ? null
                  : t.perDay(t.vertical(sum.dropM! / sum.vertDays)),
            ),
            SkiScoreTile(
              label: t.runsTitle,
              value: '${sum.runs}',
              unit: '',
              sub: t.lifts(sum.lifts),
            ),
          ],
          [
            SkiScoreTile(
              label: t.km,
              value: t.dist(sum.downhillM),
              unit: t.distUnit,
              sub: sum.timed == 0
                  ? null
                  : t.perDay('${t.dist(sum.downhillM / sum.timed)} '
                      '${t.distUnit}'),
            ),
            SkiScoreTile(
              label: t.top,
              value: sum.topMps == null
                  ? '–'
                  : formatSkiSpeed(sum.topMps!, t.t.units),
              unit: sum.topMps == null ? '' : skiSpeedUnit(t.t.units),
              sub: sum.topDay == null ? null : t.on(sum.topDay!.startMs),
            ),
          ],
        ]) ...[
          const SizedBox(height: S.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: row.first),
              const SizedBox(width: S.x3),
              Expanded(child: row.last),
            ],
          ),
        ],
        const SizedBox(height: S.x5),
        Surface(
          pad: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.daysOver, style: F.over.copyWith(color: p.ink3)),
              const SizedBox(height: S.x1),
              for (final (n, d) in list.indexed) ...[
                if (n > 0) Divider(color: p.line, height: 1),
                _DayRow(
                  d,
                  most: most,
                  year: _season == null,
                  busy: _opening == d.sessionId,
                  onTap: () => unawaited(_open(d)),
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow(this.day,
      {required this.most,
      required this.year,
      required this.busy,
      required this.onTap});

  final SkiDay day;

  /// Meiste Höhenmeter an einem Tag dieser Liste, für die Länge des Balkens.
  final double most;
  final bool year, busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), s = day.stats;
    final drop = s?.dropM, source = day.source ?? '';
    final sub = [
      if (s != null) ...[
        t.runs(s.runs),
        '${t.dist(s.downhillM)} ${t.distUnit}',
        if (s.topMps != null) t.t.speed(s.topMps!),
      ] else if (!day.pending)
        t.noGps,
    ].join(' · ');
    return Pressable(
      key: ValueKey('ski-day-${day.sessionId}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(t.day(day.startMs, year: year),
                        F.body.copyWith(color: p.ink)),
                    line(sub.isEmpty ? '…' : sub,
                        F.over.copyWith(color: p.ink2)),
                    if (source.startsWith(kGpxSource))
                      Text(t.source(source.substring(kGpxSource.length)),
                          style: F.over.copyWith(color: p.ink3)),
                  ],
                ),
              ),
              const SizedBox(width: S.x3),
              if (drop != null) ...[
                Expanded(
                  child: StripeDodge(
                    align: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(t.drop(drop), style: Pult.digits(22, p.ink)),
                          const SizedBox(width: S.x1),
                          Text(t.dropUnit,
                              style: F.over.copyWith(color: p.ink3)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: S.x2),
              ],
              SizedBox.square(
                dimension: 18,
                child: busy
                    ? CircularProgressIndicator(
                        strokeWidth: 2, color: Pult.orangeFor(p.dark))
                    : Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
              ),
            ]),
            if (drop != null && most > 0) ...[
              const SizedBox(height: S.x2),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: R.rPill,
                  child: LinearProgressIndicator(
                    value: (drop / most).clamp(0, 1),
                    minHeight: 4,
                    backgroundColor: p.track,
                    valueColor:
                        AlwaysStoppedAnimation(Pult.orangeFor(p.dark)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
