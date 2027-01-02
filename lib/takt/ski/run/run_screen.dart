// Feature 23 – Die Seite einer einzelnen Abfahrt (B4–B7): Karte, Profil und
// ein Punkt, der auf beiden gemeinsam läuft, von Hand oder abgespielt.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/journal_fields.dart' show formatMinuteOfDay;
import '../../../l10n/decimal_text.dart' show displayFixed;
import '../../../ui2/grammar.dart' show Pressable, Surface;
import '../../../ui2/theme.dart';
import '../../header.dart';
import '../../look.dart';
import '../../pult_tokens.dart';
import '../../stripe/stripe.dart';
import '../booklet/basemap_layer.dart';
import '../booklet/booklet_text.dart';
import '../booklet/booklet_widgets.dart' show PisteSign, line;
import '../ski_live_view.dart';
import '../ski_models.dart';
import 'run_painters.dart';
import 'run_source.dart';
import 'run_text.dart';
import 'run_track.dart';

/// So viel schneller als in echt läuft „Abspielen".
const double kRunPlaySpeed = 10;

Future<void> openRun(BuildContext c,
        {required SkiAnalysis day, required SkiRun run, String? sessionId}) =>
    Navigator.of(c).push(MaterialPageRoute<void>(
      builder: (_) => TaktRunScreen(day: day, run: run, sessionId: sessionId),
    ));

class TaktRunScreen extends StatefulWidget {
  const TaktRunScreen(
      {super.key, required this.day, required this.run, this.sessionId});

  final SkiAnalysis day;
  final SkiRun run;

  /// Für die Piste aus dem Sammelheft. Ohne Kennung fehlt sie einfach.
  final String? sessionId;

  @override
  State<TaktRunScreen> createState() => _TaktRunScreenState();
}

class _TaktRunScreenState extends State<TaktRunScreen>
    with SingleTickerProviderStateMixin {
  late final RunTrack _track = RunTrack.of(widget.day, widget.run);

  /// Stelle auf der Abspiel-Uhr in Sekunden und der Messpunkt dazu.
  final _at = ValueNotifier<double>(0);
  final _index = ValueNotifier<int>(0);
  final _playing = ValueNotifier<bool>(false);

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  Timer? _steps;

  final _scroll = ScrollController();
  RunPlace? _place;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _at.addListener(() => _index.value = _track.nearest(_at.value));
    unawaited(_loadPlace());
  }

  Future<void> _loadPlace() async {
    final id = widget.sessionId;
    if (id == null) return;
    try {
      final place = await RunSource.instance.place(id, widget.day, widget.run);
      if (mounted) setState(() => _place = place);
    } catch (_) {
      // Ohne Sammelheft fehlt nur die Piste, der Verlauf steht trotzdem.
    }
  }

  @override
  void dispose() {
    _steps?.cancel();
    _ticker.dispose();
    _at.dispose();
    _index.dispose();
    _playing.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── Bewegen ──────────────────────────────────────────────────────────────

  void _tick(Duration now) {
    // Nach einem Ruckler nicht springen.
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _advance(dt.clamp(0.0, .1) * kRunPlaySpeed);
  }

  void _advance(double s) {
    final next = _at.value + s;
    _at.value = next.clamp(0.0, _track.playEnd);
    if (next >= _track.playEnd) _stop();
  }

  void _toggle() {
    if (_playing.value) return _stop();
    if (_at.value >= _track.playEnd) _at.value = 0;
    _playing.value = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      // Animationen sind im System aus: Der Punkt springt einmal je Sekunde.
      _steps = Timer.periodic(
          const Duration(seconds: 1), (_) => _advance(kRunPlaySpeed));
    } else {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _stop() {
    _steps?.cancel();
    _ticker.stop();
    _playing.value = false;
  }

  void _goTo(int index) {
    _stop();
    _at.value = _track.playS[index];
  }

  /// Aus der Liste unten angesprungen: Karte und Punkt sollen zu sehen sein.
  void _jump(int index) {
    _goTo(index);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      unawaited(_scroll.animateTo(0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic));
    }
  }

  // ── Aufbau ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), x = RunText.of(c), run = widget.run;
    final at = run.startAt;
    final gaps = _track.gap.contains(true);
    return TaktLook(
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: S.x4),
              child: TaktHeader(
                x.title(run.index),
                back: true,
                sub: line(
                    '${x.t.day(run.startTsMs, year: true)} · '
                    '${formatMinuteOfDay(at.hour * 60 + at.minute)}',
                    F.cap.copyWith(color: p.ink2)),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: S.x3,
                  children: [
                    _map(p, x),
                    _readout(p, x),
                    _profile(p, x, gaps),
                    ?_spots(p, x),
                    _values(p, x),
                    ?_bands(p, x),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _map(P p, RunText x) {
    final pistes = _place?.pistes ?? const <RunPiste>[];
    // Quer gehalten höchstens der halbe Schirm, sonst wäre nur Karte zu sehen.
    final screen = MediaQuery.sizeOf(context);
    return Surface(
      key: const ValueKey('run-map-card'),
      pad: EdgeInsets.zero,
      child: Column(children: [
        AspectRatio(
          aspectRatio: math.max(1.2, screen.width / screen.height * 2),
          child: _RunMap(
            track: _track,
            place: _place,
            at: _at,
            label: '${x.title(widget.run.index)}. ${x.t.mapName}',
            onPick: _goTo,
          ),
        ),
        for (final r in pistes) _piste(p, x, r),
      ]),
    );
  }

  /// Die Piste aus dem Sammelheft, mit Platz und Abstand zur Bestzeit.
  Widget _piste(P p, RunText x, RunPiste r) {
    final sec = r.sec, best = r.bestSec;
    return Container(
      key: ValueKey('run-piste-${r.piste.id}'),
      padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
      decoration:
          BoxDecoration(border: Border(top: BorderSide(color: p.line))),
      child: Row(children: [
        PisteSign(r.piste, done: true),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(x.t.title(r.piste),
                  F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  maxLines: 2),
              line(
                  [
                    x.t.difficulty(r.piste.difficulty),
                    if (best != null) x.rank(r.rank, r.timed.length),
                  ].join(' · '),
                  F.over.copyWith(color: p.ink2)),
            ],
          ),
        ),
        if (sec != null) ...[
          const SizedBox(width: S.x2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              StripeDodge(
                align: 1,
                child: Text(BookletText.clock(sec),
                    style: Pult.digits(
                        19, sec == best ? Pult.orangeFor(p.dark) : p.ink)),
              ),
              if (best != null)
                StripeDodge(
                  align: 1,
                  child: Text(
                      sec == best
                          ? x.t.best
                          : '+${BookletText.clock(sec - best)}',
                      style: F.over.copyWith(color: p.ink2)),
                ),
            ],
          ),
        ],
      ]),
    );
  }

  /// Abspielen und die Werte an der gezeigten Stelle.
  Widget _readout(P p, RunText x) {
    final t = _track, u = x.t.units;
    final hasPulse = t.hr.any((v) => v != null);
    Widget value(String? v, String label, Color ink) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StripeDodge(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(v ?? '–', style: Pult.digits(20, ink)),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(label, style: F.over.copyWith(color: p.ink2)),
              ),
            ],
          ),
        );
    return Surface(
      key: const ValueKey('run-readout'),
      child: Row(children: [
        ValueListenableBuilder(
          valueListenable: _playing,
          builder: (_, on, _) => Pressable(
            key: const ValueKey('run-play'),
            semanticLabel: on ? x.pause : x.play,
            onTap: _toggle,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                  color: Pult.orangeFor(p.dark), shape: BoxShape.circle),
              child: Icon(on ? LucideIcons.pause : LucideIcons.play,
                  size: 24, color: p.card),
            ),
          ),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: _index,
            builder: (_, i, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: S.x2,
              children: [
                value(
                    t.speedMps[i] == null
                        ? null
                        : formatSkiSpeed(t.speedMps[i]!, u),
                    skiSpeedUnit(u),
                    Pult.orangeFor(p.dark)),
                value(t.altM[i] == null ? null : formatSkiVert(t.altM[i]!, u),
                    '${x.altitude} ${u?.elevationUnit ?? 'm'}', p.ink),
                value(
                    t.slopeDeg[i] == null ? null : '${t.slopeDeg[i]!.round()}°',
                    x.slope,
                    p.ink),
                if (hasPulse)
                  value(t.hr[i]?.toString(), x.pulse, p.ink),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _profile(P p, RunText x, bool gaps) {
    final u = x.t.units, t = _track, unit = u?.elevationUnit ?? 'm';
    String at(String what, double? alt) =>
        alt == null ? what : '$what ${formatSkiVert(alt, u)} $unit';
    Widget key(Color c, String text, {bool dash = false}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: dash ? 14 : 9,
              height: dash ? 3 : 9,
              decoration: BoxDecoration(color: c, borderRadius: R.rPill),
            ),
            const SizedBox(width: S.x1),
            Flexible(child: line(text, F.over.copyWith(color: p.ink2))),
          ],
        );
    return Surface(
      key: const ValueKey('run-profile-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(x.course, style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x3),
          SizedBox(height: 150, child: _RunProfile(
            track: t,
            at: _at,
            index: _index,
            label: x.course,
            describe: (i) => [
              x.after(t.distM[i]),
              if (t.speedMps[i] != null) x.t.speed(t.speedMps[i]!),
              if (t.slopeDeg[i] != null) '${t.slopeDeg[i]!.round()}°',
            ].join(', '),
            onPick: _goTo,
          )),
          const SizedBox(height: S.x2),
          Row(children: [
            Expanded(
                child: line(at(x.start, t.altM.first),
                    F.over.copyWith(color: p.ink2))),
            StripeDodge(
              align: 1,
              child: Text(at(x.finish, t.altM.last),
                  style: F.over.copyWith(color: p.ink2)),
            ),
          ]),
          const SizedBox(height: S.x3),
          Wrap(spacing: S.x4, runSpacing: S.x1, children: [
            key(gradeInk(SkiSlopeGrade.blue, p), x.blue),
            key(gradeInk(SkiSlopeGrade.red, p), x.red),
            key(gradeInk(SkiSlopeGrade.black, p), x.black),
            key(Pult.orangeFor(p.dark), x.speed, dash: true),
          ]),
          if (gaps) ...[
            const SizedBox(height: S.x2),
            Text(x.gapNote, style: F.over.copyWith(color: p.ink3)),
          ],
        ],
      ),
    );
  }

  /// Stellen zum Anspringen.
  Widget? _spots(P p, RunText x) {
    final t = _track;
    final rows = [
      if (t.fastest case final i?)
        if (t.run.maxSpeedMps case final top?)
          ('fastest', x.fastest, x.t.speed(top), i),
      if (t.steepest case final i?)
        ('steepest', x.steepest, '${t.slopeDeg[i]!.round()}°', i),
      if (t.halt case final h?)
        (
          'halt',
          x.halt,
          h.sec < 60 ? '${h.sec} s' : BookletText.clock(h.sec),
          h.index
        ),
    ];
    if (rows.isEmpty) return null;
    return Surface(
      key: const ValueKey('run-spots'),
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Column(children: [
        for (final (n, (key, title, value, i)) in rows.indexed)
          Pressable(
            key: ValueKey('run-spot-$key'),
            semanticLabel: '$title, $value, ${x.after(t.distM[i])}',
            onTap: () => _jump(i),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              decoration: BoxDecoration(
                border:
                    n == 0 ? null : Border(top: BorderSide(color: p.line)),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: F.body.copyWith(color: p.ink)),
                      line(x.after(t.distM[i]),
                          F.over.copyWith(color: p.ink2)),
                    ],
                  ),
                ),
                const SizedBox(width: S.x2),
                StripeDodge(
                  align: 1,
                  child: Text(value, style: Pult.digits(19, p.ink)),
                ),
                const SizedBox(width: S.x2),
                Icon(LucideIcons.locate, size: 16, color: p.ink3),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _values(P p, RunText x) {
    final r = widget.run, u = x.t.units, sp = skiSpeedUnit(u);
    final values = <(String, String)>[
      if (r.maxSpeedMps case final v?) (formatSkiSpeed(v, u), '${x.top} $sp'),
      if (r.avgSpeedMps case final v?) (formatSkiSpeed(v, u), '${x.avg} $sp'),
      (BookletText.clock(r.durationSec), x.duration),
      (
        formatSkiVert(r.verticalDropM, u),
        x.imperial ? '${x.drop} ft' : x.drop
      ),
      (
        formatSkiDist(r.distanceM, u),
        '${x.length} ${u?.distanceUnit ?? 'km'}'
      ),
      if (r.avgSlopeDeg case final v?) ('${v.round()}°', x.avgSlope),
      if (r.maxSlopeDeg case final v?) ('${v.round()}°', x.maxSlope),
      if (r.avgHr case final v?) ('$v', x.avgPulse),
      if (r.maxHr case final v?) ('$v', x.maxPulse),
      if (r.turnCount case final v?) ('$v', x.turns),
      if (r.avgTurnRadiusM case final v?)
        (displayFixed(v, 1), '${x.radius} m'),
      if (r.maxG case final v?) (displayFixed(v, 1), x.force),
      if (r.jumpCount case final v? when v > 0) ('$v', x.jumps),
    ];
    return Surface(
      key: const ValueKey('run-values'),
      child: Column(spacing: S.x4, children: [
        for (var i = 0; i < values.length; i += 3)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: S.x2,
            children: [
              for (var k = i; k < i + 3; k++)
                Expanded(
                  child: k >= values.length
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            StripeDodge(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(values[k].$1,
                                    style: Pult.digits(
                                        24,
                                        k == 0
                                            ? Pult.orangeFor(p.dark)
                                            : p.ink)),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(values[k].$2,
                                style: F.over.copyWith(color: p.ink2)),
                          ],
                        ),
                ),
            ],
          ),
      ]),
    );
  }

  /// Wie viel Zeit in welchem Tempobereich lag.
  Widget? _bands(P p, RunText x) {
    final ms = _track.msIn(x.limitsMps), pct = percentOf(ms);
    if (pct.isEmpty) return null;
    final slow = p.dark ? Pult.blueOnDark : Pult.blue;
    final fast = Pult.orangeFor(p.dark);
    final inks = [
      Color.lerp(p.card, slow, .55)!,
      slow,
      Color.lerp(slow, fast, .6)!,
      fast,
    ];
    return Surface(
      key: const ValueKey('run-bands'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(x.howFast, style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x3),
          ClipRRect(
            borderRadius: R.rPill,
            child: SizedBox(
              height: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  for (var i = 0; i < 4; i++)
                    if (ms[i] > 0)
                      Expanded(
                        key: ValueKey('run-band-$i'),
                        flex: ms[i],
                        child: ColoredBox(color: inks[i]),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: S.x2,
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                            color: inks[i], shape: BoxShape.circle),
                      ),
                      const SizedBox(height: S.x1),
                      _fit(x.bands[i], F.over.copyWith(color: p.ink2)),
                      _fit(
                          pct[i] == 0 && ms[i] > 0 ? '< 1 %' : '${pct[i]} %',
                          F.cap.copyWith(
                              color: p.ink, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: S.x1),
          Text(skiSpeedUnit(x.t.units), style: F.over.copyWith(color: p.ink3)),
        ],
      ),
    );
  }

  static Widget _fit(String text, TextStyle style) => StripeDodge(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(text, style: style),
        ),
      );
}

class _RunMap extends StatefulWidget {
  const _RunMap({
    required this.track,
    required this.place,
    required this.at,
    required this.label,
    required this.onPick,
  });

  final RunTrack track;
  final RunPlace? place;
  final ValueNotifier<double> at;
  final String label;
  final ValueChanged<int> onPick;

  @override
  State<_RunMap> createState() => _RunMapState();
}

class _RunMapState extends State<_RunMap> {
  RunMapLayout? _layout;
  RunPlace? _of;

  @override
  Widget build(BuildContext c) => BasemapBuilder(
        builder: (c, store) => LayoutBuilder(builder: (c, box) {
          final p = P.of(c), size = box.biggest;
          if (_layout?.size != size || !identical(_of, widget.place)) {
            _layout = RunMapLayout(widget.track, widget.place?.resort, size);
            _of = widget.place;
          }
          final l = _layout!, onMap = store.covers(l.box);
          return Semantics(
            label: widget.label,
            image: true,
            child: GestureDetector(
              key: const ValueKey('run-map'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => widget.onPick(l.nearest(d.localPosition)),
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(R.sm)),
                child: Stack(children: [
                  if (onMap)
                    RepaintBoundary(child: BasemapLayer(frame: l.frame))
                  else
                    Positioned.fill(child: ColoredBox(color: p.card2)),
                  RepaintBoundary(
                    child: CustomPaint(
                        size: size,
                        painter: RunMapPainter(l, p, onMap: onMap)),
                  ),
                  RepaintBoundary(
                    child: CustomPaint(
                        size: size, painter: RunDotPainter(l, widget.at, p)),
                  ),
                  if (onMap)
                    const Positioned(
                        right: 0, bottom: 0, child: BasemapCredit()),
                ]),
              ),
            ),
          );
        }),
      );
}

class _RunProfile extends StatelessWidget {
  const _RunProfile({
    required this.track,
    required this.at,
    required this.index,
    required this.label,
    required this.describe,
    required this.onPick,
  });

  final RunTrack track;
  final ValueNotifier<double> at;
  final ValueNotifier<int> index;
  final String label;
  final String Function(int i) describe;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) {
        final p = P.of(c), size = box.biggest;
        final f = RunProfileFrame(track, size);
        void pick(Offset o) => onPick(track.indexAtDist(f.distOf(o.dx)));
        int near(int i, double by) =>
            track.indexAtDist(track.distM[i] + by * track.distM.last);
        return ValueListenableBuilder(
          valueListenable: index,
          builder: (_, i, child) => Semantics(
            label: label,
            slider: true,
            value: describe(i),
            increasedValue: describe(near(i, .05)),
            decreasedValue: describe(near(i, -.05)),
            onIncrease: () => onPick(near(i, .05)),
            onDecrease: () => onPick(near(i, -.05)),
            child: child,
          ),
          child: GestureDetector(
            key: const ValueKey('run-profile'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => pick(d.localPosition),
            onHorizontalDragStart: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            child: Stack(children: [
              RepaintBoundary(
                child: CustomPaint(
                    size: size, painter: RunProfilePainter(track, p)),
              ),
              RepaintBoundary(
                child: CustomPaint(
                    size: size, painter: RunCursorPainter(track, at, p)),
              ),
            ]),
          ),
        );
      });
}
