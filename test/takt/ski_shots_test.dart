// Feature 21 – Bildschirmfotos mit echten Schriften:
//   TAKT_SHOTS=1 flutter test test/takt/ski_shots_test.dart

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/ski_controller.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import 'support/shot.dart';

class _FakeBridge implements LiveSkiBridge {
  _FakeBridge(LiveSkiSnapshot s) : _n = ValueNotifier(s);
  final ValueNotifier<LiveSkiSnapshot> _n;
  @override
  ValueListenable<LiveSkiSnapshot> get listenable => _n;
  @override
  void setPaused(bool paused) {}
}

ActivityResult _richSkiResult() {
  final t0 = DateTime(2026, 12, 26, 9, 12).millisecondsSinceEpoch;
  // Realistische S-Kurven-Piste + gerade Liftlinien
  final route = <Offset>[];
  final profile = <SkiProfilePoint>[];
  for (var i = 0; i < 120; i++) {
    final run1 = i < 40;
    final lift = i >= 40 && i < 80;
    if (run1) {
      final f = i / 39.0;
      route.add(Offset(0.25 + 0.14 * math.sin(f * 5 * math.pi) + f * 0.25, 0.12 + f * 0.76));
      profile.add(SkiProfilePoint(
        tsMs: t0 + i * 15000,
        altM: 2420.0 - f * 580.0,
        speedMps: 14.0 + 7.5 * math.sin(f * math.pi),
        kind: SkiSegmentKind.downhill,
        runIndex: 1,
      ));
    } else if (lift) {
      final f = (i - 40) / 39.0;
      route.add(Offset(0.50 - f * 0.18, 0.88 - f * 0.76));
      profile.add(SkiProfilePoint(
        tsMs: t0 + i * 15000,
        altM: 1840.0 + f * 580.0,
        speedMps: 3.8,
        kind: SkiSegmentKind.lift,
      ));
    } else {
      final f = (i - 80) / 39.0;
      route.add(Offset(0.32 + 0.18 * math.sin(f * 6 * math.pi) + f * 0.42, 0.12 + f * 0.76));
      profile.add(SkiProfilePoint(
        tsMs: t0 + i * 15000,
        altM: 2420.0 - f * 640.0,
        speedMps: 16.0 + 9.5 * math.sin(f * math.pi),
        kind: SkiSegmentKind.downhill,
        runIndex: 2,
      ));
    }
  }

  final runs = [
    SkiRun(
      index: 1,
      startPointIndex: 0,
      endPointIndex: 39,
      startTsMs: t0,
      endTsMs: t0 + 39 * 15000,
      durationSec: 585,
      distanceM: 3800,
      verticalDropM: 580,
      startAltM: 2420,
      endAltM: 1840,
      maxSpeedMps: 21.5, // 77 km/h
      avgSpeedMps: 14.2,
      avgSlopeDeg: 15.2,
      maxSlopeDeg: 21.0,
      avgHr: 144,
      maxHr: 166,
      turnCount: 68,
      leftTurns: 33,
      rightTurns: 35,
      avgTurnRadiusM: 16.2,
      minTurnRadiusM: 8.4,
      maxG: 2.1,
      avgLeanDeg: 43.0,
      maxLeanDeg: 57.0,
    ),
    SkiRun(
      index: 2,
      startPointIndex: 80,
      endPointIndex: 119,
      startTsMs: t0 + 80 * 15000,
      endTsMs: t0 + 119 * 15000,
      durationSec: 540,
      distanceM: 4600,
      verticalDropM: 640,
      startAltM: 2420,
      endAltM: 1780,
      maxSpeedMps: 25.6, // 92 km/h
      avgSpeedMps: 16.8,
      avgSlopeDeg: 17.8,
      maxSlopeDeg: 25.0,
      avgHr: 152,
      maxHr: 173,
      turnCount: 82,
      leftTurns: 42,
      rightTurns: 40,
      avgTurnRadiusM: 14.9,
      minTurnRadiusM: 7.4,
      maxG: 2.4,
      avgLeanDeg: 47.0,
      maxLeanDeg: 61.0,
      jumpCount: 2,
      maxAirtimeSec: 0.54,
    ),
  ];

  return ActivityResult(
    activityByName('skiing')!,
    start: DateTime(2026, 12, 26, 9, 12),
    duration: const Duration(minutes: 34),
    sessionId: 'ski-shot',
    avgHr: 148,
    maxHr: 173,
    calories: 560,
    strain: 13.8,
    hr: [for (var i = 0; i < 34; i++) 128.0 + 30.0 * math.sin(i / 5.0).abs()],
    zoneMinutes: const [4, 10, 12, 6, 2],
    route: route,
    geo: [for (var i = 0; i < 120; i++) (47.26 + i * 0.0002, 11.40 + i * 0.0001)],
    distanceKm: 10.6,
    elevationM: [for (final p in profile) p.altM!],
    gainM: 580,
    lossM: 1220,
    ski: SkiAnalysis(
      runs: runs,
      segments: const [],
      profile: profile,
      altitudeSource: SkiAltitudeSource.barometer,
      liftCount: 1,
      totalVerticalDropM: 1220,
      totalAscentM: 580,
      downhillDistanceM: 8400,
      liftDistanceM: 2200,
      totalDistanceM: 10600,
      maxSpeedMps: 25.6,
      avgDownhillSpeedMps: 15.5,
      maxAltM: 2420,
      minAltM: 1780,
      avgSlopeDeg: 16.5,
      maxSlopeDeg: 25.0,
      downhillSec: 1125,
      liftSec: 600,
      pauseSec: 315,
      motion: const SkiMotionSummary(
        totalTurns: 150,
        leftTurns: 75,
        rightTurns: 75,
        symmetryPct: 100.0,
        avgTurnRadiusM: 15.5,
        tightestTurnRadiusM: 7.4,
        maxG: 2.4,
        avgTurnG: 1.7,
        avgLeanDeg: 45.2,
        maxLeanDeg: 61.0,
        jumpCount: 2,
        maxAirtimeSec: 0.54,
        gSeries: [1.1, 1.6, 2.1, 1.4, 2.4, 1.9, 1.2],
      ),
    ),
  );
}

Widget _app(Widget home, Brightness b) => MaterialApp(
      theme: buildTheme(b),
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: RepaintBoundary(child: TaktLook(child: home)),
    );

void main() {
  setUpAll(loadRealFonts);

  testWidgets('Shot: Ski Live Dark', (t) async {
    t.view.physicalSize = const Size(390, 960);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final ski = activityByName('skiing')!;
    final bridge = _FakeBridge(const LiveSkiSnapshot(
      phase: SkiSegmentKind.downhill,
      hasGpsFix: true,
      currentSpeedMps: 19.4, // 70 km/h
      maxSpeedMps: 25.6, // 92 km/h
      currentAltM: 2140,
      verticalDropM: 1220,
      downhillDistanceM: 8400,
      runCount: 2,
      turnCount: 112,
      maxG: 2.2,
      lastTurnRadiusM: 15.0,
      sensorsActive: true,
      hasBarometer: true,
      lastRunVertM: 580,
      lastRunMaxSpeedMps: 21.5,
    ));

    await t.pumpWidget(_app(
      liveFor(
        ski,
        host: ActivityHost(
          feed: () => const LiveFeed(
            hr: 156,
            zone: 4,
            gpsActive: true,
            bandConnected: true,
          ),
          ski: bridge,
        ),
      ),
      Brightness.dark,
    ));
    await t.pump();
    await shot(t, find.byType(Scaffold), 'ski_live_dark');
  });

  testWidgets('Shot: Ski Summary Übersicht & Abfahrten Dark + Light', (t) async {
    t.view.physicalSize = const Size(390, 2150);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final r = _richSkiResult();
    await t.pumpWidget(_app(ActivitySummary(r), Brightness.dark));
    await t.pump();
    await shot(t, find.byType(Scaffold), 'ski_summary_overview_dark');

    await t.tap(find.text('Abfahrten'));
    await t.pump();
    await shot(t, find.byType(Scaffold), 'ski_summary_runs_dark');

    await t.pumpWidget(_app(ActivitySummary(r, key: const ValueKey('light')), Brightness.light));
    await t.pump();
    await shot(t, find.byType(Scaffold), 'ski_summary_overview_light');
  });
}
