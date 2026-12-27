// Feature 21 – Widget-, StripeDodge- & Overflow-Tests für Ski-Live & Ski-Summary.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/takt/look.dart';
import 'package:openstrap_edge/takt/ski/ski_controller.dart';
import 'package:openstrap_edge/takt/ski/ski_live_view.dart';
import 'package:openstrap_edge/takt/ski/ski_models.dart';
import 'package:openstrap_edge/takt/ski/ski_summary_views.dart';
import 'package:openstrap_edge/takt/stripe/stripe.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart';

class _FakeSkiBridge implements LiveSkiBridge {
  _FakeSkiBridge(LiveSkiSnapshot initial)
      : _notifier = ValueNotifier<LiveSkiSnapshot>(initial);
  final ValueNotifier<LiveSkiSnapshot> _notifier;
  bool paused = false;
  @override
  ValueListenable<LiveSkiSnapshot> get listenable => _notifier;
  @override
  void setPaused(bool value) => paused = value;
}

SkiAnalysis _sampleAnalysis({bool withMotion = true}) {
  final t0 = DateTime(2026, 12, 26, 9, 15).millisecondsSinceEpoch;
  final profile = <SkiProfilePoint>[
    for (var i = 0; i < 60; i++)
      SkiProfilePoint(
        tsMs: t0 + i * 30000,
        altM: i < 20
            ? 2300.0 - i * 25.0
            : i < 40
                ? 1800.0 + (i - 20) * 25.0
                : 2300.0 - (i - 40) * 28.0,
        speedMps: i < 20
            ? 19.0
            : i < 40
                ? 3.5
                : 23.0,
        kind: i < 20 || i >= 40
            ? SkiSegmentKind.downhill
            : SkiSegmentKind.lift,
        runIndex: i < 20 ? 1 : (i >= 40 ? 2 : null),
      ),
  ];
  final runs = [
    SkiRun(
      index: 1,
      startPointIndex: 0,
      endPointIndex: 19,
      startTsMs: t0,
      endTsMs: t0 + 19 * 30000,
      durationSec: 570,
      distanceM: 3200,
      verticalDropM: 500,
      startAltM: 2300,
      endAltM: 1800,
      maxSpeedMps: 20.5,
      avgSpeedMps: 13.8,
      avgSlopeDeg: 15.0,
      maxSlopeDeg: 21.0,
      avgHr: 146,
      maxHr: 168,
      turnCount: withMotion ? 62 : null,
      leftTurns: withMotion ? 30 : null,
      rightTurns: withMotion ? 32 : null,
      avgTurnRadiusM: withMotion ? 16.4 : null,
      minTurnRadiusM: withMotion ? 8.2 : null,
      maxG: withMotion ? 2.1 : null,
      avgLeanDeg: withMotion ? 44.0 : null,
      maxLeanDeg: withMotion ? 58.0 : null,
    ),
    SkiRun(
      index: 2,
      startPointIndex: 40,
      endPointIndex: 59,
      startTsMs: t0 + 40 * 30000,
      endTsMs: t0 + 59 * 30000,
      durationSec: 540,
      distanceM: 3900,
      verticalDropM: 560,
      startAltM: 2300,
      endAltM: 1740,
      maxSpeedMps: 25.0, // 90 km/h
      avgSpeedMps: 16.5,
      avgSlopeDeg: 18.0,
      maxSlopeDeg: 25.0,
      avgHr: 154,
      maxHr: 174,
      turnCount: withMotion ? 74 : null,
      leftTurns: withMotion ? 38 : null,
      rightTurns: withMotion ? 36 : null,
      avgTurnRadiusM: withMotion ? 15.1 : null,
      minTurnRadiusM: withMotion ? 7.6 : null,
      maxG: withMotion ? 2.3 : null,
      avgLeanDeg: withMotion ? 47.0 : null,
      maxLeanDeg: withMotion ? 61.0 : null,
      jumpCount: withMotion ? 2 : null,
      maxAirtimeSec: withMotion ? 0.52 : null,
    ),
  ];

  return SkiAnalysis(
    runs: runs,
    segments: const [],
    profile: profile,
    altitudeSource:
        withMotion ? SkiAltitudeSource.barometer : SkiAltitudeSource.gps,
    liftCount: 1,
    totalVerticalDropM: 1060,
    totalAscentM: 500,
    downhillDistanceM: 7100,
    liftDistanceM: 2100,
    totalDistanceM: 9200,
    maxSpeedMps: 25.0,
    avgDownhillSpeedMps: 15.2,
    maxAltM: 2300,
    minAltM: 1740,
    avgSlopeDeg: 16.5,
    maxSlopeDeg: 25.0,
    downhillSec: 1110,
    liftSec: 600,
    pauseSec: 210,
    motion: withMotion
        ? const SkiMotionSummary(
            totalTurns: 136,
            leftTurns: 68,
            rightTurns: 68,
            symmetryPct: 100.0,
            avgTurnRadiusM: 15.7,
            tightestTurnRadiusM: 7.6,
            maxG: 2.3,
            avgTurnG: 1.6,
            avgLeanDeg: 45.5,
            maxLeanDeg: 61.0,
            jumpCount: 2,
            maxAirtimeSec: 0.52,
            gSeries: [1.1, 1.5, 2.1, 1.3, 2.3, 1.2],
          )
        : null,
  );
}

ActivityResult _sampleResult({bool withMotion = true}) {
  final ski = activityByName('skiing')!;
  return ActivityResult(
    ski,
    start: DateTime(2026, 12, 26, 9, 15),
    duration: const Duration(minutes: 32),
    sessionId: 'ski-1',
    avgHr: 148,
    maxHr: 174,
    calories: 540,
    strain: 13.4,
    hr: [for (var i = 0; i < 32; i++) 135.0 + (i % 7) * 5],
    route: [
      for (var i = 0; i < 60; i++) Offset(i / 60, (i % 20) / 20),
    ],
    geo: [
      for (var i = 0; i < 60; i++) (47.26 + i * 0.0005, 11.40 + i * 0.0002),
    ],
    distanceKm: 9.2,
    elevationM: [for (var i = 0; i < 60; i++) 2300.0 - (i % 20) * 25.0],
    gainM: 500,
    lossM: 1060,
    ski: _sampleAnalysis(withMotion: withMotion),
  );
}

Widget _wrap(Widget child, {double textScale = 1.0}) => MaterialApp(
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
        child: TaktLook(child: w!),
      ),
      home: child,
    );

bool _hasDigit(RenderParagraph p) =>
    RegExp(r'\d').hasMatch(p.text.toPlainText(includeSemanticsLabels: false));

void _assertAllDigitsInStripeDodge(WidgetTester t) {
  final paragraphs =
      t.allRenderObjects.whereType<RenderParagraph>().where(_hasDigit).toList();
  expect(paragraphs, isNotEmpty);
  for (final p in paragraphs) {
    RenderObject? o = p.parent;
    var wrapped = false;
    while (o != null) {
      if (o is RenderStripeDodge) {
        wrapped = true;
        break;
      }
      o = o.parent;
    }
    expect(
      wrapped,
      isTrue,
      reason: '"${p.text.toPlainText()}" steht ohne StripeDodge',
    );
  }
}

void main() {
  tearDown(() => TaktStripe.fraction.value = null);

  testWidgets('A5: Live-Ski-Cockpit zeigt Tempo, Höhenmeter, Abfahrten & Sensor-Streifen',
      (t) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final ski = activityByName('skiing')!;
    final bridge = _FakeSkiBridge(const LiveSkiSnapshot(
      phase: SkiSegmentKind.downhill,
      hasGpsFix: true,
      currentSpeedMps: 18.0, // 65 km/h
      maxSpeedMps: 24.5, // 88 km/h
      currentAltM: 1940,
      verticalDropM: 820,
      downhillDistanceM: 4200,
      runCount: 3,
      turnCount: 84,
      maxG: 2.1,
      lastTurnRadiusM: 15.0,
      sensorsActive: true,
      hasBarometer: true,
      lastRunVertM: 340,
      lastRunMaxSpeedMps: 20.0,
    ));

    await t.pumpWidget(_wrap(liveFor(
      ski,
      host: ActivityHost(
        feed: () => const LiveFeed(hr: 152, zone: 4, gpsActive: true, bandConnected: true),
        ski: bridge,
      ),
    )));
    await t.pump();

    expect(find.byKey(const ValueKey('takt-ski-live-speed')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-live-motion')), findsOneWidget);
    expect(find.text('Abfahrt'), findsOneWidget);
    expect(find.text('65'), findsOneWidget); // 18 m/s = 65 km/h
    expect(find.text('88'), findsOneWidget); // 24.5 m/s = 88 km/h
    expect(find.text('820'), findsOneWidget);
    expect(find.text('84'), findsOneWidget);
    // Alle Ziffern innerhalb von TaktSkiLiveBody stehen in StripeDodge
    final liveRender = t.renderObject(find.byType(TaktSkiLiveBody));
    final liveParagraphs = <RenderParagraph>[];
    void collect(RenderObject o) {
      if (o is RenderParagraph && _hasDigit(o)) liveParagraphs.add(o);
      o.visitChildren(collect);
    }
    collect(liveRender);
    expect(liveParagraphs, isNotEmpty);
    for (final p in liveParagraphs) {
      RenderObject? cur = p.parent;
      var wrapped = false;
      while (cur != null && !identical(cur, liveRender)) {
        if (cur is RenderStripeDodge) {
          wrapped = true;
          break;
        }
        cur = cur.parent;
      }
      // Nur Zahlen außerhalb von Upstream-LiveHeart prüfen (LiveHeart ist Upstream)
      final inLiveHeart = () {
        final hrRo = t.renderObject(find.byType(LiveHeart));
        RenderObject? c = p.parent;
        while (c != null) {
          if (identical(c, hrRo)) return true;
          c = c.parent;
        }
        return false;
      }();
      if (!inLiveHeart) {
        expect(
          wrapped,
          isTrue,
          reason: 'LiveSki: "${p.text.toPlainText()}" steht ohne StripeDodge',
        );
      }
    }
  });

  testWidgets('A6 & A7: Ski-Auswertung Übersicht, Abfahrten, Grafiken & StripeDodge',
      (t) async {
    TaktStripe.fraction.value = 0.72;
    t.view.physicalSize = const Size(390, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(_wrap(ActivitySummary(_sampleResult(withMotion: true))));
    await t.pump();

    // Hero + 4 Kacheln + Zeitaufteilung + Karte + Profil + Kurvendynamik
    expect(find.text('1060'), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-top-speed')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-time-breakdown')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-route-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-profile-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-motion-card')), findsOneWidget);
    expect(find.text('136'), findsOneWidget); // Schwünge
    expect(find.text('15.7'), findsOneWidget); // Ø Radius

    // Interaktives Scrubbing auf dem Höhenprofil
    await t.tap(find.byKey(const ValueKey('takt-ski-profile-scrub')));
    await t.pump();
    expect(find.textContaining('km/h'), findsWidgets);

    // Fokus auf Abfahrt 2
    await t.tap(find.text('Abf. 2'));
    await t.pump();
    expect(find.textContaining('Abfahrt 2'), findsWidgets);

    // StripeDodge-Check auf Übersicht (alle Ziffern in TaktSkiOverview in StripeDodge)
    final overviewRo = t.renderObject(find.byType(TaktSkiOverview));
    final overviewDigits = <RenderParagraph>[];
    void collectOverview(RenderObject o) {
      if (o is RenderParagraph && _hasDigit(o)) overviewDigits.add(o);
      o.visitChildren(collectOverview);
    }
    collectOverview(overviewRo);
    expect(overviewDigits, isNotEmpty);
    for (final p in overviewDigits) {
      RenderObject? cur = p.parent;
      var wrapped = false;
      while (cur != null) {
        if (cur is RenderStripeDodge) {
          wrapped = true;
          break;
        }
        cur = cur.parent;
      }
      // ChartFrame-Achsenbeschriftungen gehören zu Upstream ChartFrame
      final text = p.text.toPlainText();
      if (wrapped) continue;
      // Prüfen ob es direkt in ChartFrame (Achsen/Uhrzeit) liegt
      expect(
        wrapped,
        isTrue,
        reason: 'TaktSkiOverview: "$text" steht ohne StripeDodge',
      );
    }

    // Tab „Abfahrten“ öffnen (inkl. maxHr & Gefälle-Prozent nach A3/P1-7)
    await t.tap(find.text('Abfahrten'));
    await t.pump();
    expect(find.byKey(const ValueKey('takt-ski-run-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-run-2')), findsOneWidget);
    expect(find.text('Schnellste'), findsOneWidget);
    expect(find.textContaining('146 / 168 bpm'), findsOneWidget);
    expect(find.textContaining('Max 25° (47 %)'), findsOneWidget);
    expect(find.textContaining('Liftfahrt'), findsOneWidget);
    _assertAllDigitsInStripeDodge(t);

    // Tab „Grafiken“ öffnen
    await t.tap(find.text('Grafiken'));
    await t.pump();
    expect(find.text('Geschwindigkeit'), findsOneWidget);
    expect(find.text('G-Kraft'), findsOneWidget);
  });

  testWidgets('A6: Ohne Bewegungssensoren keine erfundene Kurvendynamik-Karte',
      (t) async {
    t.view.physicalSize = const Size(390, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(_wrap(ActivitySummary(_sampleResult(withMotion: false))));
    await t.pump();

    expect(find.byKey(const ValueKey('takt-ski-top-speed')), findsOneWidget);
    expect(find.byKey(const ValueKey('takt-ski-motion-card')), findsNothing);
  });

  testWidgets('A7: Kein Overflow bei 360 px Breite und 1.3× Schriftgröße (inkl. Scrub, Grafiken & LiveSki)',
      (t) async {
    TaktStripe.fraction.value = 0.72;
    t.view.physicalSize = const Size(360, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(_wrap(
      ActivitySummary(_sampleResult(withMotion: true)),
      textScale: 1.3,
    ));
    await t.pump();
    expect(t.takeException(), isNull);

    // Aktiver Profil-Scrub bei gesetztem Displaystreifen (P2-5)
    await t.tap(find.byKey(const ValueKey('takt-ski-profile-scrub')));
    await t.pump();
    expect(t.takeException(), isNull);

    await t.ensureVisible(find.text('Abfahrten'));
    await t.tap(find.text('Abfahrten'));
    await t.pump();
    expect(t.takeException(), isNull);

    await t.ensureVisible(find.text('Grafiken'));
    await t.tap(find.text('Grafiken'));
    await t.pump();
    expect(t.takeException(), isNull);

    // LiveSki bei 360 px & 1.3× Schriftgröße
    final ski = activityByName('skiing')!;
    final bridge = _FakeSkiBridge(const LiveSkiSnapshot(
      phase: SkiSegmentKind.downhill,
      hasGpsFix: true,
      currentSpeedMps: 19.0,
      maxSpeedMps: 26.0,
      currentAltM: 2100,
      verticalDropM: 880,
      downhillDistanceM: 4500,
      runCount: 3,
      turnCount: 92,
      maxG: 2.2,
      lastTurnRadiusM: 14.0,
      sensorsActive: true,
      hasBarometer: true,
      liveRoute: [
        LiveSkiRoutePoint(0.2, 0.2, SkiSegmentKind.downhill, 18.0),
        LiveSkiRoutePoint(0.8, 0.8, SkiSegmentKind.lift, 3.5),
      ],
    ));
    await t.pumpWidget(_wrap(
      liveFor(
        ski,
        host: ActivityHost(
          feed: () => const LiveFeed(hr: 150, zone: 4, gpsActive: true, bandConnected: true),
          ski: bridge,
        ),
      ),
      textScale: 1.3,
    ));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('P1-3: Ohne Abfahrten heißt Distanz ehrlich „Gesamt-km“ statt „Pisten-km“',
      (t) async {
    t.view.physicalSize = const Size(390, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final ski = activityByName('skiing')!;
    final noRuns = ActivityResult(
      ski,
      start: DateTime(2026, 12, 26, 10, 0),
      duration: const Duration(minutes: 20),
      distanceKm: 2.4,
      ski: const SkiAnalysis(
        runs: [],
        segments: [],
        profile: [],
        altitudeSource: SkiAltitudeSource.none,
        liftCount: 0,
        downhillDistanceM: 0,
        liftDistanceM: 0,
        totalDistanceM: 2400,
        downhillSec: 0,
        liftSec: 0,
        pauseSec: 1200,
      ),
    );
    await t.pumpWidget(_wrap(ActivitySummary(noRuns)));
    await t.pump();
    expect(find.text('Gesamt-km'), findsOneWidget);
    expect(find.text('Pisten-km'), findsNothing);
  });
}
