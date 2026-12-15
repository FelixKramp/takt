// Feature 04, D4 und D5: der Screen hinter dem Batterie-Ring. Stand, Kurve
// über den Tag, die Rechnung und der Weg zur Erholung, aus der die Ladung
// kommt.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart' show todayLabel;
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../l10n/display_text.dart' show localizedText, uiText;
import '../../l10n/presentation_text.dart' show presentationText;
import '../../models/metric.dart' show needMessageFromNote, whyFromNote;
import '../../ui2/charts.dart' show AxisSpec, LineChart, axisInt;
import '../../ui2/grammar.dart' show ChartFrame, Pressable, Section, Surface;
import '../../ui2/screens/driver_breakdown.dart' show DriverFacts, driverFacts;
import '../../ui2/screens/home_screen.dart'
    show ChartPoint, HomeRingKind, metricValue, pointsOf, repoOf, ringViewOf;
import '../../ui2/screens/readiness_detail.dart'
    show ReadinessData, ReadinessDetail;
import '../../ui2/theme.dart';
import '../detail/band_row.dart';
import '../detail/value_card.dart';
import '../header.dart';
import '../look.dart';
import '../pult_tokens.dart';
import '../stripe/stripe.dart';
import '../takt_text.dart';
import '../today/wake_day.dart' show loadTaktDay;
import 'battery.dart';
import 'load_recovery_week.dart' show chargeColor;

/// Art des Vergleichszeitpunkts für das Startwert-Delta.
enum BatteryDeltaKind { yesterday, previousDay, lastAvailable }

/// Auswertung des mehrtägigen Batterie-Startwert-Verlaufs für [BatteryDetail].
class BatteryHistoryWindow {
  const BatteryHistoryWindow({
    required this.days,
    required this.dates,
    required this.values,
    required this.validCount,
    this.average,
    this.latest,
    this.deltaPrevious,
    this.deltaKind = BatteryDeltaKind.previousDay,
  });

  final int days;
  final List<DateTime> dates;
  final List<double?> values;
  final int validCount;
  final double? average;
  final double? latest;
  final double? deltaPrevious;
  final BatteryDeltaKind deltaKind;

  bool get deltaIsYesterday => deltaKind == BatteryDeltaKind.yesterday;

  String get deltaLabel => switch (deltaKind) {
        BatteryDeltaKind.yesterday => 'Zu gestern',
        BatteryDeltaKind.previousDay => 'Zum Vortag',
        BatteryDeltaKind.lastAvailable => 'Zum letzten Wert',
      };
}

/// Baut aus täglichen Erholungs-/Startwert-Punkten ein dichtes Fenster der
/// letzten [days] Kalendertage (inkl. Vergleich zum Vortag und Ø-Wert).
BatteryHistoryWindow buildBatteryHistoryWindow(
  List<ChartPoint> points, {
  required int days,
  DateTime? anchor,
  bool anchorIsToday = true,
}) {
  final end = anchor ?? DateTime.now();
  final endDay = DateTime(end.year, end.month, end.day);
  final startDay = DateTime(endDay.year, endDay.month, endDay.day - (days - 1));

  final byDay = <DateTime, double>{};
  for (final pt in points) {
    final dt = DateTime.fromMillisecondsSinceEpoch(pt.t * 1000);
    final key = DateTime(dt.year, dt.month, dt.day);
    if (key.isAfter(endDay)) continue;
    byDay[key] = pt.v.clamp(0.0, 100.0);
  }

  final dates = <DateTime>[
    for (var i = 0; i < days; i++)
      DateTime(startDay.year, startDay.month, startDay.day + i),
  ];
  final values = <double?>[for (final d in dates) byDay[d]];

  var sum = 0.0;
  var count = 0;
  final windowDays = <DateTime>[];
  for (var i = 0; i < dates.length; i++) {
    final v = values[i];
    if (v != null) {
      sum += v;
      count++;
      windowDays.add(dates[i]);
    }
  }
  final avg = count > 0 ? sum / count : null;

  // Jüngster Wert INNERHALB des gewählten Fensters [startDay, endDay] und
  // Vergleich zum Vortag (bzw. vorherigen Wert innerhalb des Datensatzes).
  double? latest;
  double? deltaPrev;
  var deltaKind = BatteryDeltaKind.previousDay;
  if (windowDays.isNotEmpty) {
    final lastDay = windowDays.last;
    latest = byDay[lastDay];
    final prevCalDay = DateTime(lastDay.year, lastDay.month, lastDay.day - 1);
    if (byDay.containsKey(prevCalDay)) {
      deltaPrev = latest! - byDay[prevCalDay]!;
      deltaKind = (anchorIsToday && lastDay == endDay)
          ? BatteryDeltaKind.yesterday
          : BatteryDeltaKind.previousDay;
    } else if (windowDays.length >= 2) {
      final prevInWindow = windowDays[windowDays.length - 2];
      deltaPrev = latest! - byDay[prevInWindow]!;
      deltaKind = BatteryDeltaKind.lastAvailable;
    }
  }

  return BatteryHistoryWindow(
    days: days,
    dates: dates,
    values: values,
    validCount: count,
    average: avg,
    latest: latest,
    deltaPrevious: deltaPrev,
    deltaKind: deltaKind,
  );
}

class BatteryDetailData {
  const BatteryDetailData({
    this.morning,
    this.strain,
    this.strainCurve = const [],
    this.morningHistory = const [],
    this.drivers = const [],
    this.why,
    this.now,
  });

  /// Die Erholung des Tages, 0 bis 100. Null: noch keine.
  final double? morning;
  final double? strain;

  /// Kumulierter Strain pro Minute des Tages (00:00 bis 24:00).
  final List<double?> strainCurve;

  /// Tägliche morgendliche Startwerte der Batterie (für 7T/14T/30T-Verlauf).
  final List<ChartPoint> morningHistory;

  /// Faktoren der morgendlichen Erholung (HRV, Ruhepuls, Atemfrequenz, Hauttemp)
  /// im Vergleich zum eigenen Normalbereich — direkt in der Batterie sichtbar.
  final List<DriverFacts> drivers;

  /// Warum es keine Ladung gibt (der Grund des Erholungsrings).
  final String? why;
  final DateTime? now;

  BatteryDetailData copyWith({String? why}) => BatteryDetailData(
      morning: morning,
      strain: strain,
      strainCurve: strainCurve,
      morningHistory: morningHistory,
      drivers: drivers,
      why: why ?? this.why,
      now: now);

  static Future<BatteryDetailData> load(BuildContext c, {String? day}) async {
    final repo = repoOf(c);
    final l = AppLocalizations.of(c);
    if (repo == null) return const BatteryDetailData();
    final loaded = await loadTaktDay(repo, selectedDay: day, l: l);
    var drivers = const <DriverFacts>[];
    var history = const <ChartPoint>[];
    final isToday = day == null || day == todayLabel() || loaded.dayId == todayLabel();
    if (isToday) {
      try {
        final rd = await ReadinessData.load(repo);
        if (rd.breakdown.isNotEmpty) {
          final heart = await repo.getDayHeart(day ?? todayLabel());
          drivers = driverFacts(
            breakdown: rd.breakdown,
            baselines: heart['baselines'] is Map
                ? (heart['baselines'] as Map).cast<String, dynamic>()
                : null,
          );
        }
      } catch (_) {}
    }
    try {
      final rawHistory = pointsOf(await repo.getChart('recovery'));
      final anchorDt = DateTime.tryParse(day ?? loaded.dayId);
      if (isToday && anchorDt != null) {
        // Regel B1: keine vorläufige heutige Zahl aus metric_series leaken,
        // wenn today noch keinen bestätigten Morgenwert hat — und umgekehrt
        // einen frischen Morgenwert konsistent einblenden.
        final anchorDay = DateTime(anchorDt.year, anchorDt.month, anchorDt.day);
        final filtered = <ChartPoint>[
          for (final pt in rawHistory)
            if (() {
              final d = DateTime.fromMillisecondsSinceEpoch(pt.t * 1000);
              return DateTime(d.year, d.month, d.day) != anchorDay;
            }())
              pt,
        ];
        final confirmedMorning = loaded.data.readiness.value?.toDouble();
        if (confirmedMorning != null) {
          final noonSec = DateTime(
                  anchorDay.year, anchorDay.month, anchorDay.day, 12)
              .millisecondsSinceEpoch ~/
              1000;
          filtered.add((t: noonSec, v: confirmedMorning));
        }
        history = filtered;
      } else {
        history = rawHistory;
      }
    } catch (_) {}
    final anchorDayId = day ?? loaded.dayId;
    return BatteryDetailData(
      morning: loaded.data.readiness.value?.toDouble(),
      strain: loaded.data.strain.value?.toDouble(),
      strainCurve: loaded.strainCurve,
      morningHistory: history,
      drivers: drivers,
      why: ringViewOf(HomeRingKind.recovery, loaded.data, l).why,
      now: DateTime.tryParse(anchorDayId),
    );
  }
}

class BatteryDetail extends StatefulWidget {
  const BatteryDetail({super.key, this.data, this.day});

  /// Vorgeladen für Tests. Null: aus dem Repo.
  final BatteryDetailData? data;
  final String? day;

  @override
  State<BatteryDetail> createState() => _BatteryDetailState();
}

class _BatteryDetailState extends State<BatteryDetail> {
  BatteryDetailData? _data;
  int _historyDays = 7;

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    if (_data == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          final d = await BatteryDetailData.load(context, day: widget.day);
          if (mounted) setState(() => _data = d);
        } catch (_) {
          if (mounted) setState(() => _data = const BatteryDetailData());
        }
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final t = TaktText.of(c);
    final d = _data;
    final morning = d?.morning;
    final strain = d == null ? null : peakStrain(d.strain, d.strainCurve);
    final left = morning == null ? null : batteryLeft(morning, strain);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: TaktHeader(t.batteryHead, back: true),
          ),
          Expanded(
            child: d == null
                ? const SizedBox.shrink()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x10),
                    children: [
                      TaktValueCard(
                        value: left?.toString(),
                        unit: '%',
                        when: morning == null ? null : t.batteryMorning(morning.round()),
                        why: d.why == null ? t.noValueYet : uiText(c, d.why!),
                      ),
                      if (morning != null && strain == null) ...[
                        const SizedBox(height: S.x3),
                        StripeDodge(
                          line: true,
                          child: Text(t.strainPending, style: F.cap.copyWith(color: p.ink2)),
                        ),
                      ],
                      if (morning != null && d.strainCurve.any((v) => v != null)) ...[
                        const SizedBox(height: S.x4),
                        Surface(child: _curve(c, p, t, morning, d.strainCurve)),
                      ],
                      if (d.morningHistory.isNotEmpty) ...[
                        const SizedBox(height: S.x4),
                        _historyCard(c, p, d),
                      ],
                      if (d.drivers.isNotEmpty) ...[
                        const SizedBox(height: S.x4),
                        Section(
                          t.batteryWhy,
                          _driversCard(c, p, t, d.drivers),
                        ),
                      ],
                      if (morning != null) ...[
                        const SizedBox(height: S.x4),
                        Surface(
                          key: const ValueKey('takt-battery-rule'),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _Row(t.batteryMorningRow, '${morning.round()}', '%', first: true),
                            _Row(t.batteryStrainRow,
                                strain == null ? '–' : displayFixed(strain, 1), ''),
                            _Row(t.batteryNowRow, '$left', '%'),
                            const SizedBox(height: S.x3),
                            StripeDodge(
                              line: true,
                              child: Text(t.batteryRule,
                                  style: F.cap.copyWith(color: p.ink2, height: 1.4)),
                            ),
                          ]),
                        ),
                      ],
                      const SizedBox(height: S.x4),
                      Pressable(
                        key: const ValueKey('takt-battery-why'),
                        onTap: () => Navigator.of(c).push(MaterialPageRoute<void>(
                            builder: (_) => const TaktLook(child: ReadinessDetail()))),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: S.tap),
                          padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: R.rSm,
                            border: Border.all(color: p.line),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: StripeDodge(
                                line: true,
                                child: Text(t.batteryWhy,
                                    style: F.body.copyWith(
                                        color: p.ink, fontWeight: FontWeight.w600)),
                              ),
                            ),
                            Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
                          ]),
                        ),
                      ),
                    ],
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _driversCard(
    BuildContext c,
    P p,
    TaktText t,
    List<DriverFacts> facts,
  ) {
    final l = AppLocalizations.of(c);
    return Surface(
      key: const ValueKey('takt-battery-drivers'),
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Column(children: [
        for (final (i, f) in facts.indexed) ...[
          if (i > 0) Divider(height: 1, color: p.card2),
          Builder(builder: (c) {
            final shown = f.numeric && f.value != null;
            final unit = localizedText(l, f.spec.unit);
            final v = shown ? '${metricValue(f.spec.unit, f.value)} $unit'.trim() : '';
            final hasBand = shown && f.usual != null && f.halfBand != null;
            final sentence = !f.used
                ? t.driverMissing(presentationText(
                    l, needMessageFromNote(f.note) ?? whyFromNote(f.note) ?? ''))
                : !f.beyondUsualSpread
                    ? t.driverUsual
                    : (f.delta ?? 0) < 0
                        ? t.driverLower(shown
                            ? '${metricValue(f.spec.unit, f.delta!.abs())} $unit'.trim()
                            : '')
                        : t.driverHigher(shown
                            ? '${metricValue(f.spec.unit, f.delta!.abs())} $unit'.trim()
                            : '');
            return TaktBandRow(
              index: i,
              label: t.driverName(f.key, uiText(c, f.label)),
              value: v,
              sentence: sentence,
              mark: hasBand ? f.value : null,
              bandLo: hasBand ? f.usual! - f.halfBand! : null,
              bandHi: hasBand ? f.usual! + f.halfBand! : null,
              outside: f.used && f.beyondUsualSpread,
            );
          }),
        ],
      ]),
    );
  }

  Widget _curve(BuildContext c, P p, TaktText t, double morning, List<double?> strain) {
    final curve = batteryCurve(morning, strain);
    final axis = AxisSpec(min: 0, max: 100, ticks: 3, format: axisInt);
    return ChartFrame(
      title: t.batteryToday,
      unit: '%',
      height: 140,
      yAxis: axis,
      xLabels: const ['00:00', '12:00', '24:00'],
      series: curve,
      child: CustomPaint(
        size: Size.infinite,
        painter: LineChart(curve, Pult.orangeFor(p.dark), axis: axis),
      ),
    );
  }

  Widget _historyCard(BuildContext c, P p, BatteryDetailData d) {
    final w = buildBatteryHistoryWindow(
      d.morningHistory,
      days: _historyDays,
      anchor: d.now,
      anchorIsToday: widget.day == null || widget.day == todayLabel(),
    );
    final delta = w.deltaPrevious;
    final deltaRound = delta?.round();
    final deltaColor = deltaRound == null || deltaRound == 0
        ? p.ink2
        : (deltaRound > 0 ? p.on(C.green) : p.on(C.red));
    final deltaText = deltaRound == null
        ? '–'
        : '${deltaRound > 0 ? '+' : (deltaRound < 0 ? '−' : '±')}${deltaRound.abs()} %';
    final avgText = w.average == null ? '–' : 'Ø ${w.average!.round()} %';
    final firstLabel = _shortDate(w.dates.first);
    final midLabel = _shortDate(w.dates[w.dates.length ~/ 2]);
    final lastLabel = _shortDate(w.dates.last);

    return Surface(
      key: const ValueKey('takt-battery-history'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: S.x2,
            runSpacing: S.x2,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              StripeDodge(
                line: true,
                child: Text(
                  'Startwert-Verlauf',
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final days in const [7, 14, 30]) ...[
                    if (days != 7) const SizedBox(width: S.x1),
                    Pressable(
                      key: ValueKey('takt-battery-range-$days'),
                      onTap: () => setState(() => _historyDays = days),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: S.x2 + 2, vertical: 5),
                        decoration: BoxDecoration(
                          color: _historyDays == days
                              ? Pult.orangeFor(p.dark).withValues(alpha: 0.18)
                              : p.card2,
                          borderRadius: R.rSm,
                          border: Border.all(
                            color: _historyDays == days
                                ? Pult.orangeFor(p.dark)
                                : p.line,
                          ),
                        ),
                        child: StripeDodge(
                          line: true,
                          child: Text(
                            '${days}T',
                            style: F.over.copyWith(
                              color: _historyDays == days
                                  ? Pult.orangeFor(p.dark)
                                  : p.ink2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          Wrap(
            spacing: S.x4,
            runSpacing: S.x2,
            children: [
              _HistoryBadge(
                label: w.deltaLabel,
                value: deltaText,
                color: deltaColor,
              ),
              _HistoryBadge(
                label: '${w.days}-Tage-Schnitt',
                value: avgText,
                color: p.ink,
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          if (w.validCount < 2)
            StripeDodge(
              line: true,
              child: Text(
                'Noch zu wenige Tage für einen Verlauf — ab zwei Tagen erscheint die Kurve.',
                style: F.cap.copyWith(color: p.ink2, height: 1.4),
              ),
            )
          else ...[
            SizedBox(
              height: 136,
              width: double.infinity,
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 30),
                    child: IntrinsicWidth(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final tick in const ['100', '50', '0'])
                            StripeDodge(
                              line: true,
                              child: Text(
                                tick,
                                maxLines: 1,
                                softWrap: false,
                                style: F.over.copyWith(color: p.ink3),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _BatteryHistoryPainter(
                        values: w.values,
                        average: w.average,
                        lineColor: Pult.orangeFor(p.dark),
                        gridColor: p.line,
                        avgColor: p.ink3,
                        bgColor: p.card,
                        dotColors: [
                          for (final v in w.values)
                            v == null ? null : chargeColor(v, p),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.x1),
            Padding(
              padding: const EdgeInsets.only(left: 38),
              child: Row(
                children: [
                  for (final (idx, lbl) in [firstLabel, midLabel, lastLabel].indexed)
                    Expanded(
                      child: Align(
                        alignment: idx == 0
                            ? Alignment.centerLeft
                            : (idx == 1 ? Alignment.center : Alignment.centerRight),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: StripeDodge(
                            line: true,
                            child: Text(
                              lbl,
                              maxLines: 1,
                              softWrap: false,
                              style: F.over.copyWith(color: p.ink3),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _shortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';
}

class _HistoryBadge extends StatelessWidget {
  const _HistoryBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        StripeDodge(
          line: true,
          child: Text(label, style: F.over.copyWith(color: p.ink3)),
        ),
        const SizedBox(height: 2),
        StripeDodge(
          line: true,
          child: Text(value, style: Pult.digits(18, color)),
        ),
      ],
    );
  }
}

class _BatteryHistoryPainter extends CustomPainter {
  const _BatteryHistoryPainter({
    required this.values,
    required this.average,
    required this.lineColor,
    required this.gridColor,
    required this.avgColor,
    required this.bgColor,
    required this.dotColors,
  });

  final List<double?> values;
  final double? average;
  final Color lineColor;
  final Color gridColor;
  final Color avgColor;
  final Color bgColor;
  final List<Color?> dotColors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || values.isEmpty) return;
    const padY = 8.0;
    const padX = 6.0;
    final usableW = math.max(1.0, size.width - padX * 2);
    final usableH = math.max(1.0, size.height - padY * 2);
    double yFor(double v) =>
        padY + usableH * (1.0 - (v.clamp(0.0, 100.0) / 100.0));
    double xFor(int i) => values.length == 1
        ? padX + usableW / 2
        : padX + usableW * (i / (values.length - 1));

    // Dezente Hilfslinien (0, 50, 100 %)
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final v in const [0.0, 50.0, 100.0]) {
      final y = yFor(v);
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }

    // Gestrichelte Ø-Linie
    if (average != null) {
      final yAvg = yFor(average!);
      final avgPaint = Paint()
        ..color = avgColor.withValues(alpha: 0.7)
        ..strokeWidth = 1.2;
      const dash = 5.0;
      const gap = 4.0;
      var x = padX;
      while (x < size.width - padX) {
        final nextX = math.min(x + dash, size.width - padX);
        canvas.drawLine(Offset(x, yAvg), Offset(nextX, yAvg), avgPaint);
        x += dash + gap;
      }
    }

    // Linie — bricht ehrlich über fehlende Tage.
    final linePaint = Paint()
      ..color = lineColor.withValues(alpha: 0.85)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    var drawing = false;
    int? lastValidIdx;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        drawing = false;
        continue;
      }
      final pt = Offset(xFor(i), yFor(v));
      if (!drawing) {
        path.moveTo(pt.dx, pt.dy);
        drawing = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      lastValidIdx = i;
    }
    canvas.drawPath(path, linePaint);

    // Farbcodierte Punkte
    final radius = values.length <= 14 ? 4.0 : 2.8;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final pt = Offset(xFor(i), yFor(v));
      final dotColor = dotColors[i] ?? lineColor;
      if (i == lastValidIdx) {
        canvas.drawCircle(pt, radius + 2.2, Paint()..color = bgColor);
        canvas.drawCircle(pt, radius + 1.0, Paint()..color = dotColor);
      } else {
        canvas.drawCircle(pt, radius, Paint()..color = dotColor);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryHistoryPainter old) {
    if (old.average != average ||
        old.lineColor != lineColor ||
        old.gridColor != gridColor ||
        old.avgColor != avgColor ||
        old.bgColor != bgColor ||
        old.values.length != values.length) {
      return true;
    }
    for (var i = 0; i < values.length; i++) {
      if (old.values[i] != values[i] || old.dotColors[i] != dotColors[i]) {
        return true;
      }
    }
    return false;
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, this.unit, {this.first = false});
  final String label, value, unit;
  final bool first;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      decoration: BoxDecoration(
          border: first ? null : Border(top: BorderSide(color: p.line))),
      child: Row(children: [
        Expanded(
          child: StripeDodge(
              line: true, child: Text(label, style: F.body.copyWith(color: p.ink2))),
        ),
        const SizedBox(width: S.x2),
        StripeDodge(
          align: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: Pult.digits(22, p.ink)),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: S.x1),
                Text(unit, style: F.cap.copyWith(color: p.ink2)),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}
