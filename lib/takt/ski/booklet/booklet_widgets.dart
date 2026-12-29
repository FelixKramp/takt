// Feature 22 – Bausteine des Pisten-Sammelhefts: Pistenschild, Haken, Zeile,
// Fortschrittskarte und Detailblatt.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart' show BigButton, Pressable, StatusCard, Surface;
import '../../../ui2/theme.dart';
import '../../look.dart';
import '../../pult_tokens.dart';
import '../../stripe/stripe.dart';
import '../run/run_screen.dart' show openRun;
import '../run/run_source.dart';
import '../run/run_track.dart' show runForRide;
import '../ski_models.dart' show SkiAnalysis;
import 'booklet_map.dart' show pisteInk;
import 'booklet_models.dart';
import 'booklet_store.dart' show BookletData;
import 'booklet_text.dart';

/// Text mit Zahlen darin, der dem Displaystreifen ausweicht.
Widget line(String text, TextStyle style, {int? maxLines}) => StripeDodge(
      line: true,
      child: Text(text,
          style: style,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis),
    );

/// Das runde Schild vom Pistenrand: gefüllt heißt gefahren, hohl heißt offen.
class PisteSign extends StatelessWidget {
  const PisteSign(this.item, {super.key, required this.done, this.size = 38});

  final BookletItem item;
  final bool done;
  final double size;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final i = item;
    final ink = i is ResortPiste ? pisteInk(i.difficulty, p) : p.ink2;
    // Auf dunklem Grund sind die Pistenfarben hell, darauf steht dunkle Schrift.
    final onInk = p.card;
    final fg = done ? onInk : ink;
    final icon = Icon(
      i is ResortLift
          ? switch (i.liftKind) {
              LiftKind.gondola || LiftKind.funicular => LucideIcons.cableCar,
              _ => LucideIcons.arrowUpRight,
            }
          : LucideIcons.mountainSnow,
      size: size * .46,
      color: fg,
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: EdgeInsets.all(size * .14),
      decoration: BoxDecoration(
        color: done ? ink : null,
        shape: BoxShape.circle,
        border: Border.all(color: ink, width: 2),
      ),
      child: i is ResortPiste && i.ref.isNotEmpty
          ? StripeDodge(
              align: .5,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(i.ref,
                    textScaler: TextScaler.noScaling,
                    style: F.cap.copyWith(
                        color: fg, fontWeight: FontWeight.w800)),
              ),
            )
          : icon,
    );
  }
}

/// Haken zum Antippen (A4). Von Hand gesetzte sind nur umrandet.
class BookletTick extends StatelessWidget {
  const BookletTick(this.progress, {super.key, this.onTap, this.label});

  final ItemProgress progress;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = Pult.orangeFor(p.dark);
    final auto = progress.rides.isNotEmpty, done = progress.done;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: auto ? accent : null,
          border: Border.all(color: done ? accent : p.line, width: 2),
        ),
        child: done
            ? Icon(LucideIcons.check, size: 16, color: auto ? p.card : accent)
            : null,
      ),
    );
  }
}

/// Eine Piste oder ein Lift in der Liste.
class BookletRow extends StatelessWidget {
  const BookletRow({
    super.key,
    required this.item,
    required this.progress,
    required this.year,
    this.onOpen,
    this.onTick,
  });

  final BookletItem item;
  final ItemProgress progress;

  /// Mit Jahreszahl, also in „Alle Zeiten".
  final bool year;
  final VoidCallback? onOpen, onTick;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c), i = item, g = progress;
    final best = g.best, speed = g.bestSpeedMps;
    final sub = [
      if (i is ResortLift && i.name.isNotEmpty) t.lift(i.liftKind),
      t.length(i.lengthM),
      if (g.rides.isNotEmpty) ...[
        t.rides(g.rides.length),
        t.last(t.day(g.lastMs!, year: year)),
      ] else if (g.manual)
        t.byHand
      else if (g.hiddenRides > 0)
        t.hidden(g.hiddenRides),
    ].join(' · ');
    final values = [
      if (best != null) BookletText.clock(best.durationSec!),
      if (speed != null) t.speed(speed),
    ];
    return Row(children: [
      Expanded(
        child: Pressable(
          key: ValueKey('booklet-item-${i.id}'),
          onTap: onOpen,
          semanticLabel:
              '${t.title(i)}, $sub${values.isEmpty ? '' : ', ${values.join(', ')}'}',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(children: [
              PisteSign(i, done: g.done),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(
                        t.title(i),
                        F.body.copyWith(
                            color: p.ink, fontWeight: FontWeight.w600),
                        maxLines: 2),
                    const SizedBox(height: 2),
                    line(sub, F.over.copyWith(color: p.ink3)),
                  ],
                ),
              ),
              if (values.isNotEmpty) ...[
                const SizedBox(width: S.x2),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (best != null)
                      StripeDodge(
                        align: 1,
                        child: Text(values.first,
                            style: Pult.digits(19, p.ink)),
                      ),
                    if (speed != null)
                      StripeDodge(
                        align: 1,
                        child: Text(values.last,
                            style: F.over.copyWith(color: p.ink2)),
                      ),
                  ],
                ),
              ],
            ]),
          ),
        ),
      ),
      BookletTick(g,
          key: ValueKey('booklet-tick-${i.id}'),
          onTap: onTick,
          label: '${g.done ? t.untick : t.tick}: ${t.title(i)}'),
    ]);
  }
}

/// „31 von 92 Pisten" und darunter das Heft als Punktbogen: ein Punkt je
/// Piste, gefüllt sobald sie gefahren ist.
class BookletProgressCard extends StatelessWidget {
  const BookletProgressCard(this.progress, {super.key});
  final ResortProgress progress;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = BookletText.of(c), g = progress;
    return Surface(
      key: const ValueKey('booklet-progress'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 3,
                child: _big(p, t.pistes, g.pistes, 40, t.percent(g.pistes.fraction)),
              ),
              if (g.lifts.total > 0)
                Expanded(flex: 2, child: _big(p, t.lifts, g.lifts, 26, null)),
            ],
          ),
          for (final d in PisteDifficulty.values)
            if (g.byDifficulty[d]!.total > 0) ...[
              const SizedBox(height: S.x4),
              Semantics(
                label: '${t.difficulty(d)}: ${t.count(g.byDifficulty[d]!)}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(t.difficulty(d),
                            style: F.cap.copyWith(color: p.ink2)),
                      ),
                      StripeDodge(
                        align: 1,
                        child: Text(t.count(g.byDifficulty[d]!),
                            style: F.cap.copyWith(
                                color: p.ink, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                    const SizedBox(height: S.x2),
                    _Dots(
                      done: [
                        for (final x in g.resort.pistes)
                          if (x.difficulty == d) g.of(x).done,
                      ],
                      color: pisteInk(d, p),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _big(P p, String label, CountOf n, double size, String? pct) =>
      Semantics(
        label: '$label: ${n.done}/${n.total}${pct == null ? '' : ', $pct'}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: F.cap.copyWith(color: p.ink2)),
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
                    Text('${n.done}',
                        style: Pult.digits(size, Pult.orangeFor(p.dark))),
                    Text(' / ${n.total}',
                        style: Pult.digits(size * .55, p.ink2)),
                    if (pct != null) ...[
                      const SizedBox(width: S.x2),
                      Text(pct, style: F.cap.copyWith(color: p.ink3)),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.done, required this.color});
  final List<bool> done;
  final Color color;

  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) {
        final d = done.length > 70 ? 7.0 : 10.0, gap = d * .5;
        final per = math.max(1, ((box.maxWidth + gap) / (d + gap)).floor());
        final rows = (done.length / per).ceil();
        return CustomPaint(
          size: Size(box.maxWidth, rows * (d + gap) - gap),
          painter: _DotsPainter(done, color, d, gap, per),
        );
      });
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.done, this.color, this.d, this.gap, this.per);
  final List<bool> done;
  final Color color;
  final double d, gap;
  final int per;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Paint()..color = color;
    final hollow = Paint()
      ..color = color.withValues(alpha: .45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var i = 0; i < done.length; i++) {
      final at = Offset((i % per) * (d + gap) + d / 2,
          (i ~/ per) * (d + gap) + d / 2);
      canvas.drawCircle(at, done[i] ? d / 2 : d / 2 - .6,
          done[i] ? full : hollow);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter o) =>
      o.color != color || o.per != per || o.d != d || o.done != done;
}

/// Griff und Rahmen aller Blätter im Sammelheft.
class BookletSheetFrame extends StatelessWidget {
  const BookletSheetFrame({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return TaktLook(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .88),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(S.x4, S.x2, S.x4,
                MediaQuery.viewInsetsOf(c).bottom + S.x5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                        color: p.ink2.withValues(alpha: .3),
                        borderRadius: R.rSm),
                  ),
                ),
                const SizedBox(height: S.x4),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<T?> showBookletSheet<T>(BuildContext c, Widget child) =>
    showModalBottomSheet<T>(
      context: c,
      isScrollControlled: true,
      sheetAnimationStyle: sheetMotion(c),
      backgroundColor: P.of(c).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(R.md)),
      ),
      builder: (_) => child,
    );

/// Detail einer Piste oder eines Lifts: Haken, Bestwerte, alle Fahrten.
class BookletDetailSheet extends StatefulWidget {
  const BookletDetailSheet({
    super.key,
    required this.data,
    required this.item,
    required this.season,
    required this.onToggle,
  });

  final ValueNotifier<BookletData> data;
  final BookletItem item;
  final SkiSeason? season;
  final VoidCallback onToggle;

  @override
  State<BookletDetailSheet> createState() => _BookletDetailSheetState();
}

class _BookletDetailSheetState extends State<BookletDetailSheet> {
  /// Feature 23 (B4): Fahrten, zu denen es eine erkannte Abfahrt gibt.
  final _linked = <(String, int)>{};
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    if (widget.item is ResortPiste) unawaited(_link());
  }

  /// Rechnet die Skitage dieser Piste nacheinander nach, neueste zuerst.
  Future<void> _link() async {
    final i = widget.item;
    final rides = [
      for (final r in widget.data.value.checkins.reversed)
        if (r.kind == i.kind && r.itemId == i.id) r,
    ];
    for (final id in {for (final r in rides) r.sessionId}) {
      if (!mounted) return;
      final day = await _day(id);
      if (day == null || !mounted) continue;
      setState(() => _linked.addAll([
            for (final r in rides)
              if (r.sessionId == id &&
                  runForRide(day, r.tsMs, r.durationMs) != null)
                (id, r.tsMs),
          ]));
    }
  }

  Future<SkiAnalysis?> _day(String sessionId) async {
    try {
      return await RunSource.instance.day(context, sessionId);
    } catch (_) {
      return null; // Die Fahrt bleibt dann einfach nicht antippbar.
    }
  }

  Future<void> _openRide(BookletCheckin r) async {
    if (_opening) return;
    _opening = true;
    final day = await _day(r.sessionId);
    final run =
        day == null ? null : runForRide(day, r.tsMs, r.durationMs);
    _opening = false;
    if (run == null || !mounted) return;
    unawaited(
        openRun(context, day: day!, run: run, sessionId: r.sessionId));
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
        valueListenable: widget.data,
        builder: (c, d, _) {
          final p = P.of(c), t = BookletText.of(c), i = widget.item;
          final season = widget.season;
          final g = d.progress(season).of(i);
          final best = g.best, speed = g.bestSpeedMps;
          return BookletSheetFrame(children: [
            Row(children: [
              PisteSign(i, done: g.done, size: 48),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(t.title(i), F.t2.copyWith(color: p.ink)),
                    const SizedBox(height: 2),
                    line(
                        [
                          switch (i) {
                            ResortPiste(:final difficulty) =>
                              t.difficulty(difficulty),
                            ResortLift(:final liftKind) => t.lift(liftKind),
                            _ => '',
                          },
                          t.length(i.lengthM),
                          season?.label ?? t.allTime,
                        ].join(' · '),
                        F.cap.copyWith(color: p.ink3)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: S.x4),
            if (g.rides.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _value(p, t.ridesTitle, '${g.rides.length}'),
                  if (best != null)
                    _value(p, t.bestTime, BookletText.clock(best.durationSec!)),
                  if (speed != null) _value(p, t.bestSpeed, t.speed(speed)),
                ],
              )
            else if (g.manual)
              Text(t.manualNote, style: F.cap.copyWith(color: p.ink2)),
            if (g.hiddenRides > 0) ...[
              const SizedBox(height: S.x2),
              line(t.hidden(g.hiddenRides), F.cap.copyWith(color: p.ink2)),
            ],
            const SizedBox(height: S.x4),
            BigButton(
              g.done
                  ? t.untick
                  : (g.hiddenRides > 0 ? t.countAgain : t.tick),
              key: const ValueKey('booklet-toggle'),
              icon: g.done ? LucideIcons.x : LucideIcons.check,
              soft: g.done,
              onTap: widget.onToggle,
            ),
            if (i is ResortPiste && i.timedLine == null) ...[
              const SizedBox(height: S.x4),
              StatusCard(t.noTiming, t.noTimingWhy, icon: LucideIcons.timerOff),
            ] else if (i is ResortPiste && best == null) ...[
              const SizedBox(height: S.x4),
              StatusCard(
                  t.bestTime, t.noTimeYet(variants: i.paths.length > 1),
                  icon: LucideIcons.timer),
            ],
            if (g.rides.isNotEmpty) ...[
              const SizedBox(height: S.x5),
              Text(t.ridesTitle, style: F.head.copyWith(color: p.ink)),
              const SizedBox(height: S.x1),
              for (final r in g.rides) _ride(p, t, i, r, best),
            ],
          ]);
        },
      );

  Widget _value(P p, String label, String v) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: F.over.copyWith(color: p.ink2)),
            const SizedBox(height: S.x1),
            StripeDodge(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(v, style: Pult.digits(24, p.ink)),
              ),
            ),
          ],
        ),
      );

  Widget _ride(P p, BookletText t, BookletItem i, BookletCheckin r,
      BookletCheckin? best) {
    final sec = r.durationSec, bestSec = best?.durationSec;
    final isBest = identical(r, best);
    final open = _linked.contains((r.sessionId, r.tsMs));
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      decoration:
          BoxDecoration(border: Border(top: BorderSide(color: p.line))),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(t.day(r.tsMs, year: true), F.body.copyWith(color: p.ink)),
              line(
                  [
                    t.time(r.tsMs),
                    if (r.maxSpeedMps != null) t.speed(r.maxSpeedMps!),
                  ].join(' · '),
                  F.over.copyWith(color: p.ink3)),
            ],
          ),
        ),
        if (i is ResortPiste && i.timedLine != null) ...[
          const SizedBox(width: S.x2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (sec == null)
                Text(t.noTime, style: F.cap.copyWith(color: p.ink3))
              else ...[
                StripeDodge(
                  align: 1,
                  child: Text(BookletText.clock(sec),
                      style: Pult.digits(
                          19, isBest ? Pult.orangeFor(p.dark) : p.ink)),
                ),
                StripeDodge(
                  align: 1,
                  child: Text(
                      isBest
                          ? t.best
                          : '+${BookletText.clock(sec - bestSec!)}',
                      style: F.over.copyWith(color: p.ink2)),
                ),
              ],
            ],
          ),
        ],
        // Der Platz ist immer da, damit nichts springt, wenn der Pfeil kommt.
        if (i is ResortPiste)
          SizedBox(
            width: 22,
            child: open
                ? Icon(LucideIcons.chevronRight, size: 18, color: p.ink3)
                : null,
          ),
      ]),
    );
    return open
        ? Pressable(
            key: ValueKey('booklet-ride-${r.tsMs}'),
            onTap: () => unawaited(_openRide(r)),
            child: row,
          )
        : row;
  }
}
