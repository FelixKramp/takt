// Feature 25, B2 – Zeitleiste eines Skitags: umstellen, kürzen, löschen.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../ui2/grammar.dart'
    show BigButton, NavBar, Pressable, StatusCard, Surface, confirmRemove;
import '../../../ui2/screens/log_workout.dart' show appOf;
import '../../../ui2/theme.dart';
import '../../look.dart';
import '../../pult_tokens.dart';
import '../../stripe/stripe.dart';
import '../booklet/booklet_widgets.dart'
    show BookletSheetFrame, line, showBookletSheet;
import '../booklet/off_main.dart';
import '../season/season_text.dart';
import '../ski_models.dart';
import 'ski_edits.dart';
import 'timeline.dart';

/// Woher der Skitag kommt und wohin die Korrekturen gehen, in Tests ersetzt.
class TimelineBackend {
  const TimelineBackend();

  Future<SkiTimeline?> load(BuildContext c, String sessionId) async {
    final route = await appOf(c)?.repo?.getWorkoutRoute(sessionId);
    if (route == null) return null;
    final raw = await skiExtrasRaw(sessionId);
    final points = route.points;
    return offMain(() => SkiTimeline(points,
        SkiTelemetryData.decode(raw.telemetry), SkiEdit.decode(raw.edits)));
  }

  Future<void> save(String sessionId, List<SkiEdit> edits) =>
      SkiEditStore.save(sessionId, edits);
}

/// Öffnet die Zeitleiste. `true`, wenn etwas geändert wurde.
Future<bool> openSkiTimeline(BuildContext c, String sessionId,
    {VoidCallback? onChanged}) async {
  var changed = false;
  await Navigator.of(c).push(MaterialPageRoute<void>(
    builder: (_) => TaktSkiTimelineScreen(
      sessionId: sessionId,
      onChanged: () {
        changed = true;
        onChanged?.call();
      },
    ),
  ));
  return changed;
}

class TaktSkiTimelineScreen extends StatefulWidget {
  const TaktSkiTimelineScreen({
    super.key,
    required this.sessionId,
    this.onChanged,
    this.backend = const TimelineBackend(),
  });

  final String sessionId;
  final VoidCallback? onChanged;
  final TimelineBackend backend;

  @override
  State<TaktSkiTimelineScreen> createState() => _TaktSkiTimelineScreenState();
}

class _TaktSkiTimelineScreenState extends State<TaktSkiTimelineScreen> {
  SkiTimeline? _line;
  SkiAnalysis? _ski;
  bool _failed = false, _busy = false, _showedSnack = false;
  ScaffoldMessengerState? _messenger;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    if (_showedSnack) _messenger?.hideCurrentSnackBar();
    super.dispose();
  }

  Future<void> _load() async {
    SkiTimeline? line;
    SkiAnalysis? ski;
    try {
      line = await widget.backend.load(context, widget.sessionId);
      final l = line;
      ski = l == null ? null : await offMain(l.analyze);
    } catch (_) {
      // Unten gemeldet.
    }
    if (!mounted) return;
    setState(() {
      _line = line;
      _ski = ski;
      _failed = ski == null;
    });
  }

  Future<void> _apply(List<SkiEdit> edits, {bool undo = false}) async {
    final old = _line;
    if (old == null || _busy) return;
    setState(() => _busy = true);
    final t = SkiDayText.of(context);
    final app = appOf(context);
    final messenger = _messenger ?? ScaffoldMessenger.maybeOf(context);
    void showSnack(SnackBar bar) {
      _showedSnack = true;
      messenger
        ?..clearSnackBars()
        ..showSnackBar(bar);
    }
    try {
      final next = old.withEdits(edits);
      final ski = await offMain(next.analyze);
      if (ski == null) {
        if (mounted) {
          showSnack(SnackBar(
            persist: false,
            duration: const Duration(seconds: 4),
            content: Text(t.nothingLeft),
          ));
        }
        return;
      }
      await widget.backend.save(widget.sessionId, edits);
      app?.insightsRevision.value++;
      widget.onChanged?.call();
      if (!mounted) return;
      setState(() {
        _line = next;
        _ski = ski;
      });
      showSnack(SnackBar(
        persist: false,
        duration: const Duration(seconds: 4),
        content: Text(t.changed),
        action: undo
            ? null
            : SnackBarAction(
                label: t.undo,
                onPressed: () {
                  if (mounted) unawaited(_apply(old.edits, undo: true));
                },
              ),
      ));
    } catch (_) {
      if (mounted) {
        showSnack(SnackBar(
          persist: false,
          duration: const Duration(seconds: 4),
          content: Text('${t.t.failed}. ${t.t.failedWhy}'),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(TimelineSpan s) async {
    final day = _line!;
    final add = await showBookletSheet<List<SkiEdit>>(
        context, SpanSheet(span: s, ski: _ski!, lastMs: day.points.last.tsMs));
    if (add != null && add.isNotEmpty && mounted) {
      await _apply([...day.edits, ...add]);
    }
  }

  Future<void> _restore() async {
    final t = SkiDayText.of(context);
    final ok = await confirmRemove(context,
        title: t.restoreTitle,
        body: t.restoreWhy,
        remove: t.restoreYes,
        keep: t.cancel);
    if (ok && mounted) await _apply(const []);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), ski = _ski, day = _line;
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: Builder(builder: (_) => NavBar(t.timeline)),
              ),
              SizedBox(
                height: 2,
                child: _busy
                    ? LinearProgressIndicator(
                        color: Pult.orangeFor(p.dark),
                        backgroundColor: p.track)
                    : null,
              ),
              Expanded(
                child: _failed
                    ? ListView(
                        padding: const EdgeInsets.all(S.x4),
                        children: [
                          StatusCard(t.t.failed, t.t.failedWhy,
                              fix: t.t.again,
                              onFix: () => unawaited(_load())),
                        ],
                      )
                    : ski == null || day == null
                        ? const SizedBox()
                        : _content(p, t, day, ski),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(P p, SkiDayText t, SkiTimeline day, SkiAnalysis ski) {
    final spans = day.spans(ski);
    final drop = ski.totalVerticalDropM;
    return ListView(
      padding: const EdgeInsets.fromLTRB(S.x4, S.x1, S.x4, S.x10),
      children: [
        line(
            [
              t.runs(ski.runCount),
              t.lifts(ski.liftCount),
              if (drop != null) t.vertical(drop),
            ].join(' · '),
            F.head.copyWith(color: p.ink)),
        const SizedBox(height: S.x1),
        Text(t.timelineHint,
            style: F.cap.copyWith(color: p.ink2, height: 1.4)),
        const SizedBox(height: S.x4),
        Surface(
          pad: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Column(children: [
            for (final (n, s) in spans.indexed) ...[
              if (n > 0) Divider(color: p.line, height: 1),
              _SpanRow(
                s,
                onTap: _busy
                    ? null
                    : s.kind == SpanKind.deleted
                        ? () => unawaited(
                            _apply(day.undeleted(s.fromMs, s.toMs)))
                        : s.editable
                            ? () => unawaited(_pick(s))
                            : null,
              ),
            ],
          ]),
        ),
        if (day.edits.any((e) => e.deletes)) ...[
          const SizedBox(height: S.x3),
          Text(t.loadNote, style: F.over.copyWith(color: p.ink3)),
        ],
        if (day.edits.isNotEmpty) ...[
          const SizedBox(height: S.x5),
          BigButton(
            t.restore,
            key: const ValueKey('ski-edit-restore'),
            icon: LucideIcons.undo2,
            soft: true,
            onTap: _busy ? null : () => unawaited(_restore()),
          ),
        ],
      ],
    );
  }
}

(IconData, Color) _look(SpanKind k, P p) => switch (k) {
      SpanKind.downhill => (LucideIcons.trendingDown, Pult.orangeFor(p.dark)),
      SpanKind.lift => (
          LucideIcons.cableCar,
          p.dark ? Pult.blueOnDark : Pult.blue
        ),
      SpanKind.pause => (LucideIcons.coffee, p.ink3),
      SpanKind.lost => (LucideIcons.satelliteDish, p.ink3),
      SpanKind.deleted => (LucideIcons.trash2, p.ink3),
    };

String _title(SpanKind k, SkiSegment? s, SkiDayText t) => switch (k) {
      SpanKind.downhill => s?.runIndex == null
          ? t.kind(SkiSegmentKind.downhill)
          : t.run(s!.runIndex!),
      SpanKind.lift => t.kind(SkiSegmentKind.lift),
      SpanKind.pause => t.kind(SkiSegmentKind.pause),
      SpanKind.lost => t.lost,
      SpanKind.deleted => t.deleted,
    };

class _SpanRow extends StatelessWidget {
  const _SpanRow(this.span, {this.onTap});
  final TimelineSpan span;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), s = span;
    final (icon, color) = _look(s.kind, p);
    final gone = s.kind == SpanKind.deleted;
    final seg = s.segment;
    final quiet = seg == null;
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: quiet ? S.x2 : S.x3),
      child: Row(children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: S.x3),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(
                  _title(s.kind, seg, t),
                  (quiet ? F.cap : F.body).copyWith(
                      color: gone || quiet ? p.ink2 : p.ink,
                      decoration: gone ? TextDecoration.lineThrough : null)),
              line(
                  '${t.t.time(s.fromMs)}–${t.t.time(s.toMs)} · '
                  '${t.duration(s.durationMs)}',
                  F.over.copyWith(color: p.ink3)),
              if (s.byHand && !gone)
                Text(t.edited,
                    style: F.over.copyWith(color: Pult.orangeFor(p.dark))),
            ],
          ),
        ),
        if (seg != null) ...[
          const SizedBox(width: S.x2),
          Expanded(
            child: StripeDodge(
              align: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(t.vertical(seg.elevationDeltaM.abs()),
                    style: F.cap.copyWith(color: p.ink2)),
              ),
            ),
          ),
        ],
        if (gone)
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(t.undelete,
                  style: F.cap.copyWith(color: Pult.orangeFor(p.dark))),
            ),
          )
        else
          SizedBox(
            width: 24,
            child: onTap == null
                ? null
                : Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ),
      ]),
    );
    return onTap == null
        ? row
        : Pressable(
            key: ValueKey('ski-span-${s.fromMs}'), onTap: onTap, child: row);
  }
}

/// Ein Abschnitt: Teil wählen, dann umstellen, kürzen oder löschen. Gibt die
/// neuen Korrekturen zurück.
class SpanSheet extends StatefulWidget {
  const SpanSheet(
      {super.key, required this.span, required this.ski, required this.lastMs});
  final TimelineSpan span;
  final SkiAnalysis ski;

  /// Letzter Punkt der Aufnahme.
  final int lastMs;

  @override
  State<SpanSheet> createState() => _SpanSheetState();
}

class _SpanSheetState extends State<SpanSheet> {
  late final int _lo = widget.span.pickFrom!, _hi = widget.span.pickTo!;
  late int _from = _lo, _to = _hi;

  /// Nur wo sich ein Teil sinnvoll wählen lässt.
  bool get _long => _hi - _lo >= 20000;
  bool get _whole => _from == _lo && _to == _hi;

  late final List<(double, double)> _alt = [
    for (final q in widget.ski.profile)
      if (q.altM != null && q.tsMs >= _lo && q.tsMs <= _hi)
        ((q.tsMs - _lo) / math.max(1, _hi - _lo), q.altM!),
  ];

  void _done(List<SkiEdit> edits) => Navigator.of(context).pop(edits);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), t = SkiDayText.of(c), s = widget.span;
    final (icon, color) = _look(s.kind, p);
    final now = switch (s.kind) {
      SpanKind.downhill => SkiSegmentKind.downhill,
      SpanKind.lift => SkiSegmentKind.lift,
      _ => SkiSegmentKind.pause,
    };
    return BookletSheetFrame(children: [
      Row(children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: S.x3),
        Expanded(
            child: line(_title(s.kind, s.segment, t),
                F.t2.copyWith(color: p.ink))),
        line(t.duration(_to - _from), F.body.copyWith(color: p.ink2)),
      ]),
      const SizedBox(height: S.x4),
      if (_alt.length > 2)
        SizedBox(
          height: 72,
          child: CustomPaint(
            painter: _SpanPainter(
              _alt,
              from: (_from - _lo) / math.max(1, _hi - _lo),
              to: (_to - _lo) / math.max(1, _hi - _lo),
              color: color,
              rest: p.line,
            ),
          ),
        ),
      if (_long) ...[
        SliderTheme(
          data: SliderTheme.of(c).copyWith(
            activeTrackColor: color,
            inactiveTrackColor: p.line,
            thumbColor: color,
            overlayColor: color.withValues(alpha: .12),
            // Kurve und Griffe sollen übereinander liegen.
            rangeTrackShape: const _FullTrack(),
          ),
          child: RangeSlider(
            key: const ValueKey('ski-span-range'),
            values: RangeValues(_from.toDouble(), _to.toDouble()),
            min: _lo.toDouble(),
            max: _hi.toDouble(),
            semanticFormatterCallback: (v) => t.second(v.round()),
            onChanged: (r) {
              if (r.end - r.start < 5000) return;
              setState(() {
                _from = r.start.round();
                _to = r.end.round();
              });
            },
          ),
        ),
        Row(children: [
          for (final (n, (label, ms)) in [(t.from, _from), (t.to, _to)].indexed)
            Expanded(
              child: Column(
                crossAxisAlignment:
                    n == 0 ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                children: [
                  Text(label, style: F.over.copyWith(color: p.ink3)),
                  line(t.second(ms), F.cap.copyWith(color: p.ink)),
                ],
              ),
            ),
        ]),
        const SizedBox(height: S.x2),
        Text(t.part, style: F.over.copyWith(color: p.ink3)),
      ],
      const SizedBox(height: S.x5),
      Text(t.was, style: F.cap.copyWith(color: p.ink2)),
      const SizedBox(height: S.x2),
      Row(children: [
        for (final k in SkiSegmentKind.values) ...[
          if (k.index > 0) const SizedBox(width: S.x2),
          Expanded(
            child: Semantics(
              selected: k == now,
              child: Pressable(
                key: ValueKey('ski-span-as-${k.name}'),
                onTap: k == now ? null : () => _done([SkiEdit(_from, _to, k)]),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: S.tap),
                  decoration: BoxDecoration(
                    color: k == now ? p.ink : null,
                    borderRadius: R.rSm,
                    border: Border.all(color: k == now ? p.ink : p.line),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(t.kind(k),
                        style: F.body
                            .copyWith(color: k == now ? p.card : p.ink)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
      const SizedBox(height: S.x4),
      if (!_whole) ...[
        BigButton(
          t.keepPart,
          key: const ValueKey('ski-span-trim'),
          icon: LucideIcons.scissors,
          soft: true,
          onTap: () => _done([
            if (_from > _lo) SkiEdit.delete(_lo, _from - 1),
            if (_to < _hi) SkiEdit.delete(_to + 1, _hi),
          ]),
        ),
        const SizedBox(height: S.x2),
      ],
      _action(p, 'delete', LucideIcons.trash2, _whole ? t.deleteAll : t.deletePart,
          null, () => _done([SkiEdit.delete(_from, _to)])),
      if (_to < widget.lastMs || _from > _lo) ...[
        Divider(color: p.line, height: 1),
        _action(p, 'rest', LucideIcons.chevronsRight, t.deleteRest,
            t.deleteRestWhy, () => _done([SkiEdit.delete(_from, widget.lastMs)])),
      ],
    ]);
  }

  Widget _action(P p, String key, IconData icon, String title, String? sub,
          VoidCallback onTap) =>
      Pressable(
        key: ValueKey('ski-span-$key'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Row(children: [
            Icon(icon, size: 18, color: p.on(C.red)),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: F.body.copyWith(color: p.ink)),
                  if (sub != null)
                    Text(sub, style: F.over.copyWith(color: p.ink3)),
                ],
              ),
            ),
          ]),
        ),
      );
}

/// Die Leiste reicht von Rand zu Rand, wie die Kurve darüber.
class _FullTrack extends RoundedRectRangeSliderTrackShape {
  const _FullTrack();
  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final h = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(offset.dx,
        offset.dy + (parentBox.size.height - h) / 2, parentBox.size.width, h);
  }
}

/// Höhe über die Zeit, der gewählte Teil farbig.
class _SpanPainter extends CustomPainter {
  const _SpanPainter(this.alt,
      {required this.from,
      required this.to,
      required this.color,
      required this.rest});
  final List<(double, double)> alt;
  final double from, to;
  final Color color, rest;

  @override
  void paint(Canvas canvas, Size size) {
    final ys = alt.map((e) => e.$2);
    final lo = ys.reduce(math.min);
    final span = math.max(10.0, ys.reduce(math.max) - lo);
    final path = Path();
    for (final (i, (x, y)) in alt.indexed) {
      final o = Offset(x * size.width,
          size.height - 3 - (y - lo) / span * (size.height - 6));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, pen..color = rest);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(
          from * size.width, 0, to * size.width, size.height))
      ..drawPath(path, pen..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_SpanPainter old) =>
      old.from != from || old.to != to || old.color != color;
}
