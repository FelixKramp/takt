// Feature 22 – Einstiege ins Pisten-Sammelheft (A7): die Zeile im Ski-Setup
// und die Karte in der Ski-Zusammenfassung. Sonst taucht das Heft nirgends auf.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart' show BigButton, Pressable, Surface;
import '../../../ui2/theme.dart';
import '../../pult_tokens.dart';
import '../../stripe/stripe.dart';
import 'booklet_models.dart';
import 'booklet_screen.dart';
import 'booklet_search.dart';
import 'booklet_store.dart';
import 'booklet_text.dart';
import 'booklet_widgets.dart';

/// Zeile im Setup: „Pisten-Sammelheft · 2 Gebiete geladen".
class TaktBookletSetupRow extends StatefulWidget {
  const TaktBookletSetupRow({super.key, this.count = BookletStore.resortCount});
  final Future<int> Function() count;

  @override
  State<TaktBookletSetupRow> createState() => _TaktBookletSetupRowState();
}

class _TaktBookletSetupRowState extends State<TaktBookletSetupRow> {
  int? _n;

  @override
  void initState() {
    super.initState();
    BookletStore.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    BookletStore.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = await widget.count();
      if (mounted) setState(() => _n = n);
    } catch (_) {
      // Die Zeile bleibt ohne Anzahl nutzbar.
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c), n = _n;
    return Pressable(
      key: const ValueKey('takt-booklet-setup'),
      onTap: () => unawaited(openBooklet(c)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          Icon(LucideIcons.bookCheck, size: 17, color: p.ink2),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.booklet, style: F.body.copyWith(color: p.ink)),
                line(n == null || n == 0 ? t.findTitle : t.loaded(n),
                    F.over.copyWith(color: p.ink3)),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
        ]),
      ),
    );
  }
}

/// Was die Karte der Zusammenfassung zeigt. [resorts] = geladene Gebiete.
class BookletDay {
  const BookletDay(this.resorts, this.days);
  final int resorts;
  final List<SkiDayInResort> days;

  /// Wartet laufende Abgleiche ab. Wurde dieser Tag noch nie abgeglichen,
  /// holt sie das nach.
  static Future<BookletDay> load(String sessionId) async {
    await BookletStore.idle;
    final n = await BookletStore.resortCount();
    if (n == 0) return const BookletDay(0, []);
    var days = await BookletStore.sessionDay(sessionId);
    if (days.isEmpty) {
      await BookletStore.matchSession(sessionId, silent: true);
      days = await BookletStore.sessionDay(sessionId);
    }
    return BookletDay(n, days);
  }
}

/// Sammelheft-Karte in der Ski-Zusammenfassung.
class TaktSkiDayCard extends StatefulWidget {
  const TaktSkiDayCard(
      {super.key, required this.sessionId, this.load = BookletDay.load});
  final String sessionId;
  final Future<BookletDay> Function(String sessionId) load;

  @override
  State<TaktSkiDayCard> createState() => _TaktSkiDayCardState();
}

class _TaktSkiDayCardState extends State<TaktSkiDayCard> {
  BookletDay? _day;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    BookletStore.revision.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(TaktSkiDayCard old) {
    super.didUpdateWidget(old);
    if (old.sessionId != widget.sessionId) _load();
  }

  @override
  void dispose() {
    BookletStore.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final run = ++_run;
    try {
      final d = await widget.load(widget.sessionId);
      if (mounted && run == _run) setState(() => _day = d);
    } catch (_) {
      // Ohne Sammelheft bleibt die Zusammenfassung, wie sie ist.
    }
  }

  Future<void> _loadResort() async {
    final id = await openResortSearch(context);
    if (id != null && mounted) await _load();
  }

  @override
  Widget build(BuildContext c) {
    final d = _day;
    if (d == null) return const SizedBox.shrink();
    final p = P.of(c), t = BookletText.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x4),
      child: Surface(
        key: const ValueKey('takt-booklet-day'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.cardTitle, style: F.over.copyWith(color: p.ink3)),
            const SizedBox(height: S.x3),
            if (d.resorts == 0) ...[
              Text(t.dayEmptyWhy,
                  style: F.body.copyWith(color: p.ink2, height: 1.4)),
              const SizedBox(height: S.x4),
              BigButton(t.findTitle,
                  key: const ValueKey('takt-booklet-day-load'),
                  icon: LucideIcons.plus,
                  onTap: _loadResort),
            ] else if (d.days.isEmpty) ...[
              Text(t.dayNoMatch, style: F.body.copyWith(color: p.ink2)),
              const SizedBox(height: S.x4),
              BigButton(t.addResort,
                  key: const ValueKey('takt-booklet-day-load'),
                  icon: LucideIcons.plus,
                  soft: true,
                  onTap: _loadResort),
              const SizedBox(height: S.x3),
              BigButton(t.openBooklet,
                  soft: true, onTap: () => unawaited(openBooklet(c))),
            ] else
              for (final (n, r) in d.days.indexed) ...[
                if (n > 0) const SizedBox(height: S.x6),
                _DayInResort(r),
              ],
          ],
        ),
      ),
    );
  }
}

class _DayInResort extends StatelessWidget {
  const _DayInResort(this.day);
  final SkiDayInResort day;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c);
    final pistes = [
      for (final e in day.entries) if (e.item.kind == BookletKind.piste) e,
    ];
    final lifts = [
      for (final e in day.entries) if (e.item.kind == BookletKind.lift) e,
    ];
    final fresh = day.entries.where((e) => e.isNew).length;
    final bests = [for (final e in pistes) if (e.newBest != null) e];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line(day.resort.name, F.head.copyWith(color: p.ink)),
        const SizedBox(height: 2),
        line(
            [
              if (pistes.isNotEmpty) t.dayPistes(pistes.length),
              if (lifts.isNotEmpty) t.dayLifts(lifts.length),
              if (fresh > 0) t.dayNew(fresh),
            ].join(' · '),
            F.cap.copyWith(color: p.ink2)),
        if (bests.isNotEmpty) ...[
          const SizedBox(height: S.x3),
          for (final e in bests) _best(p, t, e),
        ],
        for (final group in [pistes, lifts])
          if (group.isNotEmpty) ...[
            const SizedBox(height: S.x3),
            for (final e in group) _entry(p, t, e),
          ],
        const SizedBox(height: S.x4),
        BigButton(
          t.openBooklet,
          key: ValueKey('takt-booklet-day-open-${day.resort.id}'),
          soft: true,
          onTap: () => unawaited(openBooklet(c, resortId: day.resort.id)),
        ),
      ],
    );
  }

  Widget _best(P p, BookletText t, SessionEntry e) => Container(
        margin: const EdgeInsets.only(bottom: S.x2),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
        decoration: BoxDecoration(
            color: p.wash(Pult.orange), borderRadius: R.rSm),
        child: Row(children: [
          Icon(LucideIcons.timer, size: 18, color: p.on(Pult.orange)),
          const SizedBox(width: S.x2),
          Expanded(
            child: line('${t.newBest}: ${t.title(e.item)}',
                F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: S.x2),
          StripeDodge(
            align: 1,
            child: Text(BookletText.clock(e.newBest!.durationSec!),
                style: Pult.digits(20, p.on(Pult.orange))),
          ),
        ]),
      );

  Widget _entry(P p, BookletText t, SessionEntry e) => Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x1),
        child: Row(children: [
          PisteSign(e.item, done: true, size: 28),
          const SizedBox(width: S.x3),
          Expanded(
            child: line(t.title(e.item), F.cap.copyWith(color: p.ink),
                maxLines: 2),
          ),
          if (e.rides.length > 1) ...[
            const SizedBox(width: S.x2),
            StripeDodge(
              align: 1,
              child: Text('${e.rides.length}×',
                  style: F.cap.copyWith(color: p.ink3)),
            ),
          ],
          if (e.isNew) ...[
            const SizedBox(width: S.x2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: 2),
              decoration: BoxDecoration(
                  color: p.wash(Pult.orange), borderRadius: R.rPill),
              child: Text(t.isNew,
                  style: F.over.copyWith(
                      color: p.on(Pult.orange), fontWeight: FontWeight.w700)),
            ),
          ],
        ]),
      );
}
