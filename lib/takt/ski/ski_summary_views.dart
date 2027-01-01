// Feature 21 – Ski-/Snowboard-Auswertung im Takt-Pult-Design.
//
// Alle Ansichten für ActivitySummary bei Ski-/Snowboard-Sessions:
//   - TaktSkiOverview (Scorecard, Zeitaufteilung, Pistenkarte, Höhen-/Tempo-Scrub,
//     Kurvendynamik mit Links/Rechts-Symmetrie-Balken)
//   - TaktSkiRunsTab (Abfahrt-für-Abfahrt mit Tempo-Balken, Gefälle, Puls & Sensorik)
//   - TaktSkiGraphsTab (Tempo, Höhe, Herzfrequenz, optional G-Kraft)
//
// Jede Zahl steckt in StripeDodge (Feature 02). Keine erfundenen Werte bei fehlenden Daten.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/journal_fields.dart' show formatMinuteOfDay;
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../state/units_controller.dart';
import '../../ui2/charts.dart' show AxisSpec, LineChart;
import '../../ui2/grammar.dart'
    show BigButton, ChartFrame, Pressable, Section, StatusCard, Surface;
import '../../ui2/paint_activity.dart' show PaceBar;
import '../../ui2/screens/home_screen.dart' show unitsOf;
import '../../ui2/theme.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import 'booklet/basemap_layer.dart';
import 'booklet/basemap_tiles.dart' show MercatorFrame;
import 'booklet/booklet_models.dart' show GeoBox;
import 'edit/day_notes.dart';
import 'run/run_screen.dart' show openRun;
import 'run/run_text.dart';
import 'ski_live_view.dart'
    show formatSkiDist, formatSkiSpeed, formatSkiVert, skiSpeedUnit, skiVertUnit;
import 'ski_models.dart';
import 'ski_painters.dart';

String _clockHm(int tsMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(tsMs);
  return formatMinuteOfDay(d.hour * 60 + d.minute);
}

String _durShort(int sec, bool de) {
  if (sec < 60) return '$sec s';
  final m = sec ~/ 60;
  final h = m ~/ 60;
  final remM = m % 60;
  if (h > 0) return de ? '${h}h ${remM}m' : '${h}h ${remM}m';
  final remS = sec % 60;
  return remS > 0 && m < 10 ? '${m}m ${remS}s' : '$m min';
}

String _gradeLabel(SkiSlopeGrade g, bool de) => switch (g) {
      SkiSlopeGrade.blue => de ? 'Blau' : 'Blue',
      SkiSlopeGrade.red => de ? 'Rot' : 'Red',
      SkiSlopeGrade.black => de ? 'Schwarz' : 'Black',
    };

Color _gradeColor(SkiSlopeGrade g, P p) => switch (g) {
      SkiSlopeGrade.blue => p.dark ? Pult.blueOnDark : Pult.blue,
      SkiSlopeGrade.red => p.on(C.red),
      SkiSlopeGrade.black => p.ink,
    };

/// Hero-Werte `(value, unit, caption)` für eine Ski-/Snowboard-Session.
(String, String, String)? skiHeroOf(
  SkiAnalysis ski,
  UnitsController? u,
  bool de,
) {
  final vert = ski.totalVerticalDropM;
  if (vert != null && vert >= 1) {
    final vUnit = skiVertUnit(u);
    final dUnit = u?.distanceUnit ?? 'km';
    final parts = <String>[
      if (ski.runCount > 0)
        de
            ? '${ski.runCount} ${ski.runCount == 1 ? 'Abfahrt' : 'Abfahrten'}'
            : '${ski.runCount} ${ski.runCount == 1 ? 'run' : 'runs'}',
      if (ski.downhillDistanceM >= 50)
        '${formatSkiDist(ski.downhillDistanceM, u)} ${de ? 'Pisten-$dUnit' : 'downhill $dUnit'}',
      if (ski.maxSpeedMps != null)
        'Max ${formatSkiSpeed(ski.maxSpeedMps!, u)} ${skiSpeedUnit(u)}',
    ];
    return (
      formatSkiVert(vert, u),
      vUnit,
      parts.isEmpty ? (de ? 'Höhenmeter abwärts' : 'Vertical drop') : parts.join(' · '),
    );
  }
  return null;
}

/// Komplette Ski-Übersicht (Scorecard + Zeitaufteilung + Pistenkarte + Profil + Kurvendynamik).
class TaktSkiOverview extends StatefulWidget {
  final SkiAnalysis ski;
  final List<Offset> route;

  /// Feature 23: Kennung des Skitags, damit die Abfahrts-Seite ihre Piste im
  /// Sammelheft findet.
  final String? sessionId;

  /// Feature 25 (B2): Der Tag wurde korrigiert und gehört neu geladen.
  final VoidCallback? onEdited;

  const TaktSkiOverview({
    super.key,
    required this.ski,
    required this.route,
    this.sessionId,
    this.onEdited,
  });

  @override
  State<TaktSkiOverview> createState() => _TaktSkiOverviewState();
}

class _TaktSkiOverviewState extends State<TaktSkiOverview> {
  int? _focusedRun;

  @override
  void didUpdateWidget(covariant TaktSkiOverview old) {
    super.didUpdateWidget(old);
    if (!identical(old.ski, widget.ski)) _focusedRun = null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final ski = widget.ski;
    final orange = Pult.orangeFor(p.dark);
    final blue = p.dark ? Pult.blueOnDark : Pult.blue;
    final spUnit = skiSpeedUnit(u);
    final dUnit = u?.distanceUnit ?? 'km';

    final maxSlope = ski.maxSlopeDeg;
    final slopeSub = maxSlope == null
        ? null
        : '${(math.tan(maxSlope * math.pi / 180) * 100).round()} % · '
            '${_gradeLabel(slopeGradeForDeg(maxSlope), de)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1) 2×2 Ski-Highlight-Scorecard
        Row(
          children: [
            Expanded(
              child: SkiScoreTile(
                key: const ValueKey('takt-ski-top-speed'),
                label: de ? 'Top-Speed' : 'Top speed',
                value: ski.maxSpeedMps == null
                    ? '–'
                    : formatSkiSpeed(ski.maxSpeedMps!, u),
                unit: ski.maxSpeedMps == null ? '' : spUnit,
                accent: orange,
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: SkiScoreTile(
                key: const ValueKey('takt-ski-avg-speed'),
                label: de ? 'Ø Abfahrt' : 'Avg downhill',
                value: ski.avgDownhillSpeedMps == null
                    ? '–'
                    : formatSkiSpeed(ski.avgDownhillSpeedMps!, u),
                unit: ski.avgDownhillSpeedMps == null ? '' : spUnit,
                accent: p.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: S.x3),
        Row(
          children: [
            Expanded(
              child: SkiScoreTile(
                key: const ValueKey('takt-ski-distance'),
                label: ski.downhillDistanceM >= 50
                    ? (de ? 'Pisten-$dUnit' : 'Downhill $dUnit')
                    : (ski.totalDistanceM >= 50
                        ? (de ? 'Gesamt-$dUnit' : 'Total $dUnit')
                        : (de ? 'Pisten-$dUnit' : 'Downhill $dUnit')),
                value: ski.downhillDistanceM >= 50
                    ? formatSkiDist(ski.downhillDistanceM, u)
                    : (ski.totalDistanceM >= 50
                        ? formatSkiDist(ski.totalDistanceM, u)
                        : '–'),
                unit: (ski.downhillDistanceM >= 50 || ski.totalDistanceM >= 50)
                    ? dUnit
                    : '',
                sub: ski.liftDistanceM >= 100
                    ? '${de ? 'Lift' : 'Lift'} ${formatSkiDist(ski.liftDistanceM, u)} $dUnit'
                    : null,
                accent: p.ink,
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: SkiScoreTile(
                key: const ValueKey('takt-ski-slope'),
                label: maxSlope != null
                    ? (de ? 'Max. Gefälle' : 'Max pitch')
                    : (de ? 'Gipfel' : 'Peak'),
                value: maxSlope != null
                    ? '${maxSlope.round()}°'
                    : (ski.maxAltM != null
                        ? formatSkiVert(ski.maxAltM!, u)
                        : '–'),
                unit: maxSlope != null
                    ? ''
                    : (ski.maxAltM != null ? (u?.elevationUnit ?? 'm') : ''),
                sub: slopeSub ??
                    (ski.minAltM != null && ski.maxAltM != null
                        ? '${de ? 'Tal' : 'Base'} ${formatSkiVert(ski.minAltM!, u)} ${u?.elevationUnit ?? 'm'}'
                        : null),
                accent: maxSlope != null
                    ? _gradeColor(slopeGradeForDeg(maxSlope), p)
                    : p.ink,
              ),
            ),
          ],
        ),

        // 2) Zeitaufteilung: Abfahrt · Lift · Pause
        if (ski.totalClassifiedSec > 0) ...[
          const SizedBox(height: S.x4),
          _TimeBreakdownCard(ski: ski, orange: orange, blue: blue, de: de),
        ],

        // Feature 25: Herkunft und Korrekturen.
        if (widget.sessionId case final id?)
          SkiDayNotes(sessionId: id, ski: ski, onEdited: widget.onEdited),

        // 3) Pistenkarte mit Abfahrt-Fokus
        if (widget.route.length >= 2) ...[
          const SizedBox(height: S.x4),
          _SkiRouteCard(
            ski: ski,
            route: widget.route,
            sessionId: widget.sessionId,
            focusedRun: _focusedRun,
            onFocus: (idx) => setState(() => _focusedRun = idx),
            orange: orange,
            blue: blue,
            de: de,
          ),
        ],

        // 4) Interaktives Höhen- & Tempo-Profil (Wischen/Antippen)
        if (ski.profile.any((e) => e.altM != null)) ...[
          const SizedBox(height: S.x4),
          _SkiProfileScrubCard(
            ski: ski,
            focusedRun: _focusedRun,
            orange: orange,
            blue: blue,
            de: de,
          ),
        ],

        // 5) Kurvendynamik & Carving (NUR wenn echte Handy-Sensordaten vorliegen!)
        if (ski.motion != null) ...[
          const SizedBox(height: S.x4),
          TaktSkiMotionCard(motion: ski.motion!, orange: orange, blue: blue),
        ],
      ],
    );
  }
}

/// Eine Kennzahl im Kasten: groß der Wert, klein Einheit und Zusatz.
class SkiScoreTile extends StatelessWidget {
  const SkiScoreTile({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    this.sub,
    this.accent,
  });

  final String label, value, unit;
  final String? sub;
  final Color? accent;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: F.cap.copyWith(color: p.ink2)),
            const SizedBox(height: S.x1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: StripeDodge(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(value, style: Pult.digits(28, accent ?? p.ink)),
                          if (unit.isNotEmpty) ...[
                            const SizedBox(width: S.x1),
                            Text(unit, style: F.cap.copyWith(color: p.ink3)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              StripeDodge(
                line: true,
                child: Text(
                  sub!,
                  style: F.over.copyWith(color: p.ink3),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      );
  }
}

/// Zeitaufteilung Abfahrt vs. Lift vs. Pause als Proportionsbalken.
class _TimeBreakdownCard extends StatelessWidget {
  final SkiAnalysis ski;
  final Color orange;
  final Color blue;
  final bool de;

  const _TimeBreakdownCard({
    required this.ski,
    required this.orange,
    required this.blue,
    required this.de,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final total = math.max(1, ski.totalClassifiedSec);
    final downPct = (ski.downhillSec / total * 100).round();
    final liftPct = (ski.liftSec / total * 100).round();
    final pausePct = math.max(0, 100 - downPct - liftPct);

    return Surface(
      key: const ValueKey('takt-ski-time-breakdown'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            de ? 'ZEITAUFTEILUNG' : 'TIME BREAKDOWN',
            style: F.over.copyWith(color: p.ink3),
          ),
          const SizedBox(height: S.x3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  if (ski.downhillSec > 0)
                    Expanded(
                      flex: math.max(1, ski.downhillSec),
                      child: Container(color: orange),
                    ),
                  if (ski.liftSec > 0)
                    Expanded(
                      flex: math.max(1, ski.liftSec),
                      child: Container(color: blue),
                    ),
                  if (ski.pauseSec > 0)
                    Expanded(
                      flex: math.max(1, ski.pauseSec),
                      child: Container(color: p.line),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          Row(
            children: [
              Expanded(
                child: _leg(
                  p,
                  orange,
                  de ? 'Abfahrt' : 'Downhill',
                  '${_durShort(ski.downhillSec, de)} · $downPct %',
                ),
              ),
              Expanded(
                child: _leg(
                  p,
                  blue,
                  de ? 'Lift' : 'Lift',
                  '${_durShort(ski.liftSec, de)} · $liftPct %',
                ),
              ),
              Expanded(
                child: _leg(
                  p,
                  p.ink3,
                  de ? 'Pause' : 'Pause',
                  '${_durShort(ski.pauseSec, de)} · $pausePct %',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _leg(P p, Color dot, String label, String val) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: S.x1),
              Flexible(
                child: Text(
                  label,
                  style: F.cap.copyWith(color: p.ink2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          StripeDodge(
            line: true,
            child: Text(
              val,
              style: F.over.copyWith(color: p.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
}

/// Interaktive Pistenkarte mit Abfahrts-Auswahl.
class _SkiRouteCard extends StatelessWidget {
  final SkiAnalysis ski;
  final List<Offset> route;
  final String? sessionId;
  final int? focusedRun;
  final ValueChanged<int?> onFocus;
  final Color orange;
  final Color blue;
  final bool de;

  const _SkiRouteCard({
    required this.ski,
    required this.route,
    required this.sessionId,
    required this.focusedRun,
    required this.onFocus,
    required this.orange,
    required this.blue,
    required this.de,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final selected = focusedRun == null
        ? null
        : ski.runs.where((r) => r.index == focusedRun).firstOrNull;
    final spUnit = skiSpeedUnit(u);
    void open(int run) => unawaited(openRun(c,
        day: ski,
        run: ski.runs.firstWhere((r) => r.index == run),
        sessionId: sessionId));

    return Surface(
      key: const ValueKey('takt-ski-route-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BasemapBuilder(builder: (c, store) {
            final box = _dayBox(ski), onMap = box != null && store.covers(box);
            return ChartFrame(
              title: de ? 'Pistenkarte' : 'Slope map',
              unit: spUnit,
              height: onMap ? 280 : 200,
              legend: [
                (de ? 'Langsamer' : 'Slower', blue),
                (de ? 'Schneller' : 'Faster', orange),
                (de ? 'Lift' : 'Lift', p.ink3),
              ],
              footnote: selected == null
                  ? [
                      de
                          ? 'Abfahrten nach Tempo gefärbt, Lifte gestrichelt.'
                          : 'Runs coloured by speed, lifts dashed.',
                      if (ski.runs.isNotEmpty)
                        de
                            ? 'Tippe auf eine Abfahrt, um sie zu öffnen.'
                            : 'Tap a run to open it.',
                    ].join(' ')
                  : '${de ? 'Abfahrt' : 'Run'} ${selected.index}: '
                      '${formatSkiVert(selected.verticalDropM, u)} ${skiVertUnit(u)}'
                      '${selected.maxSpeedMps != null ? ' · Max ${formatSkiSpeed(selected.maxSpeedMps!, u)} $spUnit' : ''}',
              child: ClipRRect(
                borderRadius: R.rLg,
                child: _SkiRouteMap(
                  ski: ski,
                  route: route,
                  onMap: onMap,
                  focusedRun: focusedRun,
                  slow: blue,
                  fast: orange,
                  onOpen: open,
                ),
              ),
            );
          }),
          if (ski.runs.length > 1) ...[
            const SizedBox(height: S.x3),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip(p, de ? 'Alle' : 'All', focusedRun == null,
                      () => onFocus(null), orange),
                  for (final r in ski.runs) ...[
                    const SizedBox(width: S.x2),
                    _chip(
                      p,
                      '${de ? 'Abf.' : 'Run'} ${r.index}',
                      focusedRun == r.index,
                      () => onFocus(focusedRun == r.index ? null : r.index),
                      orange,
                    ),
                  ],
                ],
              ),
            ),
          ],
          // Feature 23 (B4): von der Karte weiter zur Abfahrts-Seite.
          if (selected != null) ...[
            const SizedBox(height: S.x3),
            BigButton(
              RunText.of(c).open,
              key: const ValueKey('takt-ski-open-run'),
              icon: LucideIcons.play,
              soft: true,
              onTap: () => open(selected.index),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(
    P p,
    String label,
    bool active,
    VoidCallback onTap,
    Color accent,
  ) =>
      Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x1),
          decoration: BoxDecoration(
            color: active ? accent : p.bg,
            borderRadius: R.rSm,
            border: Border.all(color: active ? accent : p.line),
          ),
          child: StripeDodge(
            line: true,
            child: Text(
              label,
              style: F.cap.copyWith(
                color: active ? p.inkOnFill : p.ink2,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
}

/// Umriss aller Punkte eines Tages, einmal je Auswertung gerechnet. `null`,
/// wenn Orte fehlen.
final _dayBoxes = Expando<({GeoBox? box})>();

GeoBox? _dayBox(SkiAnalysis ski) => (_dayBoxes[ski] ??= (
      box: ski.profile.any((q) => q.lat == null || q.lng == null)
          ? null
          : GeoBox.of([for (final q in ski.profile) (lat: q.lat!, lng: q.lng!)]),
    ))
        .box;

/// Feature 23: die Fahrten des Tages, auf dem Kartenbild falls geladen. Ein
/// Tipp auf eine Abfahrt öffnet sie.
class _SkiRouteMap extends StatefulWidget {
  const _SkiRouteMap({
    required this.ski,
    required this.route,
    required this.onMap,
    required this.focusedRun,
    required this.slow,
    required this.fast,
    required this.onOpen,
  });

  final SkiAnalysis ski;
  final List<Offset> route;
  final bool onMap;
  final int? focusedRun;
  final Color slow, fast;
  final ValueChanged<int> onOpen;

  @override
  State<_SkiRouteMap> createState() => _SkiRouteMapState();
}

class _SkiRouteMapState extends State<_SkiRouteMap> {
  List<Offset> _px = const [];
  List<int> _gaps = const [];
  MercatorFrame? _frame;
  (SkiAnalysis, Size, bool)? _of;

  void _place(Size size) {
    final w = widget, prof = w.ski.profile, key = (w.ski, size, w.onMap);
    if (_of == key) return;
    _of = key;
    var n = 0;
    _gaps = [for (final q in prof) q.gap ? ++n : n];
    final f = _frame =
        w.onMap ? MercatorFrame.fit(_dayBox(w.ski)!, size, pad: S.x5) : null;
    _px = f == null
        ? [for (final o in w.route) SkiRoutePainter.place(o, size)]
        : [for (final q in prof) f.at((lat: q.lat!, lng: q.lng!))];
  }

  /// Abfahrt unter dem Finger. Ist eine ausgewählt, gewinnt sie, wo mehrere
  /// übereinanderliegen.
  int? _hit(Offset o) {
    final prof = widget.ski.profile;
    int? best;
    var bestD = 28.0 * 28.0, own = false;
    for (var i = 0; i < _px.length && i < prof.length; i++) {
      final run = prof[i].runIndex, d = (_px[i] - o).distanceSquared;
      if (run == null || d > 28.0 * 28.0) continue;
      final mine = run == widget.focusedRun;
      if (own && !mine) continue;
      if (d < bestD || (mine && !own)) {
        best = run;
        bestD = d;
        own = mine;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) {
        final p = P.of(c), size = box.biggest;
        _place(size);
        return GestureDetector(
          key: const ValueKey('takt-ski-route-map'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            if (_hit(d.localPosition) case final run?) widget.onOpen(run);
          },
          child: Stack(children: [
            if (_frame case final f?)
              RepaintBoundary(child: BasemapLayer(frame: f))
            else
              Positioned.fill(child: ColoredBox(color: p.card2)),
            RepaintBoundary(
              child: CustomPaint(
                size: size,
                painter: SkiRoutePainter(
                  pts: _px,
                  absolute: true,
                  gaps: _gaps,
                  seam: widget.onMap ? p.card.withValues(alpha: .65) : null,
                  profile: widget.ski.profile,
                  maxSpeedMps: widget.ski.maxSpeedMps ?? 20.0,
                  slowColor: widget.slow,
                  fastColor: widget.fast,
                  liftColor: widget.onMap ? p.ink2 : p.ink3,
                  pauseColor: p.ink3,
                  pinStart: p.on(C.green),
                  pinEnd: widget.fast,
                  pinInk: p.card,
                  focusedRunIndex: widget.focusedRun,
                ),
              ),
            ),
            if (widget.onMap)
              const Positioned(right: 0, bottom: 0, child: BasemapCredit()),
          ]),
        );
      });
}

/// Ablesbares Höhen- & Tempo-Profil (Wischen/Antippen wie TaktHrScrub).
class _SkiProfileScrubCard extends StatefulWidget {
  final SkiAnalysis ski;
  final int? focusedRun;
  final Color orange;
  final Color blue;
  final bool de;

  const _SkiProfileScrubCard({
    required this.ski,
    required this.focusedRun,
    required this.orange,
    required this.blue,
    required this.de,
  });

  @override
  State<_SkiProfileScrubCard> createState() => _SkiProfileScrubCardState();
}

class _SkiProfileScrubCardState extends State<_SkiProfileScrubCard> {
  int? _held;

  @override
  void didUpdateWidget(covariant _SkiProfileScrubCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.ski, widget.ski)) _held = null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final prof = widget.ski.profile;
    final de = widget.de;
    final alts = <double?>[
      for (final e in prof)
        e.altM == null
            ? null
            : (u == null ? e.altM! : u.elevationValue(e.altM!)),
    ];
    final axis = AxisSpec.of(alts.whereType<double>());
    if (axis == null || prof.length < 2) return const SizedBox.shrink();

    final held = _held;
    final pt = held == null ? null : prof[held];
    final altUnit = u?.elevationUnit ?? 'm';
    final spUnit = skiSpeedUnit(u);

    String phaseText(SkiProfilePoint x) => switch (x.kind) {
          SkiSegmentKind.downhill => x.runIndex != null
              ? (de ? 'Abfahrt ${x.runIndex}' : 'Run ${x.runIndex}')
              : (de ? 'Abfahrt' : 'Downhill'),
          SkiSegmentKind.lift => de ? 'Lift' : 'Lift',
          SkiSegmentKind.pause => de ? 'Pause' : 'Pause',
        };

    final sourceNote = switch (widget.ski.altitudeSource) {
      SkiAltitudeSource.barometer => de
          ? 'Höhenprofil vom Handy-Barometer (an GPS verankert).'
          : 'Elevation profile from phone barometer (GPS-anchored).',
      SkiAltitudeSource.gps => de
          ? 'Höhenprofil geglättet aus GPS-Höhendaten.'
          : 'Elevation profile smoothed from GPS altitude.',
      SkiAltitudeSource.none => null,
    };

    return Surface(
      key: const ValueKey('takt-ski-profile-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: pt == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: StripeDodge(
                      line: true,
                      child: Text(
                        de
                            ? 'Profil antippen oder wischen für Höhe & Tempo'
                            : 'Tap or swipe profile for altitude & speed',
                        style: F.cap.copyWith(color: p.ink3),
                      ),
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Flexible(
                        child: StripeDodge(
                          line: true,
                          child: Text(
                            '${_clockHm(pt.tsMs)} · ${phaseText(pt)}',
                            style: F.cap.copyWith(
                              color: p.ink2,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: S.x2),
                      Flexible(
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
                                if (pt.altM != null) ...[
                                  Text(
                                    formatSkiVert(pt.altM!, u),
                                    style: Pult.digits(20, p.ink),
                                  ),
                                  Text(' $altUnit',
                                      style: F.cap.copyWith(color: p.ink3)),
                                ],
                                if (pt.speedMps != null) ...[
                                  const SizedBox(width: S.x2),
                                  Text(
                                    formatSkiSpeed(pt.speedMps!, u),
                                    style: Pult.digits(20, widget.orange),
                                  ),
                                  Text(' $spUnit',
                                      style: F.cap.copyWith(color: p.ink3)),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: S.x2),
          ChartFrame(
            title: de ? 'Höhenprofil' : 'Elevation profile',
            unit: altUnit,
            height: 145,
            yAxis: axis,
            xLabels: [_clockHm(prof.first.tsMs), _clockHm(prof.last.tsMs)],
            footnote: sourceNote,
            child: LayoutBuilder(
              key: const ValueKey('takt-ski-profile-scrub'),
              builder: (_, box) {
                void pick(Offset o) {
                  if (box.maxWidth <= 0) return;
                  final frac = (o.dx / box.maxWidth).clamp(0.0, 1.0);
                  setState(() => _held = (frac * (prof.length - 1)).round());
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) => pick(e.localPosition),
                  onHorizontalDragStart: (e) => pick(e.localPosition),
                  onHorizontalDragUpdate: (e) => pick(e.localPosition),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: SkiProfilePainter(
                      profile: prof,
                      displayAlts: alts,
                      axis: axis,
                      downhillColor: widget.orange,
                      liftColor: widget.blue,
                      pauseColor: p.ink3,
                      markerInk: p.card,
                      selectedIndex: held,
                      focusedRunIndex: widget.focusedRun,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Kurvendynamik- & Carving-Karte (NUR angezeigt, wenn Handy-Sensoren liefen).
/// Enthält einen Links/Rechts-Symmetrie-Tug-of-War-Balken + ehrliche Quellen-Fußnote.
class TaktSkiMotionCard extends StatelessWidget {
  final SkiMotionSummary motion;
  final Color orange;
  final Color blue;

  const TaktSkiMotionCard({
    super.key,
    required this.motion,
    required this.orange,
    required this.blue,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final leftPct = motion.totalTurns > 0
        ? (motion.leftTurns / motion.totalTurns * 100).round()
        : 50;
    final rightPct = 100 - leftPct;

    return Surface(
      key: const ValueKey('takt-ski-motion-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.compass, size: 16, color: orange),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  de ? 'KURVENDYNAMIK' : 'TURN DYNAMICS',
                  style: F.over.copyWith(color: p.ink3),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (motion.symmetryPct != null) ...[
                const SizedBox(width: S.x2),
                Flexible(
                  child: StripeDodge(
                    align: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${motion.symmetryPct!.round()} % ${de ? 'Symmetrie' : 'symmetry'}',
                        style: F.cap.copyWith(
                          color: orange,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          // Tug-of-War-Balken Links vs. Rechts
          if (motion.totalTurns > 0) ...[
            const SizedBox(height: S.x3),
            Row(
              children: [
                Expanded(
                  child: StripeDodge(
                    line: true,
                    child: Text(
                      '${de ? 'Links' : 'Left'} · ${motion.leftTurns} ($leftPct %)',
                      style: F.cap.copyWith(color: p.ink2),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: S.x2),
                Expanded(
                  child: StripeDodge(
                    align: 1,
                    line: true,
                    child: Text(
                      '($rightPct %) ${motion.rightTurns} · ${de ? 'Rechts' : 'Right'}',
                      style: F.cap.copyWith(color: p.ink2),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.x1),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    Expanded(
                      flex: math.max(1, motion.leftTurns),
                      child: Container(color: blue),
                    ),
                    Container(width: 2, color: p.card),
                    Expanded(
                      flex: math.max(1, motion.rightTurns),
                      child: Container(color: orange),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: S.x4),
          // Metrik-Raster
          Wrap(
            spacing: S.x4,
            runSpacing: S.x3,
            children: [
              if (motion.totalTurns > 0)
                _mItem(p, de ? 'Schwünge' : 'Turns', '${motion.totalTurns}', ''),
              if (motion.avgTurnRadiusM != null)
                _mItem(
                  p,
                  de ? 'Ø Kurvenradius' : 'Avg radius',
                  displayFixed(motion.avgTurnRadiusM!, 1),
                  'm',
                ),
              if (motion.tightestTurnRadiusM != null)
                _mItem(
                  p,
                  de ? 'Engste Kurve' : 'Tightest turn',
                  displayFixed(motion.tightestTurnRadiusM!, 1),
                  'm',
                ),
              if (motion.maxG != null)
                _mItem(
                  p,
                  de ? 'Max. G-Kraft' : 'Peak G-force',
                  displayFixed(motion.maxG!, 1),
                  'g',
                ),
              if (motion.avgLeanDeg != null)
                _mItem(
                  p,
                  de ? 'Ø Schräglage' : 'Avg lean',
                  '${motion.avgLeanDeg!.round()}°',
                  '',
                ),
              if (motion.maxLeanDeg != null)
                _mItem(
                  p,
                  de ? 'Max. Schräglage' : 'Max lean',
                  '${motion.maxLeanDeg!.round()}°',
                  '',
                ),
              if (motion.jumpCount > 0)
                _mItem(
                  p,
                  de ? 'Sprünge' : 'Jumps',
                  '${motion.jumpCount}',
                  motion.maxAirtimeSec != null
                      ? '(${displayFixed(motion.maxAirtimeSec!, 2)} s)'
                      : '',
                ),
            ],
          ),
          const SizedBox(height: S.x3),
          StripeDodge(
            line: true,
            child: Text(
              de
                  ? 'Aus Handy-Sensoren (Gyroskop & Beschleunigung in der Jackentasche) und GPS-Tempo geschätzt.'
                  : 'Estimated from phone sensors (gyroscope & accelerometer in your pocket) and GPS speed.',
              style: F.cap.copyWith(color: p.ink3, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mItem(P p, String label, String val, String unit) => SizedBox(
        width: 136,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: F.over.copyWith(color: p.ink3),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            StripeDodge(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(val, style: Pult.digits(22, p.ink)),
                    if (unit.isNotEmpty) ...[
                      const SizedBox(width: S.x1),
                      Text(unit, style: F.cap.copyWith(color: p.ink2)),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

/// Tab „Abfahrten“: Jede erkannte Abfahrt einzeln + Lift-Zusammenfassung.
class TaktSkiRunsTab extends StatelessWidget {
  final SkiAnalysis ski;
  final String? sessionId;

  const TaktSkiRunsTab({super.key, required this.ski, this.sessionId});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final u = unitsOf(c);
    final de = Localizations.localeOf(c).languageCode == 'de';
    final orange = Pult.orangeFor(p.dark);
    final spUnit = skiSpeedUnit(u);
    final vUnit = skiVertUnit(u);
    final dUnit = u?.distanceUnit ?? 'km';

    if (ski.runs.isEmpty) {
      return StatusCard(
        de ? 'Keine Abfahrten erkannt' : 'No runs detected',
        de
            ? 'Für Abfahrten braucht es GPS-Höhendaten mit mindestens 25 m Höhenverlust je Fahrt.'
            : 'Run detection requires GPS altitude with at least 25 m vertical drop per descent.',
        icon: LucideIcons.mountainSnow,
      );
    }

    final fastest = ski.fastestRun;
    final longest = ski.longestRunByVert;
    final topSpeedAll = fastest?.maxSpeedMps ?? 1.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final run in ski.runs) ...[
          Surface(
            key: ValueKey('takt-ski-run-${run.index}'),
            // Feature 23 (B4): antippen öffnet die Seite dieser Abfahrt.
            onTap: () => unawaited(
                openRun(c, day: ski, run: run, sessionId: sessionId)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Kopfzeile: Abfahrt N · Uhrzeit · Badges
                Row(
                  children: [
                    Expanded(
                      child: StripeDodge(
                        line: true,
                        child: Text(
                          '${de ? 'Abfahrt' : 'Run'} ${run.index} · ${_clockHm(run.startTsMs)}',
                          style: F.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (run.slopeGrade case final g?) ...[
                      _tag(
                        _gradeLabel(g, de),
                        _gradeColor(g, p),
                        p,
                      ),
                    ],
                    if (fastest != null && run.index == fastest.index && ski.runs.length > 1) ...[
                      const SizedBox(width: S.x1),
                      _tag(de ? 'Schnellste' : 'Fastest', orange, p),
                    ] else if (longest != null &&
                        run.index == longest.index &&
                        ski.runs.length > 1) ...[
                      const SizedBox(width: S.x1),
                      _tag(de ? 'Längste' : 'Longest',
                          p.dark ? Pult.blueOnDark : Pult.blue, p),
                    ],
                    const SizedBox(width: S.x1),
                    Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
                  ],
                ),
                const SizedBox(height: S.x2),
                // Tempo-Balken + Top-Speed
                if (run.maxSpeedMps != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: PaceBar(
                          (run.maxSpeedMps! / math.max(1.0, topSpeedAll))
                              .clamp(0.05, 1.0),
                          orange,
                        ),
                      ),
                      const SizedBox(width: S.x3),
                      StripeDodge(
                        align: 1,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              formatSkiSpeed(run.maxSpeedMps!, u),
                              style: Pult.digits(22, orange),
                            ),
                            const SizedBox(width: S.x1),
                            Text(spUnit, style: F.cap.copyWith(color: p.ink2)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: S.x2),
                ],
                // Kern-Daten der Abfahrt
                Wrap(
                  spacing: S.x3,
                  runSpacing: S.x1,
                  children: [
                    _kv(p, '↓ ${formatSkiVert(run.verticalDropM, u)} $vUnit'),
                    _kv(p, '${formatSkiDist(run.distanceM, u)} $dUnit'),
                    _kv(p, _durShort(run.durationSec, de)),
                    if (run.avgSpeedMps != null)
                      _kv(p, 'Ø ${formatSkiSpeed(run.avgSpeedMps!, u)} $spUnit'),
                    if (run.avgSlopeDeg != null)
                      _kv(
                        p,
                        'Ø ${run.avgSlopeDeg!.round()}° (${run.avgSlopePct!.round()} %)',
                      ),
                    if (run.maxSlopeDeg != null)
                      _kv(
                        p,
                        'Max ${run.maxSlopeDeg!.round()}° (${run.maxSlopePct!.round()} %)',
                      ),
                    if (run.avgHr != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.heart, size: 12, color: p.on(C.red)),
                          const SizedBox(width: 3),
                          _kv(
                            p,
                            run.maxHr != null && run.maxHr != run.avgHr
                                ? '${run.avgHr} / ${run.maxHr} bpm'
                                : '${run.avgHr} bpm',
                          ),
                        ],
                      ),
                  ],
                ),
                // Sensor-Daten für diese Abfahrt (nur wenn vorhanden)
                if (run.turnCount != null || run.maxG != null) ...[
                  const SizedBox(height: S.x2),
                  Divider(color: p.line, height: 1),
                  const SizedBox(height: S.x2),
                  Wrap(
                    spacing: S.x3,
                    runSpacing: S.x1,
                    children: [
                      if (run.turnCount != null)
                        _kv(p, '${run.turnCount} ${de ? 'Schwünge' : 'turns'}'),
                      if (run.avgTurnRadiusM != null)
                        _kv(p, 'Ø ${displayFixed(run.avgTurnRadiusM!, 1)} m R'),
                      if (run.maxG != null)
                        _kv(p, '${displayFixed(run.maxG!, 1)} g'),
                      if (run.jumpCount != null && run.jumpCount! > 0)
                        _kv(p, '${run.jumpCount} ${de ? 'Sprünge' : 'jumps'}'),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: S.x3),
        ],
        if (ski.liftCount > 0)
          Section(
            de ? 'Lifte' : 'Lifts',
            Surface(
              child: StripeDodge(
                line: true,
                child: Text(
                  '${ski.liftCount} ${de ? (ski.liftCount == 1 ? 'Liftfahrt' : 'Liftfahrten') : (ski.liftCount == 1 ? 'lift' : 'lifts')}'
                  ' · ${_durShort(ski.liftSec, de)}'
                  '${ski.totalAscentM != null ? ' · +${formatSkiVert(ski.totalAscentM!, u)} $vUnit' : ''}',
                  style: F.body.copyWith(color: p.ink2),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _tag(String text, Color color, P p) => Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: R.rSm,
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          text,
          style: F.over.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      );

  Widget _kv(P p, String text) => StripeDodge(
        line: true,
        child: Text(text, style: F.cap.copyWith(color: p.ink2)),
      );
}

/// Extra-Grafiken für Ski-Sessions (Tempo-Verlauf + optional G-Kraft-Verlauf).
List<Widget> buildSkiExtraGraphs(
  BuildContext c,
  SkiAnalysis ski,
  String endLabel,
) {
  final p = P.of(c);
  final u = unitsOf(c);
  final de = Localizations.localeOf(c).languageCode == 'de';
  final orange = Pult.orangeFor(p.dark);
  final spUnit = skiSpeedUnit(u);

  final out = <Widget>[];

  // Geschwindigkeitsverlauf
  final speedSeries = <double?>[
    for (final pt in ski.profile)
      pt.speedMps == null
          ? null
          : ((u?.isImperial == true) ? pt.speedMps! * 2.236936 : pt.speedMps! * 3.6),
  ];
  if (speedSeries.whereType<double>().length > 1) {
    final axis = AxisSpec.of(speedSeries.whereType<double>());
    out.add(
      Padding(
        padding: const EdgeInsets.only(bottom: S.x3),
        child: Surface(
          child: ChartFrame(
            title: de ? 'Geschwindigkeit' : 'Speed',
            unit: spUnit,
            height: 120,
            yAxis: axis,
            xLabels: [de ? 'Start' : 'Start', endLabel],
            series: speedSeries,
            child: CustomPaint(
              size: Size.infinite,
              painter: LineChart(speedSeries, orange, axis: axis),
            ),
          ),
        ),
      ),
    );
  }

  // G-Kraft-Verlauf (nur wenn echte Beschleunigungssensor-Daten vorliegen)
  final gSeries = ski.motion?.gSeries ?? const <double?>[];
  if (gSeries.whereType<double>().length > 1) {
    final axis = AxisSpec.of(gSeries.whereType<double>());
    out.add(
      Padding(
        padding: const EdgeInsets.only(bottom: S.x3),
        child: Surface(
          child: ChartFrame(
            title: de ? 'G-Kraft' : 'G-force',
            unit: 'g',
            height: 110,
            yAxis: axis,
            xLabels: [de ? 'Start' : 'Start', endLabel],
            footnote: de
                ? 'Aus dem Handy-Beschleunigungssensor während der Abfahrten.'
                : 'From the phone accelerometer during descents.',
            series: gSeries,
            child: CustomPaint(
              size: Size.infinite,
              painter: LineChart(
                gSeries,
                p.dark ? Pult.blueOnDark : Pult.blue,
                axis: axis,
              ),
            ),
          ),
        ),
      ),
    );
  }

  return out;
}
